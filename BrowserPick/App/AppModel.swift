import AppKit
import BrowserPickCore
import Observation

/// The composition root: owns every service. There is exactly one, created at launch.
@Observable
final class AppModel {
    // swiftlint:disable:next implicitly_unwrapped_optional
    @ObservationIgnored private(set) static var shared: AppModel!

    let settings: AppSettings
    let rules: RulesRepository
    let browsers: BrowserDiscovery
    let defaultBrowser: DefaultBrowserService
    let profiles: ProfileService
    let loginItem: LoginItemService
    let updater: UpdaterService
    let history: HistoryRepository

    /// The most recently routed link (memory only, never persisted) for the menu bar quick rule.
    var lastLink: LastLink?

    // swiftlint:disable implicitly_unwrapped_optional
    @ObservationIgnored private(set) var router: LinkRouter!
    @ObservationIgnored private(set) var chooser: ChooserController!
    @ObservationIgnored private(set) var windows: WindowManager!
    @ObservationIgnored private(set) var statusItem: StatusItemController!
    // swiftlint:enable implicitly_unwrapped_optional

    /// UI tests run against a throwaway preferences suite and rules file, never the user's data.
    static let isUITesting = ProcessInfo.processInfo.arguments.contains("-uiTesting")

    init() {
        let settings: AppSettings
        if Self.isUITesting, let defaults = UserDefaults(suiteName: "com.macloving.browserpick.uitests") {
            defaults.removePersistentDomain(forName: "com.macloving.browserpick.uitests")
            settings = AppSettings(defaults: defaults)
            rules = RulesRepository(url: FileManager.default.temporaryDirectory.appending(path: "uitest-rules-\(UUID().uuidString).json"))
            if let domain = UserDefaults.standard.string(forKey: "seedRuleDomain") {
                let browser = UserDefaults.standard.string(forKey: "seedRuleBrowser") ?? "com.apple.Safari"
                rules.add(Rule.domain(domain, opensIn: BrowserTarget(bundleID: browser)))
            }
        } else {
            settings = AppSettings()
            rules = RulesRepository()
        }
        self.settings = settings
        browsers = BrowserDiscovery(settings: settings)
        defaultBrowser = DefaultBrowserService(settings: settings)
        profiles = ProfileService(settings: settings)
        LaunchTrace.mark("settings+rules loaded")
        loginItem = LoginItemService()
        updater = UpdaterService()
        LaunchTrace.mark("sparkle created")
        history = HistoryRepository(settings: settings)
        Self.shared = self
        router = LinkRouter(app: self)
        browsers.refresh()
        LaunchTrace.mark("browsers discovered")
        chooser = ChooserController(app: self)
        LaunchTrace.mark("chooser created")
        windows = WindowManager(app: self)
        statusItem = StatusItemController(app: self)
    }

    /// Deletes everything BrowserPick stored locally: rules, history, preferences, bookmarks.
    func deleteAllLocalData() {
        profiles.revokeAll()
        rules.rules = []
        try? rules.deleteFile()
        history.clear()
        settings.resetAll()
    }
}
