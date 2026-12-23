import Foundation
import Testing
@testable import BrowserPickCore

private func url(_ string: String) -> URL { URL(string: string)! }

@Suite("Browser catalog")
struct CatalogTests {
    @Test("Lookups are case-insensitive and cover the curated list")
    func lookups() {
        #expect(BrowserCatalog.lookup("COM.GOOGLE.CHROME")?.name == "Google Chrome")
        #expect(BrowserCatalog.engine(for: "org.mozilla.firefox") == .gecko)
        #expect(BrowserCatalog.engine(for: "com.apple.Safari") == .webkit)
        #expect(BrowserCatalog.engine(for: "com.unknown") == .other)
        #expect(BrowserCatalog.lookup("com.apple.Safari")?.supportsPrivateWindows == false)
        #expect(BrowserCatalog.lookup("org.torproject.torbrowser")?.alwaysPrivate == true)
        #expect(BrowserCatalog.defaultRank(of: "com.apple.Safari") == 0)
        #expect(BrowserCatalog.defaultRank(of: "com.unknown") == BrowserCatalog.known.count)
        let required = ["com.apple.Safari", "com.google.Chrome", "com.google.Chrome.canary", "org.mozilla.firefox",
                        "org.mozilla.firefoxdeveloperedition", "app.zen-browser.zen", "company.thebrowser.Browser",
                        "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
                        "com.kagi.kagimacOS", "com.duckduckgo.macos.browser", "org.torproject.torbrowser",
                        "com.sigmaos.sigmaos.macos", "com.electron.min", "org.chromium.Chromium",
                        "net.waterfox.waterfox", "io.gitlab.librewolf-community"]
        for id in required { #expect(BrowserCatalog.lookup(id) != nil, "missing \(id)") }
        #expect(Set(BrowserCatalog.known.map(\.bundleID)).count == BrowserCatalog.known.count)
    }
}

@Suite("Launch planning")
struct LaunchPlannerTests {
    let links = [url("https://a.com"), url("https://b.com")]

    @Test("Plain opens use NSWorkspace URLs")
    func plain() {
        let plan = LaunchPlanner.plan(urls: links, target: BrowserTarget(bundleID: "com.google.Chrome"))
        #expect(plan.mode == .openURLs && plan.arguments.isEmpty && plan.urls == links && !plan.isPrivate)
    }

    @Test("Chromium incognito and profile arguments")
    func chromium() {
        let plan = LaunchPlanner.plan(urls: links, target: BrowserTarget(bundleID: "com.google.Chrome", profile: "Profile 1", privateWindow: true))
        #expect(plan.mode == .launchWithArguments)
        #expect(plan.arguments == ["--profile-directory=Profile 1", "--incognito", "https://a.com", "https://b.com"])
        #expect(plan.isPrivate && !plan.privateUnsupported)
        let edge = LaunchPlanner.plan(urls: [links[0]], target: BrowserTarget(bundleID: "com.microsoft.edgemac", privateWindow: true))
        #expect(edge.arguments == ["--inprivate", "https://a.com"])
        let brave = LaunchPlanner.plan(urls: [links[0]], target: BrowserTarget(bundleID: "com.brave.Browser", privateWindow: true))
        #expect(brave.arguments == ["--incognito", "https://a.com"])
        let profileOnly = LaunchPlanner.plan(urls: [links[0]], target: BrowserTarget(bundleID: "com.google.Chrome", profile: "Default"))
        #expect(profileOnly.arguments == ["--profile-directory=Default", "https://a.com"] && !profileOnly.isPrivate)
    }

    @Test("Gecko private windows and profiles")
    func gecko() {
        let plan = LaunchPlanner.plan(urls: links, target: BrowserTarget(bundleID: "org.mozilla.firefox", privateWindow: true))
        #expect(plan.arguments == ["--private-window", "https://a.com", "--private-window", "https://b.com"])
        let profile = LaunchPlanner.plan(urls: [links[0]], target: BrowserTarget(bundleID: "org.mozilla.firefox", profile: "work"))
        #expect(profile.arguments == ["-P", "work", "https://a.com"])
        let both = LaunchPlanner.plan(urls: [links[0]], target: BrowserTarget(bundleID: "app.zen-browser.zen", profile: "w", privateWindow: true))
        #expect(both.arguments == ["-P", "w", "--private-window", "https://a.com"])
    }

    @Test("Unsupported private windows degrade to a normal open and say so")
    func unsupported() {
        let safari = LaunchPlanner.plan(urls: links, target: BrowserTarget(bundleID: "com.apple.Safari", privateWindow: true))
        #expect(safari.mode == .openURLs && safari.privateUnsupported && !safari.isPrivate)
        let unknown = LaunchPlanner.plan(urls: links, target: BrowserTarget(bundleID: "com.unknown", privateWindow: true))
        #expect(unknown.privateUnsupported)
        let arcProfile = LaunchPlanner.plan(urls: links, target: BrowserTarget(bundleID: "company.thebrowser.Browser", profile: "P"))
        #expect(arcProfile.mode == .openURLs && !arcProfile.privateUnsupported)
        let tor = LaunchPlanner.plan(urls: links, target: BrowserTarget(bundleID: "org.torproject.torbrowser", privateWindow: true))
        #expect(tor.mode == .openURLs && tor.isPrivate && !tor.privateUnsupported)
        let emptyProfile = LaunchPlanner.plan(urls: links, target: BrowserTarget(bundleID: "com.google.Chrome", profile: ""))
        #expect(emptyProfile.mode == .openURLs)
    }
}

@Suite("Launcher helper validation")
struct LaunchValidatorTests {
    @Test("Planner output is always accepted")
    func plannerOutputAllowed() {
        let urls = [url("https://a.com"), url("http://b.com/x?y=1")]
        let targets = [
            BrowserTarget(bundleID: "com.google.Chrome", profile: "Profile 1", privateWindow: true),
            BrowserTarget(bundleID: "com.microsoft.edgemac", privateWindow: true),
            BrowserTarget(bundleID: "org.mozilla.firefox", profile: "work", privateWindow: true),
            BrowserTarget(bundleID: "com.operasoftware.Opera", privateWindow: true)
        ]
        for target in targets {
            let plan = LaunchPlanner.plan(urls: urls, target: target)
            #expect(LaunchValidator.isAllowed(arguments: plan.arguments, bundleID: target.bundleID), "\(target.bundleID)")
        }
    }

    @Test("Anything else is rejected")
    func rejects() {
        let chrome = "com.google.Chrome"
        #expect(!LaunchValidator.isAllowed(arguments: [], bundleID: chrome))
        #expect(!LaunchValidator.isAllowed(arguments: ["--incognito"], bundleID: chrome), "needs a URL")
        #expect(!LaunchValidator.isAllowed(arguments: ["https://a.com"], bundleID: "com.evil.app"), "unknown app")
        #expect(!LaunchValidator.isAllowed(arguments: ["--remote-debugging-port=9222", "https://a.com"], bundleID: chrome))
        #expect(!LaunchValidator.isAllowed(arguments: ["--private-window", "https://a.com"], bundleID: chrome), "wrong engine flag")
        #expect(!LaunchValidator.isAllowed(arguments: ["file:///etc/passwd"], bundleID: chrome))
        #expect(!LaunchValidator.isAllowed(arguments: ["javascript:alert(1)"], bundleID: chrome))
        #expect(!LaunchValidator.isAllowed(arguments: ["--profile-directory=../../x", "https://a.com"], bundleID: chrome))
        #expect(!LaunchValidator.isAllowed(arguments: ["--profile-directory=", "https://a.com"], bundleID: chrome))
        #expect(!LaunchValidator.isAllowed(arguments: ["-P"], bundleID: "org.mozilla.firefox"))
        #expect(!LaunchValidator.isAllowed(arguments: ["-P", "--foo", "https://a.com"], bundleID: "org.mozilla.firefox"))
        #expect(!LaunchValidator.isAllowed(arguments: ["--profile-directory=Default", "https://a.com"], bundleID: "company.thebrowser.Browser"))
        #expect(!LaunchValidator.isAllowed(arguments: ["https://"], bundleID: chrome))
    }
}

@Suite("Profile parsing")
struct ProfileTests {
    @Test("Chromium Local State")
    func chromium() throws {
        let json = """
        {"profile":{"last_used":"Profile 1","profiles_order":["Profile 1","Default"],"info_cache":{
          "Default":{"name":"Personal","default_avatar_fill_color":-14737376},
          "Profile 1":{"name":"Work","profile_highlight_color":-13421773},
          "Profile 7":{"name":"","gaia_name":"Guest Person"},
          "Broken":"nope"}}}
        """
        let profiles = ChromiumProfiles.parse(Data(json.utf8))
        #expect(profiles.map(\.id) == ["Profile 1", "Default", "Profile 7"])
        #expect(profiles[0].name == "Work" && profiles[0].isDefault)
        #expect(profiles[0].colorHex == "#333333")
        #expect(profiles[1].colorHex == "#1F2020")
        #expect(profiles[2].name == "Guest Person")
        #expect(ChromiumProfiles.parse(Data("[]".utf8)).isEmpty)
        let unorderedJSON = #"{"profile":{"info_cache":{"Profile 2":{"name":"B"},"Default":{"name":"A"},"Profile 10":{"name":"C"}}}}"#
        let unordered = ChromiumProfiles.parse(Data(unorderedJSON.utf8))
        #expect(unordered.map(\.id) == ["Default", "Profile 2", "Profile 10"])
        #expect(unordered[0].isDefault)
    }

    @Test("Firefox profiles.ini")
    func firefox() {
        let ini = """
        [Install4F96D1932A9F858E]
        Default=Profiles/abc.work

        [Profile1]
        Name=default-release
        IsRelative=1
        Path=Profiles/xyz.default-release

        [Profile0]
        Name=work
        Path=Profiles/abc.work
        ; comment
        [Profile2]
        Name=old
        Default=1
        [General]
        StartWithLastProfile=1
        """
        let profiles = FirefoxProfiles.parse(ini)
        #expect(profiles.map(\.name) == ["default-release", "work", "old"])
        #expect(profiles.map(\.isDefault) == [false, true, true])
        #expect(FirefoxProfiles.parse("garbage=1\n[Profile0]\nPath=x").isEmpty)
    }
}

@Suite("Rules storage")
struct StorageTests {
    let rules = [
        Rule.domain("*.example.com", opensIn: BrowserTarget(bundleID: "com.google.Chrome", profile: "Profile 1", profileName: "Work")),
        Rule(name: "t", conditions: [.time(.workHours), .sourceApp("com.tinyspeck.slackmacgap", name: "Slack")],
             action: .rewrite(RewriteSpec(find: "a", replace: "b")))
    ]

    @Test("Document round-trips")
    func roundTrip() throws {
        let data = try RulesDocument(rules: rules).encoded()
        let decoded = try RulesDocument.decode(data)
        #expect(decoded.rules == rules)
        #expect(decoded.schemaVersion == RulesDocument.currentSchemaVersion)
    }

    @Test("Schema 0 (bare array) migrates")
    func migrateBareArray() throws {
        let data = try JSONEncoder().encode(rules)
        let decoded = try RulesDocument.decode(data)
        #expect(decoded.rules == rules && decoded.schemaVersion == 1)
    }

    @Test("Newer schemas and garbage are rejected")
    func rejects() throws {
        #expect(throws: RulesDocument.LoadError.newerSchema(99)) {
            try RulesDocument.decode(Data(#"{"schemaVersion":99,"rules":[]}"#.utf8))
        }
        #expect(throws: RulesDocument.LoadError.unreadable) { try RulesDocument.decode(Data("nope".utf8)) }
        #expect(throws: RulesDocument.LoadError.unreadable) { try RulesDocument.decode(Data(#"{"schemaVersion":1,"rules":5}"#.utf8)) }
    }

    @Test("Export/import round-trip and merge")
    func exportImport() throws {
        let export = RulesExport(rules: rules, exportedAt: Date(timeIntervalSince1970: 1_800_000_000))
        let data = try export.encoded()
        let imported = try RulesExport.decode(data)
        #expect(imported.rules == rules && imported.format == RulesExport.formatIdentifier)
        #expect(imported.exportedAt == export.exportedAt)

        let raw = try RulesDocument(rules: rules).encoded()
        #expect(try RulesExport.decode(raw).rules == rules)

        let merged = RulesExport.merge(rules, into: rules)
        #expect(merged.count == 4 && Set(merged.map(\.id)).count == 4)

        var foreign = export
        foreign.format = "something.else"
        #expect(throws: RulesDocument.LoadError.wrongFormat) { try RulesExport.decode(try foreign.encoded()) }
        var future = export
        future.schemaVersion = 42
        #expect(throws: RulesDocument.LoadError.newerSchema(42)) { try RulesExport.decode(try future.encoded()) }
    }

    @Test("Hand-written .browserpickrules files decode (optional fields omitted)")
    func handWrittenExport() throws {
        let json = """
        {"format":"com.macloving.browserpick.rules","schemaVersion":1,"exportedAt":"2026-10-08T00:00:00Z","rules":[
          {"id":"6F0C2B9E-1D3A-4C55-9E7B-0A1B2C3D4E5F","name":"Asana links → Edge","isEnabled":true,"origin":"user",
           "conditions":[{"kind":"domain","value":"*.asana.com","includeRoot":true}],
           "action":{"kind":"openBrowser","target":{"bundleID":"com.microsoft.edgemac","privateWindow":false}}},
          {"id":"7A1D3C0F-2E4B-4D66-8F8C-1B2C3D4E5F60","name":"From Slack: always ask","isEnabled":true,"origin":"user",
           "conditions":[{"kind":"sourceApp","value":"com.tinyspeck.slackmacgap","label":"Slack"}],
           "action":{"kind":"showChooser"}}]}
        """
        let rules = try RulesExport.decode(Data(json.utf8)).rules
        #expect(rules.count == 2)
        let engine = RulesEngine(rules: rules)
        let asana = engine.evaluate(LinkContext(url: url("https://app.asana.com/0/1"), sourceBundleID: "com.tinyspeck.slackmacgap"))
        #expect(asana.action?.target?.bundleID == "com.microsoft.edgemac", "Asana links win over the Slack rule")
        let other = engine.evaluate(LinkContext(url: url("https://github.com"), sourceBundleID: "com.tinyspeck.slackmacgap"))
        #expect(other.action?.kind == .showChooser)
    }

    @Test("Atomic JSON file store")
    func fileStore() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "bp-\(UUID().uuidString)")
        let store = JSONFileStore(url: dir.appending(path: "nested/rules.json"))
        #expect(try store.read() == nil)
        try store.write(Data("x".utf8))
        #expect(try store.read() == Data("x".utf8))
        try store.delete()
        try store.delete()
        #expect(try store.read() == nil)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test("Templates produce disabled domain rules until a browser is chosen")
    func templates() {
        for template in RuleTemplate.all {
            let rules = template.makeRules()
            #expect(rules.count == template.domains.count)
            #expect(rules.allSatisfy { !$0.isEnabled && $0.origin == .template })
        }
        let target = BrowserTarget(bundleID: "com.apple.Safari")
        let ready = RuleTemplate.all[3].makeRules(target: target)
        #expect(ready.allSatisfy { $0.isEnabled && $0.action.target == target })
    }
}

@Suite("Settings migration")
struct SettingsMigrationTests {
    @Test("Fresh installs start at the current version")
    func fresh() {
        let store = MemoryKeyValueStore()
        #expect(SettingsMigrator.migrate(store).isEmpty)
        #expect(store.object(forKey: SettingsMigrator.versionKey) as? Int == SettingsMigrator.currentVersion)
    }

    @Test("v0 → v2 converts legacy keys")
    func legacy() {
        let store = MemoryKeyValueStore(["askEveryTime": true, "autoDismiss": 20])
        #expect(SettingsMigrator.migrate(store) == [1, 2])
        #expect(store.object(forKey: "routingMode") as? String == RoutingMode.askAlways.rawValue)
        #expect(store.object(forKey: "askEveryTime") == nil)
        #expect(store.object(forKey: "autoDismissEnabled") as? Bool == true)
        #expect(store.object(forKey: "autoDismissSeconds") as? Int == 15)
        #expect(SettingsMigrator.migrate(store).isEmpty)
    }

    @Test("v1 → v2 only")
    func partial() {
        let store = MemoryKeyValueStore([SettingsMigrator.versionKey: 1, "autoDismiss": 0])
        #expect(SettingsMigrator.migrate(store) == [2])
        #expect(store.object(forKey: "autoDismissEnabled") as? Bool == false)
        #expect(store.object(forKey: "autoDismissSeconds") as? Int == 8)
        let rules = MemoryKeyValueStore(["askEveryTime": false])
        SettingsMigrator.migrate(rules)
        #expect(rules.values["routingMode"] as? String == RoutingMode.useRules.rawValue)
    }
}

@Suite("History")
struct HistoryTests {
    func entry(_ host: String, _ date: Date = Date(), browser: String = "Safari", source: String? = nil) -> HistoryEntry {
        HistoryEntry(date: date, url: url("https://\(host)/x"), browserBundleID: "id", browserName: browser, sourceName: source)
    }

    @Test("Ring buffer keeps newest entries up to capacity")
    func capacity() {
        var buffer = HistoryBuffer(capacity: 3)
        for index in 0..<5 { buffer.append(entry("h\(index).com")) }
        #expect(buffer.entries.map(\.host) == ["h4.com", "h3.com", "h2.com"])
        #expect(buffer.recent(2).count == 2)
        #expect(HistoryBuffer(entries: buffer.entries, capacity: 0).entries.count == 1)
        buffer.removeAll()
        #expect(buffer.entries.isEmpty)
    }

    @Test("Purge and search")
    func purgeAndSearch() {
        let now = Date()
        var buffer = HistoryBuffer()
        buffer.append(entry("old.com", now.addingTimeInterval(-10 * 86_400)))
        buffer.append(entry("week.com", now.addingTimeInterval(-3 * 86_400), browser: "Chrome"))
        buffer.append(entry("new.com", now, source: "Slack"))
        #expect(buffer.search("").count == 3)
        #expect(buffer.search("chrome").map(\.host) == ["week.com"])
        #expect(buffer.search("slack").map(\.host) == ["new.com"])
        #expect(buffer.search("OLD").map(\.host) == ["old.com"])
        buffer.purge(.forever, now: now)
        #expect(buffer.entries.count == 3)
        buffer.purge(.week, now: now)
        #expect(buffer.entries.count == 2)
        buffer.purge(.day, now: now)
        #expect(buffer.entries.map(\.host) == ["new.com"])
        #expect(HistoryRetention.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(HistoryRetention.month.interval == TimeInterval(30 * 86_400))
    }
}
