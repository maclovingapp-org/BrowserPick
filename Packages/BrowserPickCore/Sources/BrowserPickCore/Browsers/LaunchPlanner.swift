import Foundation

/// How to hand a set of URLs to a browser.
public struct LaunchPlan: Hashable, Sendable {
    public enum Mode: Hashable, Sendable {
        /// `NSWorkspace.open(_:withApplicationAt:configuration:)` with the URLs — the default, fastest path.
        case openURLs
        /// Launch a new instance with command-line arguments (URLs are part of `arguments`).
        /// Chromium and Gecko browsers forward the arguments to an already-running instance.
        case launchWithArguments
    }

    public let mode: Mode
    public let urls: [URL]
    public let arguments: [String]
    /// A private window was requested and the plan honours it.
    public let isPrivate: Bool
    /// A private window was requested but this browser has no known way to open one.
    public let privateUnsupported: Bool
}

public enum LaunchPlanner {
    public static func plan(urls: [URL], target: BrowserTarget) -> LaunchPlan {
        let known = BrowserCatalog.lookup(target.bundleID)
        let wantsPrivate = target.privateWindow && !(known?.alwaysPrivate ?? false)
        let profile = target.profile.flatMap { $0.isEmpty ? nil : $0 }

        guard let known, wantsPrivate || profile != nil else {
            return LaunchPlan(mode: .openURLs, urls: urls, arguments: [], isPrivate: known?.alwaysPrivate ?? false,
                              privateUnsupported: wantsPrivate)
        }

        let privateFlag = wantsPrivate ? known.privateFlag : nil
        let usableProfile = known.supportsProfiles ? profile : nil
        guard privateFlag != nil || usableProfile != nil else {
            return LaunchPlan(mode: .openURLs, urls: urls, arguments: [], isPrivate: false, privateUnsupported: wantsPrivate)
        }

        let strings = urls.map(\.absoluteString)
        var arguments: [String] = []
        switch known.engine {
        case .gecko:
            if let usableProfile { arguments += ["-P", usableProfile] }
            if let privateFlag {
                for url in strings { arguments += [privateFlag, url] }
            } else {
                arguments += strings
            }
        case .chromium, .webkit, .other:
            if let usableProfile { arguments.append("--profile-directory=\(usableProfile)") }
            if let privateFlag { arguments.append(privateFlag) }
            arguments += strings
        }
        return LaunchPlan(
            mode: .launchWithArguments,
            urls: urls,
            arguments: arguments,
            isPrivate: privateFlag != nil,
            privateUnsupported: wantsPrivate && privateFlag == nil
        )
    }
}

/// Validation used by the unsandboxed launcher helper: it only ever launches a known browser
/// with that browser's own private/profile flags and web URLs — nothing else.
public enum LaunchValidator {
    public static func isAllowed(arguments: [String], bundleID: String) -> Bool {
        guard let known = BrowserCatalog.lookup(bundleID), !arguments.isEmpty else { return false }
        var index = 0
        var sawURL = false
        while index < arguments.count {
            let argument = arguments[index]
            if let flag = known.privateFlag, argument == flag {
                index += 1
                continue
            }
            if known.engine == .chromium, known.supportsProfiles, argument.hasPrefix("--profile-directory=") {
                let name = String(argument.dropFirst("--profile-directory=".count))
                guard isSafeProfileName(name) else { return false }
                index += 1
                continue
            }
            if known.engine == .gecko, known.supportsProfiles, argument == "-P" {
                guard index + 1 < arguments.count, isSafeProfileName(arguments[index + 1]) else { return false }
                index += 2
                continue
            }
            guard isWebURL(argument) else { return false }
            sawURL = true
            index += 1
        }
        return sawURL
    }

    /// Arguments go straight to the browser, never through a shell, so a name like "Sam's work & play" is
    /// fine. It can't be a flag, a path or contain control characters.
    static func isSafeProfileName(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 128 && !name.hasPrefix("-") && name != "." && name != ".."
            && !name.unicodeScalars.contains { $0 == "/" || $0 == "\\" || $0.properties.generalCategory == .control }
    }

    static func isWebURL(_ string: String) -> Bool {
        guard !string.hasPrefix("-"), let url = URL(string: string),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.host(percentEncoded: false)?.isEmpty == false else { return false }
        return true
    }
}
