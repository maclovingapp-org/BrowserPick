import Foundation

/// A routing rule: every condition must match (logical AND), then the action runs.
/// An empty condition list matches every link.
public struct Rule: Codable, Hashable, Identifiable, Sendable {
    public enum Origin: String, Codable, Sendable {
        /// Created in Settings → Rules.
        case user
        /// Created from the chooser's "Remember this choice" section or the menu bar.
        case chooser
        /// Added from a suggested template.
        case template
        /// A per-app default (Settings → Rules → From apps). Stored as a source-app rule.
        case appDefault
    }

    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var conditions: [RuleCondition]
    public var action: RuleAction
    public var origin: Origin

    public init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = true,
        conditions: [RuleCondition],
        action: RuleAction,
        origin: Origin = .user
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.conditions = conditions
        self.action = action
        self.origin = origin
    }

    /// A human summary such as "*.example.com · from Slack".
    public var conditionSummary: String {
        if conditions.isEmpty { return "Every link" }
        return conditions.map(\.summary).joined(separator: " · ")
    }

    /// Returns a copy with a fresh identifier, used by "Duplicate".
    public func duplicated() -> Rule {
        var copy = self
        copy.id = UUID()
        copy.name = name + " copy"
        return copy
    }

    /// Convenience for the most common rule shape.
    public static func domain(
        _ pattern: String,
        opensIn target: BrowserTarget,
        origin: Origin = .user
    ) -> Rule {
        Rule(
            name: pattern,
            conditions: [.domain(pattern)],
            action: .open(target),
            origin: origin
        )
    }

    public static func sourceApp(
        bundleID: String,
        name: String?,
        opensIn target: BrowserTarget,
        origin: Origin = .appDefault
    ) -> Rule {
        Rule(
            name: "From \(name ?? bundleID)",
            conditions: [.sourceApp(bundleID, name: name)],
            action: .open(target),
            origin: origin
        )
    }
}

/// One condition inside a rule. Stored flat (kind + value) so it encodes to readable JSON
/// and maps directly onto an editing form.
public struct RuleCondition: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case domain
        case urlGlob
        case urlRegex
        case sourceApp
        case scheme
        case port
        case pathPrefix
        case queryContains
        case timeWindow

        public var title: String {
            switch self {
            case .domain: "Domain"
            case .urlGlob: "URL matches (glob)"
            case .urlRegex: "URL matches (regex)"
            case .sourceApp: "Source app"
            case .scheme: "Scheme"
            case .port: "Port"
            case .pathPrefix: "Path starts with"
            case .queryContains: "Query contains"
            case .timeWindow: "Time window"
            }
        }
    }

    public var kind: Kind
    /// Pattern, bundle identifier, scheme, port, prefix or query fragment depending on `kind`.
    public var value: String
    /// Domain conditions only: whether `*.example.com` also matches `example.com`.
    public var includeRoot: Bool?
    /// Source-app conditions only: the display name captured when the rule was made.
    public var label: String?
    /// Time-window conditions only.
    public var timeWindow: TimeWindow?

    public init(
        kind: Kind,
        value: String = "",
        includeRoot: Bool? = nil,
        label: String? = nil,
        timeWindow: TimeWindow? = nil
    ) {
        self.kind = kind
        self.value = value
        self.includeRoot = includeRoot
        self.label = label
        self.timeWindow = timeWindow
    }

    public static func domain(_ pattern: String, includeRoot: Bool = true) -> RuleCondition {
        RuleCondition(kind: .domain, value: pattern, includeRoot: includeRoot)
    }

    public static func glob(_ pattern: String) -> RuleCondition {
        RuleCondition(kind: .urlGlob, value: pattern)
    }

    public static func regex(_ pattern: String) -> RuleCondition {
        RuleCondition(kind: .urlRegex, value: pattern)
    }

    public static func sourceApp(_ bundleID: String, name: String? = nil) -> RuleCondition {
        RuleCondition(kind: .sourceApp, value: bundleID, label: name)
    }

    public static func scheme(_ scheme: String) -> RuleCondition {
        RuleCondition(kind: .scheme, value: scheme)
    }

    public static func port(_ port: Int) -> RuleCondition {
        RuleCondition(kind: .port, value: String(port))
    }

    public static func pathPrefix(_ prefix: String) -> RuleCondition {
        RuleCondition(kind: .pathPrefix, value: prefix)
    }

    public static func queryContains(_ fragment: String) -> RuleCondition {
        RuleCondition(kind: .queryContains, value: fragment)
    }

    public static func time(_ window: TimeWindow) -> RuleCondition {
        RuleCondition(kind: .timeWindow, timeWindow: window)
    }

    public var summary: String {
        switch kind {
        case .domain: value
        case .urlGlob: value
        case .urlRegex: "/\(value)/"
        case .sourceApp: "from \(label ?? value)"
        case .scheme: "\(value)://"
        case .port: "port \(value)"
        case .pathPrefix: "path \(value)…"
        case .queryContains: "query ∋ \(value)"
        case .timeWindow: timeWindow?.summary ?? "time window"
        }
    }
}

/// What a matching rule does.
public struct RuleAction: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case openBrowser
        case showChooser
        case rewrite
        case block

        public var title: String {
            switch self {
            case .openBrowser: "Open in browser"
            case .showChooser: "Always ask (show chooser)"
            case .rewrite: "Rewrite link, then continue"
            case .block: "Ignore (do nothing)"
            }
        }
    }

    public var kind: Kind
    public var target: BrowserTarget?
    public var rewrite: RewriteSpec?

    public init(kind: Kind, target: BrowserTarget? = nil, rewrite: RewriteSpec? = nil) {
        self.kind = kind
        self.target = target
        self.rewrite = rewrite
    }

    public static func open(_ target: BrowserTarget) -> RuleAction {
        RuleAction(kind: .openBrowser, target: target)
    }

    public static let showChooser = RuleAction(kind: .showChooser)
    public static let block = RuleAction(kind: .block)

    public static func rewrite(_ spec: RewriteSpec) -> RuleAction {
        RuleAction(kind: .rewrite, rewrite: spec)
    }

    /// An "open" action that has not been pointed at a browser yet (fresh templates).
    public var needsBrowser: Bool {
        kind == .openBrowser && (target?.bundleID.isEmpty ?? true)
    }
}

/// Where a link should open.
public struct BrowserTarget: Codable, Hashable, Sendable {
    public var bundleID: String
    /// Chromium profile directory (e.g. "Profile 1") or Firefox profile name.
    public var profile: String?
    /// Display name of the profile, kept for UI.
    public var profileName: String?
    public var privateWindow: Bool

    public init(bundleID: String, profile: String? = nil, profileName: String? = nil, privateWindow: Bool = false) {
        self.bundleID = bundleID
        self.profile = profile
        self.profileName = profileName
        self.privateWindow = privateWindow
    }
}

/// How a `rewrite` action transforms the link before evaluation continues.
public struct RewriteSpec: Codable, Hashable, Sendable {
    public var stripTracking: Bool
    public var unwrapRedirects: Bool
    /// Optional regular expression applied to the absolute URL string.
    public var find: String?
    /// Replacement template for `find` (supports `$1`-style references).
    public var replace: String?

    public init(stripTracking: Bool = true, unwrapRedirects: Bool = true, find: String? = nil, replace: String? = nil) {
        self.stripTracking = stripTracking
        self.unwrapRedirects = unwrapRedirects
        self.find = find
        self.replace = replace
    }
}

/// A weekly recurring window such as weekdays 09:00–18:00. Windows may wrap past midnight.
public struct TimeWindow: Codable, Hashable, Sendable {
    /// Calendar weekday numbers, 1 = Sunday … 7 = Saturday.
    public var weekdays: Set<Int>
    /// Minutes after midnight, inclusive.
    public var startMinute: Int
    /// Minutes after midnight, exclusive.
    public var endMinute: Int

    public init(weekdays: Set<Int>, startMinute: Int, endMinute: Int) {
        self.weekdays = weekdays
        self.startMinute = startMinute
        self.endMinute = endMinute
    }

    public static let workHours = TimeWindow(weekdays: [2, 3, 4, 5, 6], startMinute: 9 * 60, endMinute: 18 * 60)

    public func contains(_ date: Date, calendar: Calendar) -> Bool {
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard let weekday = parts.weekday, let hour = parts.hour, let minute = parts.minute else { return false }
        let now = hour * 60 + minute
        if startMinute <= endMinute {
            return weekdays.contains(weekday) && now >= startMinute && now < endMinute
        }
        // Overnight window: the late part belongs to `weekday`, the early part to the day before.
        if now >= startMinute { return weekdays.contains(weekday) }
        if now < endMinute {
            let previous = weekday == 1 ? 7 : weekday - 1
            return weekdays.contains(previous)
        }
        return false
    }

    public var summary: String {
        let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        let days: String
        if weekdays == [2, 3, 4, 5, 6] {
            days = "Weekdays"
        } else if weekdays == [1, 7] {
            days = "Weekends"
        } else if weekdays.count == 7 {
            days = "Every day"
        } else {
            days = weekdays.sorted().compactMap { (1...7).contains($0) ? names[$0 - 1] : nil }.joined(separator: ", ")
        }
        return "\(days) \(Self.format(startMinute))–\(Self.format(endMinute))"
    }

    static func format(_ minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60, minute % 60)
    }
}
