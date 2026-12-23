import Foundation

/// Finds rules that can never match because an earlier enabled rule matches every link they would.
///
/// The check is conservative: it only reports shadowing it can prove (each condition of the earlier
/// rule is implied by some condition of the later rule). False negatives are possible; false positives are not.
public enum ShadowDetector {
    public struct Conflict: Hashable, Sendable {
        /// The rule that can never match.
        public let shadowed: UUID
        /// The earlier rule that always wins.
        public let by: UUID
        public let byName: String
    }

    public static func conflicts(in rules: [Rule]) -> [Conflict] {
        var result: [Conflict] = []
        for (laterIndex, later) in rules.enumerated() where later.isEnabled {
            for earlier in rules[..<laterIndex] where earlier.isEnabled && isTerminal(earlier) {
                if covers(earlier, later) {
                    result.append(Conflict(shadowed: later.id, by: earlier.id, byName: earlier.name))
                    break
                }
            }
        }
        return result
    }

    /// Rewrites continue evaluation and incomplete rules are skipped, so neither can shadow.
    static func isTerminal(_ rule: Rule) -> Bool {
        rule.action.kind != .rewrite && !rule.action.needsBrowser
            && rule.conditions.allSatisfy { PatternCompiler.validate($0) == nil }
    }

    /// True when every link matched by `later` is also matched by `earlier`.
    static func covers(_ earlier: Rule, _ later: Rule) -> Bool {
        earlier.conditions.allSatisfy { condition in
            later.conditions.contains { implies($0, condition) }
        }
    }

    /// True when a link satisfying `narrow` necessarily satisfies `broad`.
    static func implies(_ narrow: RuleCondition, _ broad: RuleCondition) -> Bool {
        switch (narrow.kind, broad.kind) {
        case (.domain, .domain):
            guard let n = HostNormalizer.DomainPattern(narrow.value, includeRoot: narrow.includeRoot ?? true),
                  let b = HostNormalizer.DomainPattern(broad.value, includeRoot: broad.includeRoot ?? true) else { return false }
            return b.covers(n)
        case (.sourceApp, .sourceApp):
            return narrow.value.caseInsensitiveCompare(broad.value) == .orderedSame
        case (.scheme, .scheme), (.port, .port):
            return narrow.value.lowercased() == broad.value.lowercased()
        case (.pathPrefix, .pathPrefix):
            return normalizedPrefix(narrow.value).hasPrefix(normalizedPrefix(broad.value))
        case (.queryContains, .queryContains):
            return narrow.value.lowercased().contains(broad.value.lowercased())
        case (.urlGlob, .urlGlob), (.urlRegex, .urlRegex):
            return narrow.value == broad.value
        case (.urlGlob, .domain):
            // `https://github.com/x/*` implies domain github.com when the glob's host is literal.
            guard let host = literalGlobHost(narrow.value),
                  let b = HostNormalizer.DomainPattern(broad.value, includeRoot: broad.includeRoot ?? true) else { return false }
            return b.matches(normalizedHost: HostNormalizer.normalize(host))
        case (.timeWindow, .timeWindow):
            guard let n = narrow.timeWindow, let b = broad.timeWindow else { return false }
            return n == b
        default:
            return false
        }
    }

    static func normalizedPrefix(_ value: String) -> String {
        value.hasPrefix("/") ? value : "/" + value
    }

    static func literalGlobHost(_ glob: String) -> String? {
        guard let range = glob.range(of: "://") else { return nil }
        let rest = glob[range.upperBound...]
        let host = rest.prefix { $0 != "/" && $0 != "?" && $0 != "#" }
        guard !host.isEmpty, !host.contains("*"), !host.contains("?"), !host.contains(":") else { return nil }
        return String(host)
    }
}
