import AppKit
import BrowserPickCore
import SwiftUI

/// Owns the pre-warmed chooser panel. The panel and its SwiftUI hierarchy are created once at launch
/// and kept alive while hidden, so presenting is just "update model, position, order front".
final class ChooserController {
    let model = ChooserModel()
    private let panel = ChooserPanel()
    private unowned let app: AppModel
    private var hostingView: ChooserHostingView<ChooserRootView>?
    private var countdownWork: DispatchWorkItem?
    private var countdownRemaining: TimeInterval = 0
    private var countdownStartedAt: Date?
    private var arrivalTime: CFTimeInterval?

    var isVisible: Bool { panel.isVisible }
    var window: NSWindow { panel }

    init(app: AppModel) {
        self.app = app
        let host = ChooserHostingView(rootView: ChooserRootView(model: model, controller: self))
        // Publishes the SwiftUI ideal size (for `fittingSize`); the panel follows later changes
        // through `contentSizeChanged`.
        host.sizingOptions = [.intrinsicContentSize]
        hostingView = host
        panel.hostView = host
        panel.keyHandler = { [weak self] event in self?.handleKey(event) ?? false }
        panel.onMove = { [weak self] origin in
            guard let self, self.app.settings.chooserPosition == .remember else { return }
            self.app.settings.lastPanelOrigin = NSPoint(x: origin.x, y: self.panel.frame.maxY)
        }
    }

    /// Lays the view hierarchy out once with realistic content so the first real presentation is instant.
    func prewarm() {
        model.browsers = app.browsers.visible
        model.links = [PendingLink(original: URL(string: "https://example.com")!, url: URL(string: "https://example.com")!, source: nil)]
        hostingView?.layoutSubtreeIfNeeded()
        panel.resize(to: hostingView?.fittingSize ?? panel.frame.size)
        model.links = []
    }

    // MARK: - Presenting

    func present(_ links: [PendingLink], notice: String? = nil, arrival: CFTimeInterval? = nil) {
        guard !links.isEmpty else { return }
        if isVisible {
            append(links)
            return
        }
        arrivalTime = arrival
        model.browsers = app.browsers.visible
        model.fallbackID = app.settings.fallbackBrowserID
        model.links = links
        model.selection = model.fallbackIndex ?? 0
        model.page = .browsers
        model.rememberExpanded = false
        model.remember = .once
        model.optionsFor = nil
        model.notice = notice
        model.copiedMessage = nil
        model.presentationID = UUID()
        app.profiles.reloadAll()

        hostingView?.layoutSubtreeIfNeeded()
        let size = hostingView?.fittingSize ?? panel.frame.size
        panel.present(at: NSRect(origin: origin(for: size), size: size), animated: true)
        logLatency()
        NSAccessibility.post(element: panel, notification: .created)
        startCountdownIfNeeded()
    }

    /// Called by the root view whenever its laid-out size changes (sections opening, more links).
    func contentSizeChanged(_ size: CGSize) {
        guard isVisible else { return }
        panel.resize(to: size)
    }

    func append(_ links: [PendingLink]) {
        let known = Set(model.links.map(\.url))
        model.links += links.filter { !known.contains($0.url) }
    }

    func dismiss() {
        cancelCountdown()
        panel.orderOut(nil)
        model.optionsFor = nil
        model.links = []
    }

    private func logLatency() {
        guard let arrivalTime else { return }
        CATransaction.flush()
        let elapsed = (CACurrentMediaTime() - arrivalTime) * 1000
        let wallClock = Date().timeIntervalSince1970
        Log.perf.notice("URL→chooser visible: \(elapsed, format: .fixed(precision: 1)) ms (visible at \(wallClock, format: .fixed(precision: 3)))")
        self.arrivalTime = nil
    }

    private func origin(for size: NSSize) -> NSPoint {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        var origin: NSPoint
        switch app.settings.chooserPosition {
        case .center:
            origin = NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2 + visible.height * 0.1)
        case .remember:
            if let saved = app.settings.lastPanelOrigin,
               let savedScreen = NSScreen.screens.first(where: { $0.frame.contains(saved) }) {
                origin = NSPoint(x: saved.x, y: saved.y - size.height)
                return clamp(origin, size, savedScreen.visibleFrame)
            }
            fallthrough
        case .nearCursor:
            origin = NSPoint(x: mouse.x - size.width / 2, y: mouse.y - size.height - 12)
        }
        return clamp(origin, size, visible)
    }

    private func clamp(_ point: NSPoint, _ size: NSSize, _ visible: NSRect) -> NSPoint {
        NSPoint(
            x: min(max(point.x, visible.minX + 8), visible.maxX - size.width - 8),
            y: min(max(point.y, visible.minY + 8), visible.maxY - size.height - 8)
        )
    }

    // MARK: - Actions

    func choose(_ index: Int, privateWindow: Bool = false, profile: BrowserProfile? = nil) {
        guard model.browsers.indices.contains(index) else { return }
        app.router.choiceStartedAt = CACurrentMediaTime()
        let browser = model.browsers[index]
        let target = BrowserTarget(bundleID: browser.id, profile: profile?.id, profileName: profile?.name, privateWindow: privateWindow)
        let links = model.links
        let remember = model.remember
        dismiss()
        app.router.openFromChooser(links, browser: browser, target: target, remember: remember)
    }

    func openFallback() {
        if let index = model.fallbackIndex ?? (model.browsers.isEmpty ? nil : 0) {
            choose(index)
        }
    }

    func copy(clean: Bool) {
        guard let url = model.primary?.url else { return }
        let text = clean ? URLCleaner.clean(url, options: .all).cleaned.absoluteString : url.absoluteString
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        model.copiedMessage = clean ? String(localized: "Copied clean link") : String(localized: "Copied link")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            MainActor.assumeIsolated { self?.model.copiedMessage = nil }
        }
    }

    func undoCleaning() {
        guard !model.links.isEmpty else { return }
        for index in model.links.indices where model.links[index].cleaning != nil {
            model.links[index].url = model.links[index].original
            model.links[index].cleaning = nil
        }
    }

    func toggleOptions(for browserID: String) {
        model.optionsFor = model.optionsFor == browserID ? nil : browserID
        pauseCountdown()
    }

    func requestProfiles(for browser: Browser) {
        cancelCountdown()
        if app.profiles.requestAccess(for: browser) {
            model.optionsFor = browser.id
        }
        panel.makeKeyAndOrderFront(nil)
    }

    // MARK: - Keyboard

    func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let characters = event.charactersIgnoringModifiers?.lowercased() ?? ""
        pauseCountdown()

        if flags.contains(.command) {
            return handleCommandKey(characters, shift: flags.contains(.shift))
        }
        if let handled = handleNavigationKey(event.keyCode, flags: flags) {
            return handled
        }
        if characters == "?" || (characters == "/" && flags.contains(.shift)) {
            model.page = model.page == .shortcuts ? .browsers : .shortcuts
            return true
        }
        // R opens "Remember this choice". Tab and Space keep their standard macOS meaning
        // (move focus, press the focused control), so Full Keyboard Access works in the picker.
        if characters == "r", flags.isDisjoint(with: [.option, .control]) {
            model.rememberExpanded.toggle()
            return true
        }
        if let digit = Int(characters), (1...9).contains(digit), model.browsers.indices.contains(digit - 1) {
            if flags.contains(.option) {
                model.selection = digit - 1
                toggleOptions(for: model.browsers[digit - 1].id)
            } else {
                choose(digit - 1)
            }
            return true
        }
        return false
    }

    private func handleCommandKey(_ characters: String, shift: Bool) -> Bool {
        switch characters {
        case "c": copy(clean: shift); return true
        case "z": undoCleaning(); return true
        case "w", ".": dismiss(); return true
        case "/": model.page = model.page == .shortcuts ? .browsers : .shortcuts; return true
        case ",": dismiss(); app.windows.showSettings(); return true
        default: return false
        }
    }

    /// Escape, Return and arrows. Returns nil for keys it doesn't handle.
    private func handleNavigationKey(_ keyCode: UInt16, flags: NSEvent.ModifierFlags) -> Bool? {
        switch keyCode {
        case 53: // Escape
            if model.page == .shortcuts { model.page = .browsers } else if model.optionsFor != nil { model.optionsFor = nil } else { dismiss() }
            return true
        case 36, 76: // Return, keypad Enter
            if flags.contains(.shift), let browser = model.selectedBrowser, browser.supportsPrivate {
                choose(model.selection, privateWindow: true)
            } else {
                choose(model.selection)
            }
            return true
        case 123: model.moveSelection(by: -1); return true // ←
        case 124: model.moveSelection(by: 1); return true // →
        case 125: // ↓
            if model.rememberExpanded { model.cycleRemember(forward: true) } else { model.moveSelection(by: model.columns) }
            return true
        case 126: // ↑
            if model.rememberExpanded { model.cycleRemember(forward: false) } else { model.moveSelection(by: -model.columns) }
            return true
        default:
            return nil
        }
    }

    // MARK: - Auto-dismiss countdown

    private func startCountdownIfNeeded() {
        cancelCountdown()
        guard app.settings.autoDismissEnabled, model.fallbackIndex != nil else {
            model.countdownSeconds = nil
            return
        }
        let seconds = app.settings.autoDismissSeconds
        model.countdownSeconds = seconds
        model.countdownProgress = 1
        countdownRemaining = TimeInterval(seconds)
        resumeCountdown()
    }

    func setHovering(_ hovering: Bool) {
        model.isHovering = hovering
        if hovering { pauseCountdown() } else if model.countdownSeconds != nil, model.optionsFor == nil { resumeCountdown() }
    }

    private func resumeCountdown() {
        guard model.countdownSeconds != nil, countdownWork == nil, countdownRemaining > 0 else { return }
        countdownStartedAt = Date()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.openFallback() }
        }
        countdownWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + countdownRemaining, execute: work)
        let duration = countdownRemaining
        withAnimation(.linear(duration: duration)) { model.countdownProgress = 0 }
    }

    private func pauseCountdown() {
        guard let work = countdownWork, let started = countdownStartedAt, let total = model.countdownSeconds else { return }
        work.cancel()
        countdownWork = nil
        countdownRemaining = max(0, countdownRemaining - Date().timeIntervalSince(started))
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { model.countdownProgress = countdownRemaining / TimeInterval(total) }
    }

    fileprivate func cancelCountdown() {
        countdownWork?.cancel()
        countdownWork = nil
        countdownStartedAt = nil
    }
}

#if DEBUG
// MARK: - Snapshot support (Debug builds only)

extension ChooserController {
    /// Presents the chooser with sample content for visual checks: `-snapshotChooser <state>`, where
    /// state is `default`, `remember`, `options`, `shortcuts` or `cleaned`. With `-snapshotOffscreen YES`
    /// the panel sits below the desktop picture, never becomes key and is never visible to the user.
    func presentForSnapshot(_ state: String, offscreen: Bool) {
        // `-snapshotDark YES`: render in Dark Mode regardless of the Mac's setting.
        if UserDefaults.standard.bool(forKey: "snapshotDark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        let source = SourceApp(bundleID: "com.apple.MobileSMS", name: "Messages",
                               icon: NSWorkspace.shared.icon(forFile: "/System/Applications/Messages.app"))
        let original = URL(string: "https://www.nytimes.com/2026/11/14/technology/apple-macos-review.html?utm_source=messages&fbclid=abc123")!
        var link = PendingLink(original: original, url: original, source: source)
        if state == "cleaned" {
            let result = URLCleaner.clean(original, options: .all)
            link.url = result.cleaned
            link.cleaning = result
        }
        present([link])
        cancelCountdown()
        switch state {
        case "remember":
            model.rememberExpanded = true
            model.remember = .domain
        case "options":
            if let browser = model.browsers.first(where: \.supportsPrivate) ?? model.browsers.first {
                model.optionsFor = browser.id
            }
        case "shortcuts":
            model.page = .shortcuts
        default:
            break
        }
        hostingView?.layoutSubtreeIfNeeded()
        if let size = hostingView?.fittingSize { panel.resize(to: size) }
        if offscreen {
            // Below the desktop picture: on screen for the window server (so it can be captured with
            // `screencapture -l`), but covered by the wallpaper, never key and never clickable.
            panel.resignKey()
            panel.ignoresMouseEvents = true
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
            if let visible = NSScreen.main?.visibleFrame {
                panel.setFrameOrigin(NSPoint(x: visible.minX + 40, y: visible.minY + 40))
            }
        }
        panel.alphaValue = 1
        panel.refreshShadow()
        print("SNAPSHOT_WINDOW \(panel.windowNumber)")
        fflush(stdout)
        if UserDefaults.standard.bool(forKey: "snapshotProbe") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { MainActor.assumeIsolated { self.runHitAreaProbe() } }
        }
    }

    // MARK: Hit-area probe

    /// `-snapshotProbe YES` (use with the `cleaned` state): sends real mouse clicks to the off-screen panel only
    /// (never to the user's pointer or other windows) just outside each small control's visible shape, and
    /// prints PASS/FAIL for whether the enlarged hit area caught the click.
    private func runHitAreaProbe() {
        let steps: [(name: String, id: String, dx: CGFloat, check: () -> Bool)] = [
            ("click centre of ? shows shortcuts (control)", "chooser.shortcuts", 0, { [unowned self] in model.page == .shortcuts }),
            ("click centre of ? again goes back (control)", "chooser.shortcuts", 0, { [unowned self] in model.page == .browsers }),
            ("click 9 pt left of Close does nothing", "chooser.close", -9, { [unowned self] in panel.isVisible && model.page == .browsers }),
            ("click 4 pt right of Undo undoes cleaning", "chooser.undoCleaning", 4, { [unowned self] in model.primary?.cleaning == nil }),
            ("click 3 pt right of ? shows shortcuts", "chooser.shortcuts", 3, { [unowned self] in model.page == .shortcuts }),
            ("click 3 pt left of Close closes the picker", "chooser.close", -3, { [unowned self] in !panel.isVisible })
        ]
        func run(_ index: Int) {
            guard index < steps.count else { print("PROBE_DONE"); fflush(stdout); return }
            let step = steps[index]
            guard let frame = DebugFrames.frames[step.id], let host = hostingView else {
                print("PROBE FAIL \(step.name): no frame for \(step.id)"); fflush(stdout); return run(index + 1)
            }
            let x = step.dx == 0 ? frame.midX : step.dx < 0 ? frame.minX + step.dx : frame.maxX + step.dx
            let point = host.convert(NSPoint(x: x, y: frame.midY), to: nil)
            send(.leftMouseDown, at: point)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                MainActor.assumeIsolated {
                    self.send(.leftMouseUp, at: point)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        MainActor.assumeIsolated {
                            print("PROBE \(step.check() ? "PASS" : "FAIL") \(step.name) (control \(Int(frame.width))×\(Int(frame.height)) pt)")
                            fflush(stdout)
                            run(index + 1)
                        }
                    }
                }
            }
        }
        run(0)
    }

    private func send(_ type: NSEvent.EventType, at point: NSPoint) {
        guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                             pressure: type == .leftMouseDown ? 1 : 0) else { return }
        panel.sendEvent(event)
    }
}
#endif
