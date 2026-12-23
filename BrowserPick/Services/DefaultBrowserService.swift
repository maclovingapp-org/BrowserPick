import AppKit
import Observation
import UniformTypeIdentifiers

/// Reads and changes the system default web browser. The change itself is confirmed by macOS
/// in its own alert ("Use BrowserPick"), so no permission is involved.
@Observable
final class DefaultBrowserService {
    private(set) var isDefault = false
    private(set) var currentDefaultID: String?
    private(set) var isChanging = false

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let selfID = Bundle.main.bundleIdentifier ?? ""

    init(settings: AppSettings) {
        self.settings = settings
        refresh()
    }

    func refresh() {
        let appURL = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
        let id = appURL.flatMap { Bundle(url: $0)?.bundleIdentifier }
        currentDefaultID = id
        let nowDefault = id?.caseInsensitiveCompare(selfID) == .orderedSame
        if nowDefault != isDefault { isDefault = nowDefault }
        // Remember the browser that was default before BrowserPick took over.
        if !nowDefault, let id {
            if settings.previousDefaultBrowserID != id { settings.previousDefaultBrowserID = id }
            if settings.fallbackBrowserID == nil { settings.fallbackBrowserID = id }
        }
    }

    /// Asks macOS to make BrowserPick the default for http and https. macOS shows a confirmation alert.
    func makeDefault() async {
        refresh()
        guard !isDefault else { return }
        isChanging = true
        defer {
            isChanging = false
            refresh()
        }
        let bundleURL = Bundle.main.bundleURL
        for scheme in ["http", "https"] {
            do {
                try await NSWorkspace.shared.setDefaultApplication(at: bundleURL, toOpenURLsWithScheme: scheme)
            } catch {
                Log.app.error("Setting default for \(scheme, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                return
            }
        }
    }

    /// Hands http/https back to the browser that was default before BrowserPick.
    func restorePreviousDefault() async -> Bool {
        guard let id = settings.previousDefaultBrowserID ?? settings.fallbackBrowserID,
              let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return false }
        isChanging = true
        defer {
            isChanging = false
            refresh()
        }
        for scheme in ["http", "https"] {
            do {
                try await NSWorkspace.shared.setDefaultApplication(at: appURL, toOpenURLsWithScheme: scheme)
            } catch {
                Log.app.error("Restoring default failed: \(error.localizedDescription, privacy: .public)")
                return false
            }
        }
        return true
    }

    /// Optional: make BrowserPick handle local .html files too (§6.9). Off by default.
    func setHandlesHTMLFiles(_ enabled: Bool) async {
        let types = [UTType.html, UTType(importedAs: "public.xhtml")]
        if enabled {
            if let current = NSWorkspace.shared.urlForApplication(toOpen: .html).flatMap({ Bundle(url: $0)?.bundleIdentifier }),
               current != selfID {
                settings.previousHTMLHandlerID = current
            }
            for type in types {
                try? await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: type)
            }
        } else {
            let fallback = settings.previousHTMLHandlerID ?? settings.previousDefaultBrowserID ?? "com.apple.Safari"
            if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: fallback) {
                for type in types {
                    try? await NSWorkspace.shared.setDefaultApplication(at: appURL, toOpen: type)
                }
            }
        }
    }

    /// Registers the bundle with LaunchServices so it appears in the Default web browser list immediately.
    static func registerWithLaunchServices() {
        let status = LSRegisterURL(Bundle.main.bundleURL as CFURL, true)
        if status != noErr {
            Log.app.info("LSRegisterURL returned \(status)")
        }
    }
}
