import Foundation
import Testing
@testable import BrowserPickCore

private let chrome = BrowserTarget(bundleID: "com.google.Chrome")

/// Input that another app, a web page or a shared file could use against BrowserPick.
@Suite("Hostile input", .serialized)
struct HostileInputTests {
    private func opens(_ link: String, _ condition: RuleCondition) throws -> Bool {
        let engine = RulesEngine(rules: [Rule(name: "r", conditions: [condition], action: .open(chrome))])
        return engine.evaluate(LinkContext(url: try #require(URL(string: link)))).matchedRule != nil
    }

    @Test("Domain rules look at the real host only", arguments: [
        "https://good.com@evil.com/", "https://good.com:pass@evil.com/", "https://evil.com/good.com", "https://evil.com?good.com",
        "https://evil.com#good.com", "https://good.com.evil.com/", "https://notgood.com/", "https://xn--god-1na.com/"
    ])
    func hostConfusion(link: String) throws {
        #expect(try !opens(link, .domain("*.good.com")))
    }

    @Test("Unicode and punycode spellings of a host are the same host")
    func unicodeHosts() throws {
        #expect(try opens("https://xn--mnchen-3ya.de/", .domain("münchen.de")))
        #expect(try !opens("https://munchen.de/", .domain("münchen.de")))
    }

    @Test("A glob with many stars stays fast on a long link")
    func globIsLinear() throws {
        let link = "https://example.com/" + String(repeating: "a", count: 20_000)
        var opened = true
        let elapsed = try ContinuousClock().measure { opened = try opens(link, .glob("*a*a*a*a*a*b")) }
        #expect(!opened)
        print("⏱ 6-star glob, 20,000-character link: \(elapsed)")
        #expect(elapsed < .seconds(2))
    }

    @Test("Glob semantics", arguments: [
        ("https://*.example.com/*", "https://docs.Example.com/a", true), ("https://example.com/?", "https://example.com/ab", false),
        ("https://example.com/??", "https://example.com/ab", true), ("*", "https://x.y/", true), ("*/a*b*c", "https://x.y/a1b2b3c", true),
        ("*/a.b", "https://x.y/axb", false), ("https://x.y/", "https://x.y/z", false), ("https://x.y/z**", "https://x.y/z", true)
    ])
    func globSemantics(pattern: String, link: String, expected: Bool) throws {
        #expect(try opens(link, .glob(pattern)) == expected)
        let regex = try PatternCompiler.glob(pattern)
        #expect(regex.hasMatch(in: link) == expected)
    }

    @Test("A runaway regular expression gives up instead of freezing")
    func regexDeadline() throws {
        let link = "https://example.com/" + String(repeating: "a", count: 60)
        var opened = true
        let elapsed = try ContinuousClock().measure { opened = try opens(link, .regex("(a+)+!$")) }
        #expect(!opened)
        #expect(elapsed < .seconds(3))
        let rewrite = Rule(name: "rw", conditions: [], action: .rewrite(RewriteSpec(find: "(a+)+!$", replace: "x")))
        let url = try #require(URL(string: link))
        #expect(RulesEngine(rules: [rewrite]).evaluate(LinkContext(url: url)).url == url)
    }

    @Test("Rewrites replace every match and fill in groups")
    func rewriteTemplates() throws {
        let regex = try PatternCompiler.regex("(\\w)-(\\w)")
        #expect(regex.replacingMatches(in: "a-b é c-d", with: "$2$1") == "ba é dc")
        #expect(regex.replacingMatches(in: "none", with: "x") == "none")
    }

    @Test("Launch arguments can't smuggle in other flags or paths")
    func launchArguments() {
        let id = "com.google.Chrome", firefox = "org.mozilla.firefox", page = "https://a.com/"
        for bad in ["--load-extension=/tmp/x", "--proxy-server=evil", "file:///etc/passwd", "javascript:alert(1)", "-P", "https://"] {
            #expect(!LaunchValidator.isAllowed(arguments: [bad, page], bundleID: id))
        }
        for bad in ["../evil", "--headless", "..", "a\nb", "a\\b", ""] {
            #expect(!LaunchValidator.isAllowed(arguments: ["--profile-directory=\(bad)", page], bundleID: id))
            #expect(!LaunchValidator.isAllowed(arguments: ["-P", bad, page], bundleID: firefox))
        }
    }

    @Test("Profile names with punctuation open in that profile")
    func profileNames() {
        for name in ["Sam's work", "Work & Play", "R&D (EU)", "Büro", "a+b@c.com"] {
            let plan = LaunchPlanner.plan(urls: [URL(string: "https://a.com/")!], target: BrowserTarget(bundleID: "org.mozilla.firefox", profile: name))
            #expect(LaunchValidator.isAllowed(arguments: plan.arguments, bundleID: "org.mozilla.firefox"), "\(name)")
        }
    }

    @Test("A .webloc file that points to itself is refused")
    func weblocLoop() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func webloc(_ name: String, _ target: String) throws -> URL {
            let file = folder.appending(path: name)
            try PropertyListSerialization.data(fromPropertyList: ["URL": target], format: .xml, options: 0).write(to: file)
            return file
        }
        let loop = folder.appending(path: "loop.webloc")
        #expect(IncomingLink.normalize(try webloc("loop.webloc", loop.absoluteString)) == nil)
        #expect(IncomingLink.normalize(try webloc("ok.webloc", "https://a.com/x"))?.absoluteString == "https://a.com/x")
        #expect(IncomingLink.normalize(try webloc("js.webloc", "javascript:alert(1)")) == nil)
        #expect(IncomingLink.normalize(folder.appending(path: "missing.webloc")) == nil)
        #expect(IncomingLink.normalize(URL(filePath: "/tmp/a.html")) != nil)
        #expect(IncomingLink.normalize(URL(filePath: "/tmp/a.command")) == nil)
        #expect(IncomingLink.normalize(try #require(URL(string: "ftp://a.com"))) == nil)
    }

    @Test("Rules that couldn't be read are never overwritten")
    func protectedRules() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/rules.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let store = JSONFileStore(url: file)
        let newer = Data(#"{"schemaVersion": 99, "rules": []}"#.utf8)
        try store.write(newer)
        try await RulesWriter(store: store, isProtected: true).write(RulesDocument(rules: []))
        #expect(try store.read() == newer)
        try await RulesWriter(store: store).write(RulesDocument(rules: [.domain("a.com", opensIn: chrome)]))
        #expect(try RulesDocument.decode(try #require(try store.read())).rules.count == 1)
    }

    @Test("Purging tells the caller whether the file must be saved")
    func purgeReportsChanges() {
        let old = HistoryEntry(date: Date(timeIntervalSinceNow: -90_000), url: URL(string: "https://a.com")!, browserBundleID: "x", browserName: "X")
        var buffer = HistoryBuffer(entries: [old])
        let first = buffer.purge(.day)
        let second = buffer.purge(.day)
        #expect(first)
        #expect(!second)
        #expect(buffer.entries.isEmpty)
    }

    @Test("Random links never crash the engine or the cleaner")
    func fuzz() {
        var generator = SystemRandomNumberGenerator()
        let pieces = ["http", "https", "://", "@", ":", "/", "\\", "?", "&", "=", "#", "%", "%2F", "%00", "[::1]", "é", "😀", "..", "google.com/url",
                      "q=", "url=", "https%3A%2F%2F", "99999", "utm_source", "\u{202E}", " "]
        let engine = RulesEngine(rules: [
            Rule(name: "g", conditions: [.glob("*a*?*")], action: .rewrite(RewriteSpec(find: ".(.)", replace: "$1$9"))),
            Rule(name: "d", conditions: [.domain("*.a.com")], action: .open(chrome))
        ])
        for _ in 0..<20_000 {
            let text = (0..<Int.random(in: 1...12, using: &generator)).map { _ in pieces.randomElement(using: &generator)! }.joined()
            guard let url = URL(string: text) else { continue }
            _ = engine.evaluate(LinkContext(url: url), explain: true)
            _ = URLCleaner.clean(url, options: .all)
            _ = LaunchValidator.isAllowed(arguments: [text], bundleID: "com.google.Chrome")
        }
    }
}
