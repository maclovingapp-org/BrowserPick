import Foundation
import Testing
@testable import BrowserPickCore

private let chrome = BrowserTarget(bundleID: "com.google.Chrome")
private let safari = BrowserTarget(bundleID: "com.apple.Safari")

private func url(_ string: String) -> URL { URL(string: string)! }

private func match(_ rules: [Rule], _ link: String, source: String? = nil, date: Date = Date()) -> Rule? {
    RulesEngine(rules: rules).evaluate(LinkContext(url: url(link), sourceBundleID: source, date: date)).matchedRule
}

@Suite("Domain matching")
struct DomainMatchingTests {
    @Test("Exact host matches, subdomains do not")
    func exactHost() {
        let rules = [Rule.domain("example.com", opensIn: chrome)]
        #expect(match(rules, "https://example.com/a") != nil)
        #expect(match(rules, "https://EXAMPLE.com.") != nil)
        #expect(match(rules, "https://docs.example.com") == nil)
        #expect(match(rules, "https://notexample.com") == nil)
    }

    @Test("www. is normalised on both sides")
    func wwwNormalisation() {
        #expect(match([Rule.domain("example.com", opensIn: chrome)], "https://www.example.com") != nil)
        #expect(match([Rule.domain("www.example.com", opensIn: chrome)], "https://example.com") != nil)
        #expect(match([Rule.domain("www.example.com", opensIn: chrome)], "https://www.example.com") != nil)
    }

    @Test("Wildcard matches subdomains and optionally the root")
    func wildcard() {
        let withRoot = [Rule.domain("*.example.com", opensIn: chrome)]
        #expect(match(withRoot, "https://app.example.com") != nil)
        #expect(match(withRoot, "https://a.b.example.com/x") != nil)
        #expect(match(withRoot, "https://example.com") != nil)
        #expect(match(withRoot, "https://evilexample.com") == nil)

        let noRoot = [Rule(name: "x", conditions: [.domain("*.example.com", includeRoot: false)], action: .open(chrome))]
        #expect(match(noRoot, "https://example.com") == nil)
        #expect(match(noRoot, "https://app.example.com") != nil)
        #expect(match([Rule.domain(".example.com", opensIn: chrome)], "https://x.example.com") != nil)
    }

    @Test("Internationalised domain names match in Unicode and punycode form")
    func idn() {
        let rules = [Rule.domain("bücher.de", opensIn: chrome)]
        #expect(match(rules, "https://bücher.de/") != nil)
        #expect(match(rules, "https://xn--bcher-kva.de/") != nil)
        let puny = [Rule.domain("*.xn--bcher-kva.de", opensIn: chrome)]
        #expect(match(puny, "https://shop.bücher.de") != nil)
        #expect(HostNormalizer.normalize("WWW.Bücher.DE.") == "xn--bcher-kva.de")
    }

    @Test("Pasted URLs and paths in domain patterns are tolerated")
    func forgivingPatterns() {
        #expect(HostNormalizer.DomainPattern("https://www.github.com/foo")?.base == "github.com")
        #expect(HostNormalizer.DomainPattern("github.com/foo")?.base == "github.com")
        #expect(HostNormalizer.DomainPattern("") == nil)
        #expect(HostNormalizer.DomainPattern("*.") == nil)
        #expect(HostNormalizer.DomainPattern("exa mple.com") == nil)
    }

    @Test("URLs without hosts never match domain rules")
    func noHost() {
        #expect(match([Rule.domain("example.com", opensIn: chrome)], "mailto:someone@example.com") == nil)
        #expect(HostNormalizer.host(of: url("file:///tmp/x.html")) == nil)
    }
}

@Suite("Other conditions")
struct ConditionTests {
    @Test("Glob patterns are anchored and case-insensitive")
    func glob() {
        let rules = [Rule(name: "g", conditions: [.glob("https://github.com/example/*")], action: .open(chrome))]
        #expect(match(rules, "https://github.com/example/site") != nil)
        #expect(match(rules, "https://GITHUB.com/example/site/pulls") != nil)
        #expect(match(rules, "https://github.com/apple/swift") == nil)
        #expect(match(rules, "http://github.com/example/x") == nil)
        let single = [Rule(name: "q", conditions: [.glob("https://a.com/?")], action: .open(chrome))]
        #expect(match(single, "https://a.com/x") != nil)
        #expect(match(single, "https://a.com/xy") == nil)
        let literal = [Rule(name: "l", conditions: [.glob("https://a.com/file.html")], action: .open(chrome))]
        #expect(match(literal, "https://a.com/fileXhtml") == nil)
    }

    @Test("Regex patterns match anywhere; invalid ones never match")
    func regex() {
        let rules = [Rule(name: "r", conditions: [.regex(#"/issues/\d+$"#)], action: .open(chrome))]
        #expect(match(rules, "https://github.com/a/b/issues/42") != nil)
        #expect(match(rules, "https://github.com/a/b/issues/new") == nil)
        let broken = [Rule(name: "b", conditions: [.regex("([")], action: .open(chrome))]
        #expect(match(broken, "https://anything.com") == nil)
        #expect(PatternCompiler.validate(.regex("([")) != nil)
        #expect(PatternCompiler.validate(.regex("ok")) == nil)
        #expect(PatternCompiler.validate(.regex("")) != nil)
        #expect(PatternCompiler.validate(.glob(" ")) != nil)
    }

    @Test("Source app compares bundle identifiers case-insensitively")
    func sourceApp() {
        let rules = [Rule.sourceApp(bundleID: "com.tinyspeck.slackmacgap", name: "Slack", opensIn: chrome)]
        #expect(match(rules, "https://x.com", source: "com.tinyspeck.SlackMacGap") != nil)
        #expect(match(rules, "https://x.com", source: "com.apple.mail") == nil)
        #expect(match(rules, "https://x.com", source: nil) == nil)
    }

    @Test("Scheme, port, path prefix and query conditions")
    func structural() {
        let scheme = [Rule(name: "s", conditions: [.scheme("http")], action: .open(chrome))]
        #expect(match(scheme, "http://a.com") != nil)
        #expect(match(scheme, "https://a.com") == nil)

        let port = [Rule(name: "p", conditions: [.port(8080)], action: .open(chrome))]
        #expect(match(port, "http://localhost:8080/") != nil)
        #expect(match(port, "http://localhost/") == nil)
        let defaultPort = [Rule(name: "p", conditions: [.port(443)], action: .open(chrome))]
        #expect(match(defaultPort, "https://a.com") != nil)

        let path = [Rule(name: "pp", conditions: [.pathPrefix("docs")], action: .open(chrome))]
        #expect(match(path, "https://a.com/docs/intro") != nil)
        #expect(match(path, "https://a.com/blog") == nil)
        let root = [Rule(name: "root", conditions: [.pathPrefix("/")], action: .open(chrome))]
        #expect(match(root, "https://a.com") != nil)

        let query = [Rule(name: "q", conditions: [.queryContains("Ref=Newsletter")], action: .open(chrome))]
        #expect(match(query, "https://a.com/?ref=newsletter&x=1") != nil)
        #expect(match(query, "https://a.com/?x=1") == nil)
    }

    @Test("Time windows, including overnight wrap")
    func timeWindows() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        func date(_ weekday: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            // 2026-09-27 is a Sunday (weekday 1).
            calendar.date(from: DateComponents(year: 2026, month: 9, day: 26 + weekday, hour: hour, minute: minute))!
        }
        let work = TimeWindow.workHours
        #expect(work.contains(date(2, 9), calendar: calendar))
        #expect(work.contains(date(6, 17, 59), calendar: calendar))
        #expect(!work.contains(date(6, 18), calendar: calendar))
        #expect(!work.contains(date(1, 12), calendar: calendar))
        #expect(!work.contains(date(3, 8, 59), calendar: calendar))

        let night = TimeWindow(weekdays: [6], startMinute: 22 * 60, endMinute: 2 * 60)
        #expect(night.contains(date(6, 23), calendar: calendar))
        #expect(night.contains(date(7, 1), calendar: calendar))
        #expect(!night.contains(date(7, 3), calendar: calendar))
        #expect(!night.contains(date(6, 1), calendar: calendar))
        let sundayNight = TimeWindow(weekdays: [7], startMinute: 22 * 60, endMinute: 2 * 60)
        #expect(sundayNight.contains(date(1, 1), calendar: calendar))

        let rule = Rule(name: "t", conditions: [.time(work)], action: .open(chrome))
        let engine = RulesEngine(rules: [rule])
        #expect(engine.evaluate(LinkContext(url: url("https://a.com"), date: date(2, 10), calendar: calendar)).matchedRule != nil)
        #expect(engine.evaluate(LinkContext(url: url("https://a.com"), date: date(1, 10), calendar: calendar)).matchedRule == nil)

        #expect(work.summary == "Weekdays 09:00–18:00")
        #expect(TimeWindow(weekdays: [1, 7], startMinute: 0, endMinute: 60).summary == "Weekends 00:00–01:00")
        #expect(TimeWindow(weekdays: Set(1...7), startMinute: 0, endMinute: 60).summary.hasPrefix("Every day"))
        #expect(TimeWindow(weekdays: [2, 4], startMinute: 0, endMinute: 60).summary.hasPrefix("Mon, Wed"))
        #expect(PatternCompiler.validate(.time(TimeWindow(weekdays: [], startMinute: 0, endMinute: 1))) != nil)
        #expect(PatternCompiler.validate(.time(TimeWindow(weekdays: [2], startMinute: 5, endMinute: 5))) != nil)
        #expect(PatternCompiler.validate(RuleCondition(kind: .timeWindow)) != nil)
    }

    @Test("All conditions must match")
    func conjunction() {
        let rule = Rule(name: "and", conditions: [.domain("slack.com"), .sourceApp("com.apple.mail")], action: .open(chrome))
        #expect(match([rule], "https://slack.com", source: "com.apple.mail") != nil)
        #expect(match([rule], "https://slack.com", source: "com.other") == nil)
        #expect(match([rule], "https://other.com", source: "com.apple.mail") == nil)
    }

    @Test("Validation messages for every kind")
    func validation() {
        #expect(PatternCompiler.validate(.domain("")) != nil)
        #expect(PatternCompiler.validate(.sourceApp("")) != nil)
        #expect(PatternCompiler.validate(.scheme("ftp")) != nil)
        #expect(PatternCompiler.validate(.scheme("HTTPS")) == nil)
        #expect(PatternCompiler.validate(.port(0)) != nil)
        #expect(PatternCompiler.validate(RuleCondition(kind: .port, value: "abc")) != nil)
        #expect(PatternCompiler.validate(.port(8443)) == nil)
        #expect(PatternCompiler.validate(.pathPrefix("")) != nil)
        #expect(PatternCompiler.validate(.queryContains("")) != nil)
        #expect(PatternCompiler.PatternError.empty.description.isEmpty == false)
    }
}

@Suite("Ordering and actions")
struct OrderingTests {
    @Test("First match wins, disabled rules are skipped")
    func firstMatchWins() {
        let first = Rule.domain("*.example.com", opensIn: chrome)
        let second = Rule.domain("docs.example.com", opensIn: safari)
        #expect(match([first, second], "https://docs.example.com")?.id == first.id)
        #expect(match([second, first], "https://docs.example.com")?.id == second.id)
        var disabled = first
        disabled.isEnabled = false
        #expect(match([disabled, second], "https://docs.example.com")?.id == second.id)
    }

    @Test("Rules that still need a browser are skipped")
    func needsBrowser() {
        let template = RuleTemplate.all[0].makeRules()
        #expect(template.allSatisfy { !$0.isEnabled && $0.action.needsBrowser })
        var enabled = template[0]
        enabled.isEnabled = true
        let evaluation = RulesEngine(rules: [enabled]).evaluate(LinkContext(url: url("https://app.example.com")), explain: true)
        #expect(evaluation.matchedRule == nil)
        #expect(evaluation.steps.first?.outcome == .skippedNeedsBrowser)
    }

    @Test("Rewrite actions transform the link and evaluation continues")
    func rewriteContinues() {
        let rewrite = Rule(name: "clean", conditions: [], action: .rewrite(RewriteSpec()))
        let target = Rule.domain("github.com", opensIn: chrome)
        let evaluation = RulesEngine(rules: [rewrite, target]).evaluate(
            LinkContext(url: url("https://www.google.com/url?q=https%3A%2F%2Fgithub.com%2Fx%3Futm_source%3Dy")), explain: true
        )
        #expect(evaluation.matchedRule?.id == target.id)
        #expect(evaluation.url.absoluteString == "https://github.com/x")
        #expect(evaluation.matchedIndex == 1)
        if case .rewrote(let to) = evaluation.steps[0].outcome {
            #expect(to.absoluteString == "https://github.com/x")
        } else {
            Issue.record("expected rewrite step")
        }
    }

    @Test("Regex rewrite with a template")
    func regexRewrite() {
        let spec = RewriteSpec(stripTracking: false, unwrapRedirects: false, find: "^http://", replace: "https://")
        let rules = [Rule(name: "upgrade", conditions: [], action: .rewrite(spec))]
        let result = RulesEngine(rules: rules).evaluate(LinkContext(url: url("http://example.com/?utm_source=a")))
        #expect(result.url.absoluteString == "https://example.com/?utm_source=a")
        #expect(result.matchedRule == nil)
    }

    @Test("Explanations describe each rule's outcome")
    func explain() {
        var disabled = Rule.domain("a.com", opensIn: chrome)
        disabled.isEnabled = false
        let invalid = Rule(name: "bad", conditions: [.regex("(")], action: .open(chrome))
        let miss = Rule.domain("b.com", opensIn: chrome)
        let hit = Rule.domain("c.com", opensIn: safari)
        let engine = RulesEngine(rules: [disabled, invalid, miss, hit])
        let evaluation = engine.evaluate(LinkContext(url: url("https://c.com")), explain: true)
        #expect(evaluation.steps.count == 4)
        #expect(evaluation.steps[0].outcome == .skippedDisabled)
        if case .skippedInvalid(let reason) = evaluation.steps[1].outcome {
            #expect(!reason.isEmpty)
        } else {
            Issue.record("expected invalid step")
        }
        #expect(evaluation.steps[2].outcome == .failed(condition: "b.com"))
        #expect(evaluation.steps[3].outcome == .matched)
        #expect(evaluation.action?.target == safari)
        #expect(engine.problems(for: invalid.id).count == 1)
        #expect(engine.problems(for: UUID()).isEmpty)
        #expect(RulesEngine.empty.evaluate(LinkContext(url: url("https://c.com"))).matchedRule == nil)
    }

    @Test("Rule helpers and summaries")
    func summaries() {
        let rule = Rule(name: "r", conditions: [
            .domain("a.com"), .glob("x*"), .regex("y"), .sourceApp("id", name: "Slack"), .scheme("https"),
            .port(1), .pathPrefix("/p"), .queryContains("q"), .time(.workHours)
        ], action: .showChooser)
        #expect(rule.conditionSummary.contains("from Slack"))
        #expect(rule.conditionSummary.contains("Weekdays"))
        #expect(Rule(name: "e", conditions: [], action: .block).conditionSummary == "Every link")
        #expect(RuleCondition(kind: .timeWindow).summary == "time window")
        let copy = rule.duplicated()
        #expect(copy.id != rule.id && copy.name == "r copy" && copy.conditions == rule.conditions)
        #expect(RuleCondition.Kind.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(RuleAction.Kind.allCases.allSatisfy { !$0.title.isEmpty })
    }
}

@Suite("Performance")
struct PerformanceTests {
    @Test("500 rules evaluate in under a millisecond")
    func fiveHundredRules() {
        var rules: [Rule] = []
        for index in 0..<500 {
            switch index % 4 {
            case 0: rules.append(.domain("*.site\(index).com", opensIn: chrome))
            case 1: rules.append(Rule(name: "g\(index)", conditions: [.glob("https://host\(index).com/*")], action: .open(chrome)))
            case 2: rules.append(Rule(name: "r\(index)", conditions: [.regex("example\(index)\\.org/path")], action: .open(chrome)))
            default: rules.append(.sourceApp(bundleID: "com.example.app\(index)", name: nil, opensIn: chrome))
            }
        }
        let engine = RulesEngine(rules: rules)
        let context = LinkContext(url: url("https://nomatch.example.net/some/long/path?with=query"), sourceBundleID: "com.apple.mail")
        _ = engine.evaluate(context)
        let clock = ContinuousClock()
        let iterations = 50
        let elapsed = clock.measure {
            for _ in 0..<iterations { _ = engine.evaluate(context) }
        }
        let perEvaluation = elapsed / iterations
        print("⏱ 500-rule evaluation: \(perEvaluation)")
        #expect(perEvaluation < .milliseconds(1))
    }
}
