import AppKit
import BrowserPickCore
import Observation

/// An installed browser as shown in the chooser.
struct Browser: Identifiable, Hashable {
    let id: String
    let appName: String
    var displayName: String
    let appURL: URL
    /// Rendered once at 64 pt @2x and cached.
    let icon: NSImage
    /// 16 pt version for menus, pickers and lists.
    let smallIcon: NSImage
    let known: KnownBrowser?
    var isHidden: Bool

    var bundleID: String { id }
    var supportsPrivate: Bool { known?.supportsPrivateWindows ?? false }
    var privateLabel: String { known?.privateLabel ?? String(localized: "Private") }
    var supportsProfiles: Bool { known?.supportsProfiles ?? false }

    static func == (lhs: Browser, rhs: Browser) -> Bool {
        lhs.id == rhs.id && lhs.displayName == rhs.displayName && lhs.isHidden == rhs.isHidden && lhs.appURL == rhs.appURL
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// Finds browsers through LaunchServices, keeps them ordered per the user's preferences,
/// and refreshes on app activation, app launch/termination and changes to the Applications folders.
/// No polling: every refresh is event-driven.
@Observable
final class BrowserDiscovery {
    private(set) var all: [Browser] = []
    private(set) var installedIDs: Set<String> = []

    var visible: [Browser] { all.filter { !$0.isHidden } }

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let selfBundleID = Bundle.main.bundleIdentifier ?? ""
    @ObservationIgnored private var iconCache: [URL: NSImage] = [:]
    @ObservationIgnored private var watchers: [any DispatchSourceFileSystemObject] = []
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var refreshScheduled = false

    static let probeURL = URL(string: "https://example.com")!

    init(settings: AppSettings) {
        self.settings = settings
    }

    func browser(withID id: String) -> Browser? {
        all.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }
    }

    func name(for bundleID: String) -> String {
        if let browser = browser(withID: bundleID) { return browser.displayName }
        return BrowserCatalog.lookup(bundleID)?.name ?? bundleID
    }

    // MARK: - Refresh

    func refresh() {
        let signpost = Log.signposter.beginInterval("Browser discovery")
        defer { Log.signposter.endInterval("Browser discovery", signpost) }

        var found: [String: URL] = [:]
        var names: [String: String] = [:]
        for appURL in NSWorkspace.shared.urlsForApplications(toOpen: Self.probeURL) {
            guard let bundle = Bundle(url: appURL), let id = bundle.bundleIdentifier, isEligible(id, appURL) else { continue }
            if let existing = found[id], Self.preference(existing) <= Self.preference(appURL) { continue }
            found[id] = appURL
            names[id] = Self.appName(bundle, appURL)
        }
        // Augment with curated browsers LaunchServices didn't list (e.g. freshly copied).
        for known in BrowserCatalog.known where found[known.bundleID] == nil {
            if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: known.bundleID), isEligible(known.bundleID, appURL) {
                found[known.bundleID] = appURL
                names[known.bundleID] = Bundle(url: appURL).map { Self.appName($0, appURL) } ?? known.name
            }
        }

        // New browsers join the end of the user's order.
        var order = settings.browserOrder
        let newIDs = found.keys.filter { !order.contains($0) }.sorted {
            let lhs = BrowserCatalog.defaultRank(of: $0), rhs = BrowserCatalog.defaultRank(of: $1)
            return lhs != rhs ? lhs < rhs : (names[$0] ?? $0) < (names[$1] ?? $1)
        }
        if !newIDs.isEmpty {
            order += newIDs
            settings.browserOrder = order
        }

        let browsers = order.compactMap { id -> Browser? in
            guard let appURL = found[id] else { return nil }
            let appName = names[id] ?? id
            return Browser(
                id: id,
                appName: appName,
                displayName: settings.customLabels[id].flatMap { $0.isEmpty ? nil : $0 } ?? appName,
                appURL: appURL,
                icon: icon(for: appURL),
                smallIcon: smallIcon(for: appURL),
                known: BrowserCatalog.lookup(id),
                isHidden: settings.hiddenBrowsers.contains(id)
            )
        }
        if browsers != all { all = browsers }
        let ids = Set(browsers.map(\.id))
        if ids != installedIDs { installedIDs = ids }
        Log.browsers.info("Discovered \(browsers.count) browsers")
    }

    /// Re-applies labels/visibility/order from settings without touching LaunchServices.
    func applySettings() {
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        all = settings.browserOrder.compactMap { id in
            guard var browser = byID[id] else { return nil }
            browser.displayName = settings.customLabels[id].flatMap { $0.isEmpty ? nil : $0 } ?? browser.appName
            browser.isHidden = settings.hiddenBrowsers.contains(id)
            return browser
        }
    }

    func move(from source: IndexSet, to destination: Int) {
        var ids = all.map(\.id)
        ids.move(fromOffsets: source, toOffset: destination)
        let rest = settings.browserOrder.filter { !ids.contains($0) }
        settings.browserOrder = ids + rest
        applySettings()
    }

    func setHidden(_ id: String, _ hidden: Bool) {
        if hidden { settings.hiddenBrowsers.insert(id) } else { settings.hiddenBrowsers.remove(id) }
        applySettings()
    }

    func setLabel(_ id: String, _ label: String) {
        let trimmed = label.trimmingCharacters(in: .whitespaces)
        settings.customLabels[id] = trimmed.isEmpty ? nil : trimmed
        applySettings()
    }

    private func isEligible(_ bundleID: String, _ appURL: URL) -> Bool {
        if bundleID.caseInsensitiveCompare(selfBundleID) == .orderedSame { return false }
        // Chrome/Edge/Brave web-app shims register as http handlers but are not browsers.
        if bundleID.contains(".app.") { return false }
        if appURL.path.contains("/Chrome Apps.localized/") || appURL.path.contains("/Edge Apps.localized/") { return false }
        // Never list anything inside our own bundle, or in the Trash.
        if appURL.path.hasPrefix(Bundle.main.bundlePath) || appURL.path.contains("/.Trash/") { return false }
        return true
    }

    /// Lower is better: prefer /Applications over other copies (e.g. DerivedData, mounted DMGs).
    private static func preference(_ url: URL) -> Int {
        let path = url.path
        if path.hasPrefix("/Applications/") { return 0 }
        if path.hasPrefix("/System/") { return 1 }
        if path.contains("/Applications/") { return 2 }
        if path.hasPrefix("/Volumes/") { return 4 }
        return 3
    }

    private static func appName(_ bundle: Bundle, _ url: URL) -> String {
        (bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String)
            ?? (bundle.infoDictionary?["CFBundleDisplayName"] as? String)
            ?? (bundle.infoDictionary?["CFBundleName"] as? String)
            ?? url.deletingPathExtension().lastPathComponent
    }

    @ObservationIgnored private var smallIconCache: [URL: NSImage] = [:]

    private func smallIcon(for appURL: URL) -> NSImage {
        if let cached = smallIconCache[appURL] { return cached }
        let image = Self.rasterize(NSWorkspace.shared.icon(forFile: appURL.path), points: 16)
        smallIconCache[appURL] = image
        return image
    }

    private func icon(for appURL: URL) -> NSImage {
        if let cached = iconCache[appURL] { return cached }
        let image = Self.rasterize(NSWorkspace.shared.icon(forFile: appURL.path), points: 64)
        iconCache[appURL] = image
        return image
    }

    /// Draws the icon once into a 128×128 px bitmap (64 pt @2x) so SwiftUI never re-rasterises it.
    static func rasterize(_ source: NSImage, points: CGFloat) -> NSImage {
        let pixels = Int(points * 2)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return source }
        rep.size = NSSize(width: points, height: points)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        source.draw(in: NSRect(x: 0, y: 0, width: points, height: points))
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: NSSize(width: points, height: points))
        image.addRepresentation(rep)
        return image
    }

    // MARK: - Watching

    func startWatching() {
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { self?.appLaunchedOrQuit(id) }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { self?.appLaunchedOrQuit(id) }
        })
        for folder in Self.applicationFolders {
            watch(folder)
        }
    }

    static var applicationFolders: [URL] {
        var folders = [URL(filePath: "/Applications", directoryHint: .isDirectory)]
        if let home = RealHome.url {
            folders.append(home.appending(path: "Applications", directoryHint: .isDirectory))
        }
        return folders
    }

    private func appLaunchedOrQuit(_ bundleID: String?) {
        guard let bundleID else { return }
        // Only a browser we don't know about (or one of ours changing) can affect the list.
        if installedIDs.contains(bundleID) || BrowserCatalog.lookup(bundleID) != nil {
            scheduleRefresh()
        } else if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
                  NSWorkspace.shared.urlsForApplications(toOpen: Self.probeURL).contains(appURL) {
            scheduleRefresh()
        }
    }

    private func watch(_ folder: URL) {
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else {
            Log.browsers.info("Not watching \(folder.lastPathComponent, privacy: .public) (unavailable in sandbox)")
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .rename, .delete], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.scheduleRefresh() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        watchers.append(source)
    }

    /// Coalesces bursts of events (an app copy produces many) into a single refresh.
    func scheduleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            MainActor.assumeIsolated {
                self?.refreshScheduled = false
                self?.refresh()
            }
        }
    }
}

/// The user's real home folder (FileManager returns the sandbox container inside the sandbox).
enum RealHome {
    static var url: URL? {
        guard let entry = getpwuid(getuid()), let dir = entry.pointee.pw_dir else { return nil }
        return URL(filePath: String(cString: dir), directoryHint: .isDirectory)
    }
}
