import AppKit
import BrowserPickCore
import Observation

/// Where the chooser panel appears.
enum ChooserPosition: String, CaseIterable, Identifiable {
    case nearCursor
    case center
    case remember

    var id: String { rawValue }
    var title: String {
        switch self {
        case .nearCursor: String(localized: "Near the pointer")
        case .center: String(localized: "Center of screen")
        case .remember: String(localized: "Where I last left it")
        }
    }
}

/// The modifier that forces the chooser even when a rule matches.
enum OverrideModifier: String, CaseIterable, Identifiable {
    case option
    case shift
    case control
    case none

    var id: String { rawValue }
    var title: String {
        switch self {
        case .option: "⌥ Option"
        case .shift: "⇧ Shift"
        case .control: "⌃ Control"
        case .none: String(localized: "None")
        }
    }

    var flags: NSEvent.ModifierFlags? {
        switch self {
        case .option: .option
        case .shift: .shift
        case .control: .control
        case .none: nil
        }
    }
}

/// User preferences, persisted to `UserDefaults`. Every property writes through on change.
@Observable
final class AppSettings {
    enum Key {
        static let routingMode = "routingMode"
        static let pausedUntil = "pausedUntil"
        static let fallbackBehavior = "fallbackBehavior"
        static let fallbackBrowserID = "fallbackBrowserID"
        static let previousDefaultBrowserID = "previousDefaultBrowserID"
        static let chooserPosition = "chooserPosition"
        static let lastPanelOrigin = "lastPanelOrigin"
        static let overrideModifier = "overrideModifier"
        static let autoDismissEnabled = "autoDismissEnabled"
        static let autoDismissSeconds = "autoDismissSeconds"
        static let showDockIcon = "showDockIcon"
        static let showMenuBarIcon = "showMenuBarIcon"
        static let linkCleaningEnabled = "linkCleaningEnabled"
        static let cleaningOptions = "cleaningOptions"
        static let historyEnabled = "historyEnabled"
        static let historyRetention = "historyRetention"
        static let browserOrder = "browserOrder"
        static let hiddenBrowsers = "hiddenBrowsers"
        static let customLabels = "customLabels"
        static let profilesEnabled = "profilesEnabled"
        static let privateLimitationExplained = "privateLimitationExplained"
        static let onboardingVersion = "onboardingCompletedVersion"
        static let handleHTMLFiles = "handleHTMLFiles"
        static let previousHTMLHandlerID = "previousHTMLHandlerID"
    }

    /// Bump when onboarding changes enough to show again ("What's new").
    static let currentOnboardingVersion = 1

    @ObservationIgnored let defaults: UserDefaults

    var routingMode: RoutingMode { didSet { defaults.set(routingMode.rawValue, forKey: Key.routingMode) } }
    var pausedUntil: Date? { didSet { defaults.set(pausedUntil, forKey: Key.pausedUntil) } }
    var fallbackBehavior: FallbackBehavior { didSet { defaults.set(fallbackBehavior.rawValue, forKey: Key.fallbackBehavior) } }
    var fallbackBrowserID: String? { didSet { defaults.set(fallbackBrowserID, forKey: Key.fallbackBrowserID) } }
    var previousDefaultBrowserID: String? { didSet { defaults.set(previousDefaultBrowserID, forKey: Key.previousDefaultBrowserID) } }
    var chooserPosition: ChooserPosition { didSet { defaults.set(chooserPosition.rawValue, forKey: Key.chooserPosition) } }
    var lastPanelOrigin: CGPoint? {
        didSet { defaults.set(lastPanelOrigin.map { NSStringFromPoint($0) }, forKey: Key.lastPanelOrigin) }
    }
    var overrideModifier: OverrideModifier { didSet { defaults.set(overrideModifier.rawValue, forKey: Key.overrideModifier) } }
    var autoDismissEnabled: Bool { didSet { defaults.set(autoDismissEnabled, forKey: Key.autoDismissEnabled) } }
    var autoDismissSeconds: Int { didSet { defaults.set(autoDismissSeconds, forKey: Key.autoDismissSeconds) } }
    var showDockIcon: Bool { didSet { defaults.set(showDockIcon, forKey: Key.showDockIcon) } }
    var showMenuBarIcon: Bool { didSet { defaults.set(showMenuBarIcon, forKey: Key.showMenuBarIcon) } }
    var linkCleaningEnabled: Bool { didSet { defaults.set(linkCleaningEnabled, forKey: Key.linkCleaningEnabled) } }
    var cleaningOptions: CleaningOptions { didSet { storeJSON(cleaningOptions, Key.cleaningOptions) } }
    var historyEnabled: Bool { didSet { defaults.set(historyEnabled, forKey: Key.historyEnabled) } }
    var historyRetention: HistoryRetention { didSet { defaults.set(historyRetention.rawValue, forKey: Key.historyRetention) } }
    var browserOrder: [String] { didSet { defaults.set(browserOrder, forKey: Key.browserOrder) } }
    var hiddenBrowsers: Set<String> { didSet { defaults.set(Array(hiddenBrowsers).sorted(), forKey: Key.hiddenBrowsers) } }
    var customLabels: [String: String] { didSet { defaults.set(customLabels, forKey: Key.customLabels) } }
    var profilesEnabled: Set<String> { didSet { defaults.set(Array(profilesEnabled).sorted(), forKey: Key.profilesEnabled) } }
    var privateLimitationExplained: Bool {
        didSet { defaults.set(privateLimitationExplained, forKey: Key.privateLimitationExplained) }
    }
    var onboardingVersion: Int { didSet { defaults.set(onboardingVersion, forKey: Key.onboardingVersion) } }
    var handleHTMLFiles: Bool { didSet { defaults.set(handleHTMLFiles, forKey: Key.handleHTMLFiles) } }
    var previousHTMLHandlerID: String? { didSet { defaults.set(previousHTMLHandlerID, forKey: Key.previousHTMLHandlerID) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        SettingsMigrator.migrate(defaults)
        routingMode = defaults.string(forKey: Key.routingMode).flatMap(RoutingMode.init) ?? .useRules
        pausedUntil = defaults.object(forKey: Key.pausedUntil) as? Date
        fallbackBehavior = defaults.string(forKey: Key.fallbackBehavior).flatMap(FallbackBehavior.init) ?? .askMe
        fallbackBrowserID = defaults.string(forKey: Key.fallbackBrowserID)
        previousDefaultBrowserID = defaults.string(forKey: Key.previousDefaultBrowserID)
        chooserPosition = defaults.string(forKey: Key.chooserPosition).flatMap(ChooserPosition.init) ?? .nearCursor
        lastPanelOrigin = defaults.string(forKey: Key.lastPanelOrigin).map { NSPointFromString($0) }
        overrideModifier = defaults.string(forKey: Key.overrideModifier).flatMap(OverrideModifier.init) ?? .option
        autoDismissEnabled = defaults.bool(forKey: Key.autoDismissEnabled)
        let seconds = defaults.integer(forKey: Key.autoDismissSeconds)
        autoDismissSeconds = seconds == 0 ? 8 : min(15, max(3, seconds))
        showDockIcon = defaults.bool(forKey: Key.showDockIcon)
        showMenuBarIcon = defaults.object(forKey: Key.showMenuBarIcon) as? Bool ?? true
        linkCleaningEnabled = defaults.bool(forKey: Key.linkCleaningEnabled)
        cleaningOptions = Self.loadJSON(CleaningOptions.self, defaults, Key.cleaningOptions) ?? CleaningOptions()
        historyEnabled = defaults.bool(forKey: Key.historyEnabled)
        historyRetention = defaults.string(forKey: Key.historyRetention).flatMap(HistoryRetention.init) ?? .week
        browserOrder = defaults.stringArray(forKey: Key.browserOrder) ?? []
        hiddenBrowsers = Set(defaults.stringArray(forKey: Key.hiddenBrowsers) ?? [])
        customLabels = defaults.dictionary(forKey: Key.customLabels) as? [String: String] ?? [:]
        profilesEnabled = Set(defaults.stringArray(forKey: Key.profilesEnabled) ?? [])
        privateLimitationExplained = defaults.bool(forKey: Key.privateLimitationExplained)
        onboardingVersion = defaults.integer(forKey: Key.onboardingVersion)
        handleHTMLFiles = defaults.bool(forKey: Key.handleHTMLFiles)
        previousHTMLHandlerID = defaults.string(forKey: Key.previousHTMLHandlerID)
    }

    var needsOnboarding: Bool { onboardingVersion < Self.currentOnboardingVersion }

    /// The mode actually in force, taking a timed pause into account.
    var effectiveMode: RoutingMode {
        if routingMode == .paused, let until = pausedUntil, until <= Date() { return .useRules }
        return routingMode
    }

    func pause(until date: Date?) {
        pausedUntil = date
        routingMode = .paused
    }

    func resume() {
        pausedUntil = nil
        routingMode = .useRules
    }

    /// Removes every preference BrowserPick has stored.
    func resetAll() {
        if let domain = Bundle.main.bundleIdentifier {
            defaults.removePersistentDomain(forName: domain)
        }
    }

    private func storeJSON<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    private static func loadJSON<T: Decodable>(_ type: T.Type, _ defaults: UserDefaults, _ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
}
