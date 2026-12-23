import AppKit
import BrowserPickCore
import Observation

/// Lists Chromium / Firefox profiles. Opt-in per browser: the user grants read access to the
/// browser's settings folder through a standard Open panel, persisted as a security-scoped bookmark.
@Observable
final class ProfileService {
    private(set) var profiles: [String: [BrowserProfile]] = [:]

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let defaults: UserDefaults
    private static let bookmarkPrefix = "profileBookmark."
    private static let bookmarkOptions: URL.BookmarkCreationOptions = [.withSecurityScope, .securityScopeAllowOnlyReadAccess]

    init(settings: AppSettings, defaults: UserDefaults = .standard) {
        self.settings = settings
        self.defaults = defaults
    }

    func profiles(for bundleID: String) -> [BrowserProfile] {
        guard settings.profilesEnabled.contains(bundleID) else { return [] }
        return profiles[bundleID] ?? []
    }

    func hasAccess(_ bundleID: String) -> Bool {
        defaults.data(forKey: Self.bookmarkPrefix + bundleID) != nil
    }

    /// Reloads every enabled browser's profile list off the main thread.
    func reloadAll() {
        for id in settings.profilesEnabled {
            reload(id)
        }
    }

    func reload(_ bundleID: String) {
        guard let known = BrowserCatalog.lookup(bundleID), known.supportsProfiles,
              let folder = resolveBookmark(bundleID) else { return }
        let engine = known.engine
        Task {
            let parsed = await Self.read(folder: folder, engine: engine)
            if self.profiles[bundleID] != parsed { self.profiles[bundleID] = parsed }
        }
    }

    @concurrent
    private static func read(folder: URL, engine: BrowserEngine) async -> [BrowserProfile] {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        switch engine {
        case .gecko:
            guard let text = try? String(contentsOf: folder.appending(path: FirefoxProfiles.fileName), encoding: .utf8) else { return [] }
            return FirefoxProfiles.parse(text)
        default:
            guard let data = try? Data(contentsOf: folder.appending(path: ChromiumProfiles.fileName)) else { return [] }
            return ChromiumProfiles.parse(data)
        }
    }

    /// Shows an Open panel pointed at the browser's settings folder. Returns true when access was granted.
    func requestAccess(for browser: Browser) -> Bool {
        guard let known = browser.known, let folderName = known.profileFolder else { return false }
        let expected = RealHome.url?
            .appending(path: "Library/Application Support", directoryHint: .isDirectory)
            .appending(path: folderName, directoryHint: .isDirectory)
        let fileName = known.engine == .gecko ? FirefoxProfiles.fileName : ChromiumProfiles.fileName

        let panel = NSOpenPanel()
        panel.title = String(localized: "Allow access to \(browser.displayName) profiles")
        panel.message = String(localized: """
            To list your \(browser.displayName) profiles, BrowserPick reads one small settings file (“\(fileName)”) in this folder. \
            It only reads profile names and colours. Click Allow Access.
            """)
        panel.prompt = String(localized: "Allow Access")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = false
        panel.directoryURL = expected
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        guard FileManager.default.fileExists(atPath: url.appending(path: fileName).path) else {
            let alert = NSAlert()
            alert.messageText = String(localized: "That folder doesn't contain \(browser.displayName) profiles")
            alert.informativeText = String(localized: "Choose the folder named “\(expected?.lastPathComponent ?? folderName)” inside Library › Application Support.")
            alert.runModal()
            return false
        }
        do {
            let bookmark = try url.bookmarkData(options: Self.bookmarkOptions, includingResourceValuesForKeys: nil, relativeTo: nil)
            defaults.set(bookmark, forKey: Self.bookmarkPrefix + browser.id)
            settings.profilesEnabled.insert(browser.id)
            reload(browser.id)
            return true
        } catch {
            Log.browsers.error("Bookmark failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func revokeAccess(for bundleID: String) {
        defaults.removeObject(forKey: Self.bookmarkPrefix + bundleID)
        settings.profilesEnabled.remove(bundleID)
        profiles[bundleID] = nil
    }

    func revokeAll() {
        for id in settings.profilesEnabled { revokeAccess(for: id) }
    }

    private func resolveBookmark(_ bundleID: String) -> URL? {
        guard let data = defaults.data(forKey: Self.bookmarkPrefix + bundleID) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale) else {
            return nil
        }
        if stale, let refreshed = try? url.bookmarkData(options: Self.bookmarkOptions, includingResourceValuesForKeys: nil, relativeTo: nil) {
            defaults.set(refreshed, forKey: Self.bookmarkPrefix + bundleID)
        }
        return url
    }
}
