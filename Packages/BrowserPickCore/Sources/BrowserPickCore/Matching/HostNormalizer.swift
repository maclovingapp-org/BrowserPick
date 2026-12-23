import Foundation

/// Canonicalises host names so that rules compare like with like:
/// lowercase, no trailing dot, no leading `www.`, and IDN labels in punycode (ASCII) form.
public enum HostNormalizer {
    /// Normalises the host of a URL. Returns nil for URLs without a host.
    public static func host(of url: URL) -> String? {
        guard let host = url.host(percentEncoded: false), !host.isEmpty else { return nil }
        return normalize(host)
    }

    /// Normalises a bare host string (which may contain Unicode).
    public static func normalize(_ raw: String) -> String {
        var host = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        if host.unicodeScalars.contains(where: { !$0.isASCII }) {
            // Foundation applies IDNA (UTS #46) when parsing a URL, yielding punycode.
            var components = URLComponents()
            components.scheme = "https"
            components.host = host
            if let encoded = components.url?.host(percentEncoded: true), !encoded.contains("%") {
                host = encoded.lowercased()
            }
        }
        if host.hasPrefix("www.") && host.count > 4 {
            host.removeFirst(4)
        }
        return host
    }

    /// Parsed form of a domain rule pattern such as `example.com` or `*.example.com`.
    public struct DomainPattern: Hashable, Sendable {
        /// Normalised base host, without the wildcard.
        public let base: String
        public let isWildcard: Bool
        public let includeRoot: Bool

        public init?(_ pattern: String, includeRoot: Bool = true) {
            var text = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
            // Be forgiving: accept pasted URLs ("https://example.com/path").
            if text.contains("://"), let url = URL(string: text), let host = url.host(percentEncoded: false) {
                text = host
            } else if let slash = text.firstIndex(of: "/") {
                text = String(text[..<slash])
            }
            var wildcard = false
            if text.hasPrefix("*.") {
                wildcard = true
                text.removeFirst(2)
            } else if text.hasPrefix(".") {
                wildcard = true
                text.removeFirst()
            }
            let normalized = HostNormalizer.normalize(text)
            guard !normalized.isEmpty, !normalized.contains("*"), !normalized.contains(" ") else { return nil }
            self.base = normalized
            self.isWildcard = wildcard
            self.includeRoot = includeRoot
        }

        public func matches(normalizedHost host: String) -> Bool {
            if isWildcard {
                if host.hasSuffix("." + base) { return true }
                return includeRoot && host == base
            }
            return host == base
        }

        /// True when every host matched by `other` is also matched by `self`.
        public func covers(_ other: DomainPattern) -> Bool {
            if !isWildcard {
                return !other.isWildcard && other.base == base
            }
            let baseCovered = other.base == base || other.base.hasSuffix("." + base)
            guard baseCovered else { return false }
            if other.base == base {
                // *.a.com covers a.com only if root is included; and covers *.a.com's root only if it too includes root.
                if other.isWildcard { return includeRoot || !other.includeRoot }
                return includeRoot
            }
            return true
        }
    }
}
