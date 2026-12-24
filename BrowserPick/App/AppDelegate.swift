import AppKit
import BrowserPickCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    // swiftlint:disable:next implicitly_unwrapped_optional
    private var app: AppModel!
    private let services = ServicesProvider()
    private var pendingURLs: [(urls: [URL], source: SourceApp?, modifiers: NSEvent.ModifierFlags, arrival: CFTimeInterval)] = []
    private var launched = false
    private var pendingRulesFiles: [URL] = []

    private func importRules(_ files: [URL]) {
        for file in files {
            RulesImporter.confirmAndImport(file, into: app.rules, browsers: app.browsers)
        }
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        LaunchTrace.mark("willFinishLaunching")
        Log.signposter.emitEvent("Will finish launching")
        NSApp.setActivationPolicy(UserDefaults.standard.bool(forKey: AppSettings.Key.showDockIcon) ? .regular : .accessory)
        NSApp.mainMenu = MainMenu.build()
        // Development aid for checking both appearances without changing System Settings.
        switch UserDefaults.standard.string(forKey: "forceAppearance") {
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        default: break
        }
        LaunchTrace.mark("menu built")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let launchSignpost = Log.signposter.beginInterval("Launch")
        LaunchTrace.mark("didFinishLaunching")
        app = AppModel()
        LaunchTrace.mark("services ready")
        launched = true

        // Launched by a link (cold start): show the chooser first, set everything else up after.
        let queued = pendingURLs
        pendingURLs.removeAll()
        if queued.isEmpty {
            app.chooser.prewarm()
            LaunchTrace.mark("chooser prewarmed")
        }
        for item in queued {
            app.router.receive(item.urls, source: item.source, modifiers: item.modifiers, arrival: item.arrival)
        }
        Log.signposter.endInterval("Launch", launchSignpost)

        DispatchQueue.main.async { [self] in
            MainActor.assumeIsolated { finishDeferredLaunch() }
        }
    }

    /// Work that isn't needed to show the first chooser.
    private func finishDeferredLaunch() {
        app.statusItem.update()
        app.updater.start()
        NSApp.servicesProvider = services
        NSUpdateDynamicServices()
        app.browsers.startWatching()
        app.router.scheduleResume()
        app.history.loadIfNeeded() // Drops entries older than the retention period.
        if !AppModel.isUITesting { DefaultBrowserService.registerWithLaunchServices() }
        LaunchTrace.mark("deferred setup done")
        if !pendingRulesFiles.isEmpty {
            let files = pendingRulesFiles
            pendingRulesFiles.removeAll()
            importRules(files)
        }

        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-forceOnboarding") || (app.settings.needsOnboarding && !arguments.contains("-skipOnboarding")) {
            app.windows.showOnboarding()
        }
        if arguments.contains("-showSettings") {
            let pane = UserDefaults.standard.string(forKey: "settingsPane").flatMap(SettingsPane.init(rawValue:))
            app.windows.showSettings(pane)
        }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "snapshotOnboarding") {
            // The app is sandboxed, so it writes into its own temporary folder; the caller copies the files out.
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("onboarding-snapshots")
            try? FileManager.default.removeItem(at: dir)
            do {
                let files = try BrowserPickOnboarding.writeSnapshots(app: app, to: dir)
                print("ONBOARDING_SNAPSHOTS \(files.count) \(dir.path)")
            } catch {
                print("ONBOARDING_SNAPSHOTS 0 \(error.localizedDescription)")
            }
            fflush(stdout)
        }
        if let state = UserDefaults.standard.string(forKey: "snapshotChooser") {
            app.chooser.presentForSnapshot(state, offscreen: UserDefaults.standard.bool(forKey: "snapshotOffscreen"))
        }
        #endif
    }

    /// The fastest path for links: macOS hands every batch of URLs here, as one Apple Event.
    func application(_ application: NSApplication, open urls: [URL]) {
        let arrival = CACurrentMediaTime()
        let rulesFiles = urls.filter(RulesImporter.isRulesFile)
        if !rulesFiles.isEmpty {
            let links = urls.filter { !RulesImporter.isRulesFile($0) }
            if launched {
                DispatchQueue.main.async { [self] in
                    MainActor.assumeIsolated { importRules(rulesFiles) }
                }
            } else {
                pendingRulesFiles += rulesFiles
            }
            guard !links.isEmpty else { return }
            self.application(application, open: links)
            return
        }
        // Read the sender and modifier keys *now*, while the Apple Event is current.
        let source = SourceAppResolver.currentEventSource()
        let modifiers = NSEvent.modifierFlags
        Log.signposter.emitEvent("URL arrived")
        if !launched { LaunchTrace.mark("URL arrived (queued)") }
        guard launched else {
            pendingURLs.append((urls, source, modifiers, arrival))
            return
        }
        app.router.receive(urls, source: source, modifiers: modifiers, arrival: arrival)
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        application(sender, open: filenames.map { URL(filePath: $0) })
        sender.reply(toOpenOrPrint: .success)
    }

    /// Re-opening the app from /Applications (e.g. with the menu bar icon hidden) shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { app.windows.showSettings() }
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard launched else { return }
        app.defaultBrowser.refresh()
        app.browsers.scheduleRefresh()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let app else { return .terminateNow }
        Task {
            await app.rules.flush()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
}

/// Services menu provider: "Open with BrowserPick…" on selected text or links.
final class ServicesProvider: NSObject {
    @objc func openSelectionService(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = DropSupport.urls(from: pasteboard)
        guard !urls.isEmpty else {
            error.pointee = String(localized: "The selection doesn't contain a web link.") as NSString
            return
        }
        AppModel.shared.router.showChooser(for: urls)
    }
}
