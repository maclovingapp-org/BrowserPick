import Foundation

/// XPC interface of BrowserPickLauncher.xpc — the one unsandboxed piece of BrowserPick.
/// App Sandbox strips command-line arguments from launches it requests, so private-window and
/// profile launches (`--incognito`, `--profile-directory=…`, `--private-window`) go through this
/// helper. It accepts only a known browser plus that browser's own flags and http(s) URLs.
@objc(BPLauncherProtocol)
public protocol LauncherProtocol {
    func launchBrowser(atPath path: String, arguments: [String], withReply reply: @escaping @Sendable (Bool, String?) -> Void)
}

public enum LauncherService {
    public static let name = "com.macloving.browserpick.launcher"
}
