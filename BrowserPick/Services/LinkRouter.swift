import AppKit
import BrowserPickCore

/// Receives links from every entry point (default-browser events, files, drag & drop, Services,
/// App Intents, clipboard), applies cleaning and rules, and either opens silently or shows the chooser.
final class LinkRouter {
    private unowned let app: AppModel
    private var resumeWork: DispatchWorkItem?
    /// Set when the user picks a browser, to measure BrowserPick's own work until the hand-off.
    var choiceStartedAt: CFTimeInterval?

    init(app: AppModel) {
        self.app = app
    }

    // MARK: - Entry points

    /// Links delivered by macOS because BrowserPick is the default browser (or opened files).
    func receive(_ urls: [URL], source: SourceApp?, modifiers: NSEvent.ModifierFlags, arrival: CFTimeInterval) {
        let signpost = Log.signposter.beginInterval("Route links")
        defer { Log.signposter.endInterval("Route links", signpost) }

        let links = prepare(urls, source: source)
        guard !links.isEmpty else { return }
        if app.chooser.isVisible {
            app.chooser.append(links)
            return
        }
        let force = app.settings.overrideModifier.flags.map { modifiers.contains($0) } ?? false
        route(links, forceChooser: force, arrival: arrival)
    }

    /// Links dropped on the menu bar icon or the chooser.
    func handleDropped(_ urls: [URL]) {
        let links = prepare(urls, source: nil)
        guard !links.isEmpty else { return }
        if app.chooser.isVisible { app.chooser.append(links) } else { route(links, forceChooser: false, arrival: nil) }
    }

    /// Always shows the chooser (clipboard, Services menu, App Intent "Open with chooser").
    func showChooser(for urls: [URL], source: SourceApp? = nil) {
        let links = prepare(urls, source: source)
        guard !links.isEmpty else {
            HUD.shared.show(String(localized: "No link found"), symbol: "link.badge.plus")
            return
        }
        app.chooser.present(links)
    }

    /// Routes a link with the rules, as if it had been clicked (App Intent "Open URL with BrowserPick").
    func route(_ urls: [URL]) {
        let links = prepare(urls, source: nil)
        guard !links.isEmpty else { return }
        route(links, forceChooser: false, arrival: nil)
    }

    /// Opens directly in a specific browser (App Intent "Open URL in <Browser>").
    func open(_ urls: [URL], inBrowser bundleID: String, privateWindow: Bool = false) async -> Bool {
        guard bundleID != Bundle.main.bundleIdentifier, let browser = app.browsers.browser(withID: bundleID) else { return false }
        let links = prepare(urls, source: nil)
        await launch(links, browser: browser, target: BrowserTarget(bundleID: bundleID, privateWindow: privateWindow), ruleName: nil)
        return true
    }

    /// The user picked a browser in the chooser.
    func openFromChooser(_ links: [PendingLink], browser: Browser, target: BrowserTarget, remember: RememberChoice) {
        switch remember {
        case .once:
            break
        case .domain:
            if let host = links.first?.ruleHost {
                app.rules.upsertDomainRule(host: host, target: target, origin: .chooser)
                HUD.shared.show(String(localized: "Links to \(host) will open in \(browser.displayName)"), symbol: "checklist")
            }
        case .source:
            if let source = links.first?.source {
                app.rules.upsertSourceRule(bundleID: source.bundleID, name: source.name, target: target)
                HUD.shared.show(String(localized: "Links from \(source.name) will open in \(browser.displayName)"), symbol: "checklist")
            }
        }
        Task { await launch(links, browser: browser, target: target, ruleName: nil) }
    }

    // MARK: - Routing

    private func route(_ links: [PendingLink], forceChooser: Bool, arrival: CFTimeInterval?) {
        let decider = LinkDecider(
            mode: app.settings.effectiveMode,
            fallbackBehavior: app.settings.fallbackBehavior,
            fallbackBrowserID: app.settings.fallbackBrowserID,
            installedBrowserIDs: app.browsers.installedIDs,
            selfBundleID: Bundle.main.bundleIdentifier ?? ""
        )
        var groups: [(target: BrowserTarget, links: [PendingLink], ruleName: String?)] = []
        var chooserLinks: [PendingLink] = []
        var notice: String?

        for var link in links {
            let context = LinkContext(url: link.url, sourceBundleID: link.source?.bundleID)
            let decision = decider.decide(context, engine: app.rules.engine, forceChooser: forceChooser)
            link.url = decision.url
            logDecision(decision, source: link.source)
            switch decision {
            case .open(_, let target, let ruleID):
                let name = ruleID.flatMap { id in app.rules.rules.first { $0.id == id }?.name }
                if let index = groups.firstIndex(where: { $0.target == target }) {
                    groups[index].links.append(link)
                } else {
                    groups.append((target, [link], name))
                }
            case .showChooser(_, let reason):
                chooserLinks.append(link)
                notice = notice ?? self.notice(for: reason)
            case .block(_, let ruleID):
                let name = app.rules.rules.first { $0.id == ruleID }?.name ?? ""
                Log.routing.info("Link ignored by a rule")
                HUD.shared.show(String(localized: "Link ignored by rule “\(name)”"), symbol: "hand.raised.fill")
            }
        }

        for group in groups {
            guard let browser = app.browsers.browser(withID: group.target.bundleID) else {
                chooserLinks += group.links
                continue
            }
            Task { await launch(group.links, browser: browser, target: group.target, ruleName: group.ruleName) }
        }
        if !chooserLinks.isEmpty {
            app.chooser.present(chooserLinks, notice: notice, arrival: arrival)
        }
    }

    /// One line per link: the app it came from and what happened. The host is logged as private; the URL never.
    private func logDecision(_ decision: RoutingDecision, source: SourceApp?) {
        let from = source?.bundleID ?? "unknown"
        let host = decision.url.host() ?? ""
        let outcome: String
        switch decision {
        case .open(_, let target, let ruleID):
            outcome = "open in \(target.bundleID) (rule: \(ruleName(ruleID)))"
        case .showChooser(_, let reason):
            outcome = "chooser (\(reason))"
        case .block(_, let ruleID):
            outcome = "ignored (rule: \(ruleName(ruleID)))"
        }
        Log.routing.notice("Link from \(from, privacy: .public) [\(host, privacy: .private)] → \(outcome, privacy: .public)")
    }

    private func ruleName(_ id: UUID?) -> String {
        id.flatMap { id in app.rules.rules.first { $0.id == id }?.name } ?? "none"
    }

    private func notice(for reason: RoutingDecision.ChooserReason) -> String? {
        switch reason {
        case .browserMissing(let bundleID, let ruleID):
            let browser = BrowserCatalog.lookup(bundleID)?.name ?? bundleID
            if let ruleID, let rule = app.rules.rules.first(where: { $0.id == ruleID }) {
                return String(localized: "Rule “\(rule.name)” uses \(browser), which isn't installed.")
            }
            return String(localized: "The fallback browser (\(browser)) isn't installed.")
        case .noFallback where app.settings.effectiveMode == .paused:
            return String(localized: "Paused, but no fallback browser is set.")
        default:
            return nil
        }
    }

    private func launch(_ links: [PendingLink], browser: Browser, target: BrowserTarget, ruleName: String?) async {
        guard !links.isEmpty else { return }
        let outcome = await BrowserLauncher.open(links.map(\.url), in: browser, target: target) {
            if let started = self.choiceStartedAt {
                let elapsed = (CACurrentMediaTime() - started) * 1000
                Log.perf.notice("Choice→hand-off to browser: \(elapsed, format: .fixed(precision: 2)) ms")
                self.choiceStartedAt = nil
            }
        }
        guard outcome.opened else {
            HUD.shared.show(String(localized: "Couldn't open \(browser.displayName)"), symbol: "exclamationmark.triangle.fill")
            return
        }
        if outcome.privateDegraded {
            HUD.shared.show(
                String(localized: "\(browser.displayName) can't open private windows from other apps — opened normally."),
                symbol: "eye.slash", duration: 4
            )
        }
        app.lastLink = links.last.map { LastLink(host: $0.host, ruleHost: $0.ruleHost, browserName: browser.displayName) }
        guard app.settings.historyEnabled else { return }
        let browserName = target.profileName.map { "\(browser.displayName) (\($0))" } ?? browser.displayName
        for link in links {
            app.history.record(HistoryEntry(
                url: link.url, browserBundleID: browser.id, browserName: browserName,
                sourceBundleID: link.source?.bundleID, sourceName: link.source?.name, ruleName: ruleName
            ))
        }
    }

    // MARK: - Preparation

    private func prepare(_ urls: [URL], source: SourceApp?) -> [PendingLink] {
        var result: [PendingLink] = []
        for raw in urls {
            guard let url = normalize(raw) else { continue }
            var link = PendingLink(original: url, url: url, cleaning: nil, source: source)
            if app.settings.linkCleaningEnabled, url.scheme != "file" {
                let cleaning = URLCleaner.clean(url, options: app.settings.cleaningOptions)
                if cleaning.changed {
                    link.url = cleaning.cleaned
                    link.cleaning = cleaning
                }
            }
            result.append(link)
        }
        return result
    }

    /// Accepts http(s) links, local HTML files and .webloc files; rejects everything else.
    private func normalize(_ url: URL) -> URL? {
        switch url.scheme?.lowercased() {
        case "http", "https":
            return url
        case "file":
            if url.pathExtension.lowercased() == "webloc" {
                guard let data = try? Data(contentsOf: url),
                      let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                      let string = plist["URL"] as? String, let target = URL(string: string) else { return nil }
                return normalize(target)
            }
            return ["html", "htm", "xhtml", "shtml"].contains(url.pathExtension.lowercased()) ? url : nil
        default:
            return nil
        }
    }

    // MARK: - Pause

    func pause(for interval: TimeInterval?) {
        let until = interval.map { Date().addingTimeInterval($0) }
        app.settings.pause(until: until)
        scheduleResume()
    }

    func pauseUntilTomorrow() {
        let calendar = Calendar.current
        let tomorrow = calendar.startOfDay(for: Date()).addingTimeInterval(86_400 + 8 * 3600)
        app.settings.pause(until: tomorrow)
        scheduleResume()
    }

    func resume() {
        resumeWork?.cancel()
        resumeWork = nil
        app.settings.resume()
    }

    /// One-shot timer for the auto-resume — not a polling loop.
    func scheduleResume() {
        resumeWork?.cancel()
        resumeWork = nil
        guard app.settings.routingMode == .paused, let until = app.settings.pausedUntil else { return }
        let delay = until.timeIntervalSinceNow
        guard delay > 0 else {
            app.settings.resume()
            return
        }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.resume() }
        }
        resumeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}

struct LastLink: Hashable {
    let host: String
    let ruleHost: String?
    let browserName: String
}
