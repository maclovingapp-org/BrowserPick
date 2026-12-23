import Foundation

/// The global mode chosen in the menu bar.
public enum RoutingMode: String, Codable, CaseIterable, Sendable {
    /// Always show the chooser, ignoring rules.
    case askAlways
    /// Apply rules; fall back to `FallbackBehavior` when none match.
    case useRules
    /// Send everything to the fallback browser without asking.
    case paused

    public var title: String {
        switch self {
        case .askAlways: "Ask every time"
        case .useRules: "Use rules"
        case .paused: "Pause"
        }
    }
}

/// What happens when no rule matches.
public enum FallbackBehavior: String, Codable, CaseIterable, Sendable {
    case askMe
    case openFallback

    public var title: String {
        switch self {
        case .askMe: "Ask me"
        case .openFallback: "Open in fallback browser"
        }
    }
}

/// The final routing decision for one link.
public enum RoutingDecision: Hashable, Sendable {
    public enum ChooserReason: Hashable, Sendable {
        case modifierHeld
        case askAlwaysMode
        case ruleAsked(UUID)
        case noRuleMatched
        case browserMissing(bundleID: String, ruleID: UUID?)
        case noFallback
    }

    case showChooser(URL, ChooserReason)
    case open(URL, BrowserTarget, ruleID: UUID?)
    case block(URL, ruleID: UUID)

    public var url: URL {
        switch self {
        case .showChooser(let url, _), .open(let url, _, _), .block(let url, _): url
        }
    }
}

/// Pure routing logic: given the link, settings and installed browsers, decide what to do.
public struct LinkDecider: Sendable {
    public var mode: RoutingMode
    public var fallbackBehavior: FallbackBehavior
    public var fallbackBrowserID: String?
    public var installedBrowserIDs: Set<String>
    /// BrowserPick's own bundle identifier; never a valid target (prevents loops).
    public var selfBundleID: String

    public init(
        mode: RoutingMode,
        fallbackBehavior: FallbackBehavior,
        fallbackBrowserID: String?,
        installedBrowserIDs: Set<String>,
        selfBundleID: String
    ) {
        self.mode = mode
        self.fallbackBehavior = fallbackBehavior
        self.fallbackBrowserID = fallbackBrowserID
        self.installedBrowserIDs = installedBrowserIDs
        self.selfBundleID = selfBundleID
    }

    public func isUsable(_ bundleID: String) -> Bool {
        !bundleID.isEmpty
            && bundleID.caseInsensitiveCompare(selfBundleID) != .orderedSame
            && installedBrowserIDs.contains(bundleID)
    }

    public func decide(_ context: LinkContext, engine: RulesEngine, forceChooser: Bool) -> RoutingDecision {
        if forceChooser { return .showChooser(context.url, .modifierHeld) }

        switch mode {
        case .askAlways:
            return .showChooser(context.url, .askAlwaysMode)
        case .paused:
            return fallback(context.url)
        case .useRules:
            break
        }

        let evaluation = engine.evaluate(context)
        let url = evaluation.url
        guard let rule = evaluation.matchedRule else {
            switch fallbackBehavior {
            case .askMe: return .showChooser(url, .noRuleMatched)
            case .openFallback: return fallback(url)
            }
        }
        switch rule.action.kind {
        case .openBrowser:
            guard let target = rule.action.target else { return .showChooser(url, .noRuleMatched) }
            guard isUsable(target.bundleID) else {
                return .showChooser(url, .browserMissing(bundleID: target.bundleID, ruleID: rule.id))
            }
            return .open(url, target, ruleID: rule.id)
        case .showChooser:
            return .showChooser(url, .ruleAsked(rule.id))
        case .block:
            return .block(url, ruleID: rule.id)
        case .rewrite:
            // Rewrites never terminate evaluation; treat defensively as "no match".
            return fallbackBehavior == .askMe ? .showChooser(url, .noRuleMatched) : fallback(url)
        }
    }

    func fallback(_ url: URL) -> RoutingDecision {
        guard let id = fallbackBrowserID else { return .showChooser(url, .noFallback) }
        guard isUsable(id) else { return .showChooser(url, .browserMissing(bundleID: id, ruleID: nil)) }
        return .open(url, BrowserTarget(bundleID: id), ruleID: nil)
    }
}
