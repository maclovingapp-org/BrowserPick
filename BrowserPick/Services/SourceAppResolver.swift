import AppKit

/// The app a link came from, when macOS tells us.
struct SourceApp: Hashable {
    let bundleID: String
    let name: String
    let icon: NSImage?

    static func == (lhs: SourceApp, rhs: SourceApp) -> Bool { lhs.bundleID == rhs.bundleID }
    func hash(into hasher: inout Hasher) { hasher.combine(bundleID) }
}

/// Best-effort source-app detection from the Apple Event that delivered the URL.
/// Reads the sender PID attribute — no permission is involved.
enum SourceAppResolver {
    private static var iconCache: [String: NSImage] = [:]

    static func currentEventSource() -> SourceApp? {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return nil }
        return source(of: event)
    }

    static func source(of event: NSAppleEventDescriptor) -> SourceApp? {
        var pid: pid_t?
        if let descriptor = event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr)) {
            pid = descriptor.int32Value
        }
        if pid == nil || pid == 0, let address = event.attributeDescriptor(forKeyword: AEKeyword(keyAddressAttr)),
           address.descriptorType == DescType(typeKernelProcessID) {
            pid = address.int32Value
        }
        guard let pid, pid > 0, pid != ProcessInfo.processInfo.processIdentifier,
              let app = NSRunningApplication(processIdentifier: pid) else { return nil }
        return make(from: app)
    }

    static func make(from app: NSRunningApplication) -> SourceApp? {
        guard let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return nil }
        return SourceApp(bundleID: id, name: app.localizedName ?? id, icon: icon(for: id, app.icon))
    }

    /// Builds a SourceApp for an installed app (used when editing source rules).
    static func installed(bundleID: String) -> SourceApp? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let bundle = Bundle(url: url)
        let name = (bundle?.infoDictionary?["CFBundleDisplayName"] as? String)
            ?? (bundle?.infoDictionary?["CFBundleName"] as? String)
            ?? url.deletingPathExtension().lastPathComponent
        return SourceApp(bundleID: bundleID, name: name, icon: icon(for: bundleID, NSWorkspace.shared.icon(forFile: url.path)))
    }

    private static func icon(for id: String, _ source: NSImage?) -> NSImage? {
        if let cached = iconCache[id] { return cached }
        guard let source else { return nil }
        let image = BrowserDiscovery.rasterize(source, points: 32)
        iconCache[id] = image
        return image
    }
}
