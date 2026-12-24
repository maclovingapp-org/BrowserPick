import AppKit
import BrowserPickCore

/// Hands URLs to a browser. The common path is a single `NSWorkspace.open` call — no permissions.
enum BrowserLauncher {
    struct Outcome {
        let opened: Bool
        /// A private window was requested but could not be honoured; the link opened normally.
        let privateDegraded: Bool
        /// The links opened in a private window.
        var isPrivate = false
    }

    @discardableResult
    static func open(_ urls: [URL], in browser: Browser, target: BrowserTarget, willHandOff: () -> Void = {}) async -> Outcome {
        let signpost = Log.signposter.beginInterval("Open in browser")
        defer { Log.signposter.endInterval("Open in browser", signpost) }

        let plan = LaunchPlanner.plan(urls: urls, target: target)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.promptsUserIfNeeded = false
        configuration.addsToRecentItems = false

        willHandOff()
        do {
            switch plan.mode {
            case .openURLs:
                _ = try await NSWorkspace.shared.open(plan.urls, withApplicationAt: browser.appURL, configuration: configuration)
            case .launchWithArguments:
                // App Sandbox strips launch arguments, so flags go through the embedded helper
                // (BrowserPickLauncher.xpc). Chromium and Gecko browsers forward a new instance's
                // command line to the running instance, so this works whether or not it's open.
                try await LauncherClient.shared.launch(appURL: browser.appURL, arguments: plan.arguments)
            }
            return Outcome(opened: true, privateDegraded: plan.privateUnsupported, isPrivate: plan.isPrivate)
        } catch {
            Log.routing.error("Open failed: \(error.localizedDescription, privacy: .public)")
            // Last resort: a plain open without arguments so the link is never lost.
            if plan.mode == .launchWithArguments {
                let plain = NSWorkspace.OpenConfiguration()
                plain.activates = true
                if (try? await NSWorkspace.shared.open(urls, withApplicationAt: browser.appURL, configuration: plain)) != nil {
                    return Outcome(opened: true, privateDegraded: target.privateWindow)
                }
            }
            return Outcome(opened: false, privateDegraded: false)
        }
    }
}

/// Talks to BrowserPickLauncher.xpc. The connection is created lazily and reused.
final class LauncherClient {
    static let shared = LauncherClient()
    private var connection: NSXPCConnection?

    enum Failure: LocalizedError {
        case rejected(String)
        var errorDescription: String? {
            switch self {
            case .rejected(let message): message
            }
        }
    }

    private func proxyConnection() -> NSXPCConnection {
        if let connection { return connection }
        let connection = NSXPCConnection(serviceName: LauncherService.name)
        connection.remoteObjectInterface = NSXPCInterface(with: (any LauncherProtocol).self)
        connection.invalidationHandler = { [weak self] in
            Task { @MainActor in self?.connection = nil }
        }
        connection.resume()
        self.connection = connection
        return connection
    }

    func launch(appURL: URL, arguments: [String]) async throws {
        let connection = proxyConnection()
        let once = ResumeOnce()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            let proxy = connection.remoteObjectProxyWithErrorHandler { error in
                if once.claim() { continuation.resume(throwing: error) }
            } as? any LauncherProtocol
            guard let proxy else {
                if once.claim() { continuation.resume(throwing: Failure.rejected("Launcher unavailable")) }
                return
            }
            proxy.launchBrowser(atPath: appURL.path, arguments: arguments) { success, message in
                guard once.claim() else { return }
                if success { continuation.resume() } else { continuation.resume(throwing: Failure.rejected(message ?? "Launch failed")) }
            }
        }
    }
}

/// Guards a continuation against double resumption (reply vs. connection error).
nonisolated final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.withLock {
            defer { claimed = true }
            return !claimed
        }
    }
}
