import Foundation
import Testing
@testable import BrowserPickCore

private let chrome = BrowserTarget(bundleID: "com.google.Chrome")
private let safari = BrowserTarget(bundleID: "com.apple.Safari")
private func url(_ string: String) -> URL { URL(string: string)! }

@Suite("Shadowing detection")
struct ShadowTests {
    @Test("A wildcard shadows a later subdomain rule")
    func wildcardShadows() {
        let broad = Rule.domain("*.example.com", opensIn: chrome)
        let narrow = Rule.domain("docs.example.com", opensIn: safari)
        let conflicts = ShadowDetector.conflicts(in: [broad, narrow])
        #expect(conflicts == [.init(shadowed: narrow.id, by: broad.id, byName: broad.name)])
        #expect(ShadowDetector.conflicts(in: [narrow, broad]).isEmpty)
    }

    @Test("Root inclusion matters")
    func rootInclusion() {
        let noRoot = Rule(name: "n", conditions: [.domain("*.a.com", includeRoot: false)], action: .open(chrome))
        let root = Rule.domain("a.com", opensIn: safari)
        #expect(ShadowDetector.conflicts(in: [noRoot, root]).isEmpty)
        let withRoot = Rule.domain("*.a.com", opensIn: chrome)
        #expect(ShadowDetector.conflicts(in: [withRoot, root]).count == 1)
        let wildNoRoot = Rule(name: "w", conditions: [.domain("*.a.com", includeRoot: false)], action: .open(chrome))
        #expect(ShadowDetector.conflicts(in: [wildNoRoot, withRoot]).isEmpty)
        #expect(ShadowDetector.conflicts(in: [withRoot, wildNoRoot]).count == 1)
        let exact = Rule.domain("a.com", opensIn: chrome)
        #expect(ShadowDetector.conflicts(in: [exact, withRoot]).isEmpty)
    }

    @Test("Extra conditions on the later rule keep it shadowed; extra on the earlier do not")
    func extraConditions() {
        let domainOnly = Rule.domain("slack.com", opensIn: chrome)
        let domainAndSource = Rule(name: "ds", conditions: [.domain("slack.com"), .sourceApp("com.apple.mail")], action: .open(safari))
        #expect(ShadowDetector.conflicts(in: [domainOnly, domainAndSource]).count == 1)
        #expect(ShadowDetector.conflicts(in: [domainAndSource, domainOnly]).isEmpty)
    }

    @Test("An unconditional rule shadows everything after it")
    func catchAll() {
        let all = Rule(name: "all", conditions: [], action: .open(chrome))
        let later = Rule.domain("x.com", opensIn: safari)
        #expect(ShadowDetector.conflicts(in: [all, later]).count == 1)
    }

    @Test("Disabled, rewrite, incomplete and invalid rules never shadow")
    func nonTerminal() {
        var disabled = Rule(name: "all", conditions: [], action: .open(chrome))
        disabled.isEnabled = false
        let rewrite = Rule(name: "rw", conditions: [], action: .rewrite(RewriteSpec()))
        let incomplete = Rule(name: "t", conditions: [], action: .open(BrowserTarget(bundleID: "")))
        let invalid = Rule(name: "i", conditions: [.regex("(")], action: .open(chrome))
        let later = Rule.domain("x.com", opensIn: safari)
        for earlier in [disabled, rewrite, incomplete, invalid] {
            #expect(ShadowDetector.conflicts(in: [earlier, later]).isEmpty)
        }
    }

    @Test("Implication across condition kinds")
    func implications() {
        #expect(ShadowDetector.implies(.pathPrefix("docs/api"), .pathPrefix("/docs")))
        #expect(!ShadowDetector.implies(.pathPrefix("/doc"), .pathPrefix("/docs")))
        #expect(ShadowDetector.implies(.queryContains("ref=abc"), .queryContains("REF=")))
        #expect(ShadowDetector.implies(.scheme("HTTP"), .scheme("http")))
        #expect(ShadowDetector.implies(.port(80), .port(80)))
        #expect(ShadowDetector.implies(.glob("https://a.com/*"), .glob("https://a.com/*")))
        #expect(ShadowDetector.implies(.regex("x"), .regex("x")))
        #expect(ShadowDetector.implies(.glob("https://www.github.com/x/*"), .domain("github.com")))
        #expect(!ShadowDetector.implies(.glob("https://*.github.com/*"), .domain("github.com")))
        #expect(!ShadowDetector.implies(.glob("no-scheme"), .domain("github.com")))
        #expect(ShadowDetector.implies(.time(.workHours), .time(.workHours)))
        #expect(!ShadowDetector.implies(RuleCondition(kind: .timeWindow), .time(.workHours)))
        #expect(!ShadowDetector.implies(.domain(""), .domain("a.com")))
        #expect(!ShadowDetector.implies(.sourceApp("a"), .domain("a.com")))
        #expect(ShadowDetector.implies(.sourceApp("COM.A"), .sourceApp("com.a")))
    }
}

@Suite("Routing decisions")
struct DeciderTests {
    let installed: Set<String> = ["com.google.Chrome", "com.apple.Safari"]

    func decider(_ mode: RoutingMode = .useRules, fallback: FallbackBehavior = .askMe, fallbackID: String? = "com.apple.Safari") -> LinkDecider {
        LinkDecider(mode: mode, fallbackBehavior: fallback, fallbackBrowserID: fallbackID,
                    installedBrowserIDs: installed, selfBundleID: "com.macloving.browserpick")
    }

    @Test("Modifier forces the chooser even when a rule matches")
    func modifier() {
        let engine = RulesEngine(rules: [.domain("a.com", opensIn: chrome)])
        let decision = decider().decide(LinkContext(url: url("https://a.com")), engine: engine, forceChooser: true)
        #expect(decision == .showChooser(url("https://a.com"), .modifierHeld))
    }

    @Test("Modes")
    func modes() {
        let engine = RulesEngine(rules: [.domain("a.com", opensIn: chrome)])
        let context = LinkContext(url: url("https://a.com"))
        #expect(decider(.askAlways).decide(context, engine: engine, forceChooser: false) == .showChooser(context.url, .askAlwaysMode))
        #expect(decider(.paused).decide(context, engine: engine, forceChooser: false) == .open(context.url, safari, ruleID: nil))
        #expect(decider(.paused, fallbackID: nil).decide(context, engine: engine, forceChooser: false) == .showChooser(context.url, .noFallback))
        let rule = engine.rules[0]
        #expect(decider().decide(context, engine: engine, forceChooser: false) == .open(context.url, chrome, ruleID: rule.id))
        #expect(RoutingMode.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(FallbackBehavior.allCases.allSatisfy { !$0.title.isEmpty })
    }

    @Test("No match uses the fallback behaviour")
    func noMatch() {
        let context = LinkContext(url: url("https://b.com"))
        #expect(decider(fallback: .askMe).decide(context, engine: .empty, forceChooser: false) == .showChooser(context.url, .noRuleMatched))
        #expect(decider(fallback: .openFallback).decide(context, engine: .empty, forceChooser: false) == .open(context.url, safari, ruleID: nil))
    }

    @Test("Missing browsers fall back to the chooser")
    func missingBrowser() {
        let ghost = BrowserTarget(bundleID: "com.example.uninstalled")
        let rule = Rule.domain("a.com", opensIn: ghost)
        let context = LinkContext(url: url("https://a.com"))
        let decision = decider().decide(context, engine: RulesEngine(rules: [rule]), forceChooser: false)
        #expect(decision == .showChooser(context.url, .browserMissing(bundleID: ghost.bundleID, ruleID: rule.id)))
        let paused = decider(.paused, fallbackID: "com.example.gone").decide(context, engine: .empty, forceChooser: false)
        #expect(paused == .showChooser(context.url, .browserMissing(bundleID: "com.example.gone", ruleID: nil)))
    }

    @Test("BrowserPick never routes to itself")
    func selfLoop() {
        var decider = decider()
        decider.installedBrowserIDs.insert("com.macloving.browserpick")
        let rule = Rule.domain("a.com", opensIn: BrowserTarget(bundleID: "APP.browserpick.BrowserPick"))
        let decision = decider.decide(LinkContext(url: url("https://a.com")), engine: RulesEngine(rules: [rule]), forceChooser: false)
        guard case .showChooser(_, .browserMissing) = decision else {
            Issue.record("expected chooser, got \(decision)")
            return
        }
        #expect(!decider.isUsable(""))
    }

    @Test("Ask and block actions")
    func askAndBlock() {
        let ask = Rule(name: "ask", conditions: [.domain("a.com")], action: .showChooser)
        let block = Rule(name: "block", conditions: [.domain("t.co")], action: .block)
        let engine = RulesEngine(rules: [ask, block])
        let a = LinkContext(url: url("https://a.com"))
        let t = LinkContext(url: url("https://t.co/x"))
        #expect(decider().decide(a, engine: engine, forceChooser: false) == .showChooser(a.url, .ruleAsked(ask.id)))
        #expect(decider().decide(t, engine: engine, forceChooser: false) == .block(t.url, ruleID: block.id))
        #expect(decider().decide(t, engine: engine, forceChooser: false).url == t.url)
        let noTarget = Rule(name: "n", conditions: [], action: RuleAction(kind: .openBrowser, target: nil))
        #expect(noTarget.action.needsBrowser)
    }

    @Test("Rewritten URL is what gets opened")
    func rewriteThenOpen() {
        let rules = [Rule(name: "clean", conditions: [], action: .rewrite(RewriteSpec())), .domain("a.com", opensIn: chrome)]
        let decision = decider().decide(LinkContext(url: url("https://a.com/?utm_medium=x")), engine: RulesEngine(rules: rules), forceChooser: false)
        #expect(decision.url.absoluteString == "https://a.com/")
    }
}
