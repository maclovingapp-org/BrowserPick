import AppKit
import BrowserPickCore

/// Validates and performs one browser launch per request. Stateless; exits when idle (launchd-managed).
final class Launcher: NSObject, LauncherProtocol {
    func launchBrowser(atPath path: String, arguments: [String], withReply reply: @escaping @Sendable (Bool, String?) -> Void) {
        let appURL = URL(filePath: path, directoryHint: .isDirectory)
        guard appURL.pathExtension == "app",
              let bundleID = Bundle(url: appURL)?.bundleIdentifier,
              LaunchValidator.isAllowed(arguments: arguments, bundleID: bundleID) else {
            reply(false, "Rejected: not a known browser launch.")
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = true
        configuration.arguments = arguments
        configuration.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration) { _, error in
            reply(error == nil, error?.localizedDescription)
        }
    }
}

final class ListenerDelegate: NSObject, NSXPCListenerDelegate {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: (any LauncherProtocol).self)
        connection.exportedObject = Launcher()
        connection.resume()
        return true
    }
}

let delegate = ListenerDelegate()
let listener = NSXPCListener.service()
listener.delegate = delegate
listener.resume()
