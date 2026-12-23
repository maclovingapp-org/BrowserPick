import Foundation

/// Everything the engine knows about an incoming link.
public struct LinkContext: Sendable {
    public var url: URL
    public var sourceBundleID: String?
    public var date: Date
    public var calendar: Calendar

    public init(url: URL, sourceBundleID: String? = nil, date: Date = Date(), calendar: Calendar = .current) {
        self.url = url
        self.sourceBundleID = sourceBundleID
        self.date = date
        self.calendar = calendar
    }
}

/// Result of running a link through the rule list.
public struct RuleEvaluation: Sendable {
    public struct Step: Hashable, Sendable {
        public enum Outcome: Hashable, Sendable {
            case matched
            case rewrote(to: URL)
            case skippedDisabled
            case skippedNeedsBrowser
            case skippedInvalid(String)
            case failed(condition: String)
        }

        public let ruleID: UUID
        public let ruleName: String
        public let outcome: Outcome
    }

    /// The URL after any rewrite actions.
    public let url: URL
    /// The first rule whose conditions matched and whose action is terminal, if any.
    public let matchedRule: Rule?
    public let matchedIndex: Int?
    /// Per-rule explanation used by the "Test a link" field.
    public let steps: [Step]

    public var action: RuleAction? { matchedRule?.action }
}

/// Evaluates rules top to bottom; first terminal match wins. Rules are compiled once
/// (regexes, globs and domain patterns cached), so evaluation is a linear scan with no allocation-heavy work.
public struct RulesEngine: Sendable {
    public let rules: [Rule]
    let compiled: [CompiledRule]

    public init(rules: [Rule]) {
        self.rules = rules
        self.compiled = rules.map(CompiledRule.init)
    }

    public static let empty = RulesEngine(rules: [])

    /// Validation errors for a rule, keyed by condition index.
    public func problems(for ruleID: UUID) -> [Int: String] {
        guard let rule = compiled.first(where: { $0.rule.id == ruleID }) else { return [:] }
        return rule.errors
    }

    public func evaluate(_ context: LinkContext, explain: Bool = false) -> RuleEvaluation {
        var url = context.url
        var input = MatchInput(context: context, url: url)
        var steps: [RuleEvaluation.Step] = []
        if explain { steps.reserveCapacity(compiled.count) }

        for (index, rule) in compiled.enumerated() {
            let base = rule.rule
            guard base.isEnabled else {
                if explain { steps.append(.init(ruleID: base.id, ruleName: base.name, outcome: .skippedDisabled)) }
                continue
            }
            if base.action.needsBrowser {
                if explain { steps.append(.init(ruleID: base.id, ruleName: base.name, outcome: .skippedNeedsBrowser)) }
                continue
            }
            if let error = rule.errors.values.first {
                if explain { steps.append(.init(ruleID: base.id, ruleName: base.name, outcome: .skippedInvalid(error))) }
                continue
            }
            if let failed = rule.firstFailingCondition(input) {
                if explain {
                    steps.append(.init(ruleID: base.id, ruleName: base.name, outcome: .failed(condition: failed.summary)))
                }
                continue
            }
            if base.action.kind == .rewrite, let spec = base.action.rewrite {
                let rewritten = rule.apply(spec, to: url)
                if explain { steps.append(.init(ruleID: base.id, ruleName: base.name, outcome: .rewrote(to: rewritten))) }
                if rewritten != url {
                    url = rewritten
                    input = MatchInput(context: context, url: url)
                }
                continue
            }
            if explain { steps.append(.init(ruleID: base.id, ruleName: base.name, outcome: .matched)) }
            return RuleEvaluation(url: url, matchedRule: base, matchedIndex: index, steps: steps)
        }
        return RuleEvaluation(url: url, matchedRule: nil, matchedIndex: nil, steps: steps)
    }
}

/// Pre-computed facts about the URL so each condition check is cheap.
struct MatchInput {
    let url: URL
    let absolute: String
    let host: String?
    let scheme: String
    let port: Int?
    let path: String
    let query: String
    let sourceBundleID: String?
    let date: Date
    let calendar: Calendar

    init(context: LinkContext, url: URL) {
        self.url = url
        self.absolute = url.absoluteString
        self.host = HostNormalizer.host(of: url)
        let scheme = url.scheme?.lowercased() ?? ""
        self.scheme = scheme
        self.port = url.port ?? (scheme == "https" ? 443 : scheme == "http" ? 80 : nil)
        let path = url.path(percentEncoded: false)
        self.path = path.isEmpty ? "/" : path
        self.query = (url.query(percentEncoded: false) ?? "").lowercased()
        self.sourceBundleID = context.sourceBundleID?.lowercased()
        self.date = context.date
        self.calendar = context.calendar
    }
}

struct CompiledRule: Sendable {
    enum Matcher: Sendable {
        case domain(HostNormalizer.DomainPattern)
        case regex(NSRegularExpression)
        case sourceApp(String)
        case scheme(String)
        case port(Int)
        case pathPrefix(String)
        case queryContains(String)
        case time(TimeWindow)
        case never
    }

    let rule: Rule
    let matchers: [Matcher]
    let errors: [Int: String]
    let rewriteRegex: NSRegularExpression?

    init(_ rule: Rule) {
        self.rule = rule
        var matchers: [Matcher] = []
        var errors: [Int: String] = [:]
        for (index, condition) in rule.conditions.enumerated() {
            if let error = PatternCompiler.validate(condition) {
                errors[index] = error
                matchers.append(.never)
                continue
            }
            matchers.append(Self.matcher(for: condition))
        }
        self.matchers = matchers
        if let find = rule.action.rewrite?.find, !find.isEmpty {
            rewriteRegex = try? PatternCompiler.regex(find)
        } else {
            rewriteRegex = nil
        }
        self.errors = errors
    }

    static func matcher(for condition: RuleCondition) -> Matcher {
        switch condition.kind {
        case .domain:
            guard let pattern = HostNormalizer.DomainPattern(condition.value, includeRoot: condition.includeRoot ?? true) else { return .never }
            return .domain(pattern)
        case .urlGlob:
            guard let regex = try? PatternCompiler.glob(condition.value) else { return .never }
            return .regex(regex)
        case .urlRegex:
            guard let regex = try? PatternCompiler.regex(condition.value) else { return .never }
            return .regex(regex)
        case .sourceApp:
            return .sourceApp(condition.value.lowercased())
        case .scheme:
            return .scheme(condition.value.lowercased())
        case .port:
            return Int(condition.value).map(Matcher.port) ?? .never
        case .pathPrefix:
            let prefix = condition.value.hasPrefix("/") ? condition.value : "/" + condition.value
            return .pathPrefix(prefix)
        case .queryContains:
            return .queryContains(condition.value.lowercased())
        case .timeWindow:
            return condition.timeWindow.map(Matcher.time) ?? .never
        }
    }

    /// Returns the first condition that does not match, or nil if all match.
    func firstFailingCondition(_ input: MatchInput) -> RuleCondition? {
        for (index, matcher) in matchers.enumerated() where !Self.matches(matcher, input) {
            return rule.conditions[index]
        }
        return nil
    }

    static func matches(_ matcher: Matcher, _ input: MatchInput) -> Bool {
        switch matcher {
        case .domain(let pattern):
            guard let host = input.host else { return false }
            return pattern.matches(normalizedHost: host)
        case .regex(let regex):
            return regex.hasMatch(in: input.absolute)
        case .sourceApp(let bundleID):
            return input.sourceBundleID == bundleID
        case .scheme(let scheme):
            return input.scheme == scheme
        case .port(let port):
            return input.port == port
        case .pathPrefix(let prefix):
            return input.path.hasPrefix(prefix)
        case .queryContains(let fragment):
            return input.query.contains(fragment)
        case .time(let window):
            return window.contains(input.date, calendar: input.calendar)
        case .never:
            return false
        }
    }

    func apply(_ spec: RewriteSpec, to url: URL) -> URL {
        var options = CleaningOptions.all
        options.stripTracking = spec.stripTracking
        if !spec.unwrapRedirects {
            options.unwrapGoogle = false
            options.unwrapSlack = false
            options.unwrapOutlook = false
            options.unwrapHubSpot = false
            options.unwrapFacebook = false
        }
        var result = URLCleaner.clean(url, options: options).cleaned
        if let regex = rewriteRegex {
            let string = result.absoluteString
            let replaced = regex.stringByReplacingMatches(
                in: string,
                range: NSRange(string.startIndex..., in: string),
                withTemplate: spec.replace ?? ""
            )
            if let rewritten = URLCleaner.webURL(replaced) {
                result = rewritten
            }
        }
        return result
    }
}
