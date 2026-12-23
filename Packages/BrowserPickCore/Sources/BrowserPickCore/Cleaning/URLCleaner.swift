import Foundation

/// User-configurable link cleaning. Everything here is pure URL parsing — no network access.
public struct CleaningOptions: Codable, Hashable, Sendable {
    public var stripTracking: Bool
    /// Parameter names to remove. A trailing `*` makes an entry a prefix match (`utm_*`).
    public var parameters: [String]
    public var unwrapGoogle: Bool
    public var unwrapSlack: Bool
    public var unwrapOutlook: Bool
    public var unwrapHubSpot: Bool
    public var unwrapFacebook: Bool

    public init(
        stripTracking: Bool = true,
        parameters: [String] = CleaningOptions.defaultParameters,
        unwrapGoogle: Bool = true,
        unwrapSlack: Bool = true,
        unwrapOutlook: Bool = true,
        unwrapHubSpot: Bool = true,
        unwrapFacebook: Bool = true
    ) {
        self.stripTracking = stripTracking
        self.parameters = parameters
        self.unwrapGoogle = unwrapGoogle
        self.unwrapSlack = unwrapSlack
        self.unwrapOutlook = unwrapOutlook
        self.unwrapHubSpot = unwrapHubSpot
        self.unwrapFacebook = unwrapFacebook
    }

    public static let defaultParameters: [String] = [
        "utm_*", "fbclid", "gclid", "gclsrc", "dclid", "gbraid", "wbraid", "msclkid",
        "mc_cid", "mc_eid", "igshid", "igsh", "ref_src", "ref_url",
        "_hsenc", "_hsmi", "__hssc", "__hstc", "__hsfp", "hsCtaTracking",
        "mkt_tok", "yclid", "twclid", "ttclid", "li_fat_id", "_gl",
        "oly_anon_id", "oly_enc_id", "vero_id", "wickedid", "s_cid"
    ]

    /// Everything enabled — used by `⌘⇧C` in the chooser and by rewrite actions.
    public static let all = CleaningOptions()

    public var anyUnwrapping: Bool {
        unwrapGoogle || unwrapSlack || unwrapOutlook || unwrapHubSpot || unwrapFacebook
    }
}

public struct CleaningResult: Hashable, Sendable {
    public let original: URL
    public let cleaned: URL
    /// Names of parameters that were removed, in the order they appeared.
    public let removedParameters: [String]
    /// Hosts of redirector links that were unwrapped, outermost first.
    public let unwrappedHosts: [String]

    public var changed: Bool { original != cleaned }
}

public enum URLCleaner {
    /// Maximum nested redirectors unwrapped (e.g. Outlook SafeLink wrapping a Google redirect).
    static let maxUnwrapDepth = 5

    public static func clean(_ url: URL, options: CleaningOptions) -> CleaningResult {
        var current = url
        var unwrapped: [String] = []
        if options.anyUnwrapping {
            for _ in 0..<maxUnwrapDepth {
                guard let inner = unwrap(current, options: options) else { break }
                unwrapped.append(current.host(percentEncoded: false) ?? "")
                current = inner
            }
        }
        var removed: [String] = []
        if options.stripTracking {
            let result = stripTracking(current, parameters: options.parameters)
            current = result.url
            removed = result.removed
        }
        return CleaningResult(original: url, cleaned: current, removedParameters: removed, unwrappedHosts: unwrapped)
    }

    // MARK: - Tracking parameters

    public static func stripTracking(_ url: URL, parameters: [String]) -> (url: URL, removed: [String]) {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.percentEncodedQueryItems, !items.isEmpty else {
            return (url, [])
        }
        let matcher = ParameterMatcher(parameters)
        var removed: [String] = []
        let kept = items.filter { item in
            let name = item.name.removingPercentEncoding ?? item.name
            if matcher.matches(name) {
                removed.append(name)
                return false
            }
            return true
        }
        guard !removed.isEmpty else { return (url, []) }
        components.percentEncodedQueryItems = kept.isEmpty ? nil : kept
        return (components.url ?? url, removed)
    }

    struct ParameterMatcher {
        let exact: Set<String>
        let prefixes: [String]

        init(_ parameters: [String]) {
            var exact = Set<String>()
            var prefixes: [String] = []
            for raw in parameters {
                let entry = raw.trimmingCharacters(in: .whitespaces).lowercased()
                guard !entry.isEmpty else { continue }
                if entry.hasSuffix("*") {
                    prefixes.append(String(entry.dropLast()))
                } else {
                    exact.insert(entry)
                }
            }
            self.exact = exact
            self.prefixes = prefixes
        }

        func matches(_ name: String) -> Bool {
            let lower = name.lowercased()
            return exact.contains(lower) || prefixes.contains { !$0.isEmpty && lower.hasPrefix($0) }
        }
    }

    // MARK: - Redirectors

    /// Returns the wrapped destination if `url` is a known redirector link.
    public static func unwrap(_ url: URL, options: CleaningOptions = .all) -> URL? {
        guard let host = url.host(percentEncoded: false)?.lowercased() else { return nil }
        let path = url.path(percentEncoded: false)

        if options.unwrapGoogle, isGoogleHost(host), path == "/url" {
            return queryURL(url, names: ["q", "url"])
        }
        if options.unwrapSlack, host == "slack-redir.net", path == "/link" {
            return queryURL(url, names: ["url"])
        }
        if options.unwrapOutlook, host.hasSuffix("safelinks.protection.outlook.com") {
            return queryURL(url, names: ["url"])
        }
        if options.unwrapHubSpot, isHubSpotTrackingHost(host), path.contains("/e3t/") || path.hasPrefix("/e2t/") {
            return firstQueryURL(url)
        }
        if options.unwrapFacebook, host == "l.facebook.com" || host == "lm.facebook.com" || host == "l.messenger.com", path == "/l.php" {
            return queryURL(url, names: ["u"])
        }
        return nil
    }

    static func isGoogleHost(_ host: String) -> Bool {
        let bare = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        // google.com, google.co.uk, google.de …
        let labels = bare.split(separator: ".")
        guard labels.count >= 2, labels[0] == "google" else { return false }
        return labels.count <= 3
    }

    static func isHubSpotTrackingHost(_ host: String) -> Bool {
        ["hs-sites.com", "hubspotlinks.com", "hubspotemail.net", "hs-sales-engage.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }

    static func queryURL(_ url: URL, names: [String]) -> URL? {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        for name in names {
            if let value = items.first(where: { $0.name == name })?.value, let target = webURL(value) {
                return target
            }
        }
        return nil
    }

    static func firstQueryURL(_ url: URL) -> URL? {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        return items.lazy.compactMap { $0.value }.compactMap(webURL).first
    }

    static func webURL(_ string: String) -> URL? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              url.host(percentEncoded: false)?.isEmpty == false else { return nil }
        return url
    }
}
