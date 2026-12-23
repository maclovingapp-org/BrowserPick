import Foundation
import MaclovingKit
import Observation
import Sparkle

/// Updates from macloving.app through MaclovingKit (Sparkle 2 with Macloving's feed and beta channel).
/// Automatic checks are off until the user opts in. The only network request BrowserPick ever makes is
/// Sparkle's appcast fetch, performed inside Sparkle's sandboxed Downloader XPC service.
@Observable
final class UpdaterService {
    /// Created by `start()`, after launch, so Sparkle never delays the first chooser.
    @ObservationIgnored private var macloving: Macloving?
    private(set) var canCheck = true

    var automaticallyChecks: Bool {
        didSet { updater.automaticallyChecksForUpdates = automaticallyChecks }
    }

    var checkInterval: TimeInterval {
        didSet { updater.updateCheckInterval = checkInterval }
    }

    /// "Get Beta Updates": versions tagged -beta.N as well as stable ones.
    var betaUpdates: Bool {
        didSet { start(); macloving?.updates.betaUpdates = betaUpdates }
    }

    @ObservationIgnored private var observation: NSKeyValueObservation?

    init() {
        // Sparkle's own preference keys, read before the updater exists (Info.plist supplies the defaults).
        let defaults = UserDefaults.standard
        automaticallyChecks = defaults.object(forKey: "SUEnableAutomaticChecks") as? Bool
            ?? Bundle.main.object(forInfoDictionaryKey: "SUEnableAutomaticChecks") as? Bool ?? false
        checkInterval = defaults.object(forKey: "SUScheduledCheckInterval") as? TimeInterval
            ?? Bundle.main.object(forInfoDictionaryKey: "SUScheduledCheckInterval") as? TimeInterval ?? 86_400
        betaUpdates = defaults.bool(forKey: "macloving.betaUpdates")
    }

    func start() {
        guard macloving == nil else { return }
        let macloving = Macloving(appSlug: "browserpick")
        self.macloving = macloving
        let updater = macloving.updates.controller.updater
        canCheck = updater.canCheckForUpdates
        observation = updater.observe(\.canCheckForUpdates, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                guard let self, let updater = self.macloving?.updates.controller.updater else { return }
                self.canCheck = updater.canCheckForUpdates
            }
        }
    }

    private var updater: SPUUpdater {
        start()
        // swiftlint:disable:next force_unwrapping
        return macloving!.updates.controller.updater
    }

    var lastCheck: Date? { macloving?.updates.controller.updater.lastUpdateCheckDate }

    func checkForUpdates() {
        start()
        macloving?.updates.checkForUpdates()
    }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }
}
