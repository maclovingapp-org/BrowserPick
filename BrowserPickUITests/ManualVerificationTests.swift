import AppKit
import XCTest

/// End-to-end checks that open real browser windows. Skipped unless `BP_MANUAL=1`
/// (run with `TEST_RUNNER_BP_MANUAL=1 xcodebuild … -only-testing:BrowserPickUITests/ManualVerificationTests test`).
@MainActor
final class ManualVerificationTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BP_MANUAL"] == "1", "Opens real browsers; set BP_MANUAL=1")
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        app.terminate()
    }

    private func launch(_ extra: [String] = []) {
        app.launchArguments = ["-uiTesting", "-skipOnboarding"] + extra
        app.launch()
    }

    /// Hands a link to the BrowserPick instance under test, like clicking it in another app.
    private func send(_ link: String) throws {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.macloving.browserpick")
        let appURL = try XCTUnwrap(running.last?.bundleURL)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        let done = expectation(description: "sent")
        NSWorkspace.shared.open([try XCTUnwrap(URL(string: link))], withApplicationAt: appURL, configuration: configuration) { _, _ in
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
    }

    private var panel: XCUIElement { app.descendants(matching: .any)["chooser.panel"] }

    private func tile(named name: String) -> XCUIElement {
        panel.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    private func waitForFrontmost(_ bundleID: String, timeout: TimeInterval = 8) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return false
    }

    private func attachScreen(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testPickingEachBrowserOpensIt() throws {
        launch()
        for (name, bundleID) in [("Safari", "com.apple.Safari"), ("Google Chrome", "com.google.Chrome")] {
            try send("https://example.com/?browserpick=\(bundleID)")
            XCTAssertTrue(panel.waitForExistence(timeout: 5), "Chooser appears")
            let button = tile(named: name)
            XCTAssertTrue(button.waitForExistence(timeout: 3), "\(name) tile exists")
            button.click()
            XCTAssertTrue(panel.waitForNonExistence(timeout: 3), "Chooser closes after picking")
            XCTAssertTrue(waitForFrontmost(bundleID), "\(name) comes to the front with the link")
            attachScreen("opened-\(name)")
        }
    }

    func testChromeIncognitoWindow() throws {
        launch()
        try send("https://example.com/?browserpick=incognito")
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        let chrome = tile(named: "Google Chrome")
        XCTAssertTrue(chrome.waitForExistence(timeout: 3))
        XCUIElement.perform(withKeyModifiers: .option) { chrome.click() }
        let incognito = panel.buttons.matching(NSPredicate(format: "label CONTAINS 'Incognito Window'")).firstMatch
        XCTAssertTrue(incognito.waitForExistence(timeout: 3), "⌥-click reveals the Incognito action")
        incognito.click()
        XCTAssertTrue(waitForFrontmost("com.google.Chrome"), "Chrome opens")
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        attachScreen("chrome-incognito")
    }

    func testRuleRoutesSilentlyAndOptionForcesChooser() throws {
        launch(["-seedRuleDomain", "example.org", "-seedRuleBrowser", "com.apple.Safari"])
        try send("https://www.example.org/?browserpick=rule")
        XCTAssertFalse(panel.waitForExistence(timeout: 2), "A matching rule opens silently — no chooser")
        XCTAssertTrue(waitForFrontmost("com.apple.Safari"), "The rule's browser opens")

        // Holding ⌥ while the link arrives always shows the chooser.
        XCUIElement.perform(withKeyModifiers: .option) {
            try? self.send("https://example.org/?browserpick=option")
            _ = self.panel.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(panel.exists, "⌥ overrides the rule and shows the chooser")
        attachScreen("option-override")
        panel.typeKey(XCUIKeyboardKey.escape, modifierFlags: [])
    }

    func testRuleForUninstalledBrowserFallsBackToChooser() throws {
        launch(["-seedRuleDomain", "example.net", "-seedRuleBrowser", "com.example.not-installed"])
        try send("https://example.net/?browserpick=missing")
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "Chooser appears instead of failing")
        let notice = panel.staticTexts.matching(NSPredicate(format: "label CONTAINS 'isn' OR value CONTAINS 'isn'")).firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 2), "The chooser explains the browser is missing")
        attachScreen("missing-browser")
        panel.typeKey(XCUIKeyboardKey.escape, modifierFlags: [])
    }

    func testRememberChoiceCreatesARuleUsedByTheNextLink() throws {
        launch()
        try send("https://www.iana.org/?browserpick=remember")
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        panel.typeKey(XCUIKeyboardKey.space, modifierFlags: [])          // open "Remember this choice"
        panel.typeKey(XCUIKeyboardKey.downArrow, modifierFlags: [])      // "Always for iana.org"
        attachScreen("remember-selected")
        let safariIndex = try XCTUnwrap((0..<9).first { index in
            panel.descendants(matching: .any)["chooser.tile.\(index)"].label == "Safari"
        })
        panel.typeKey("\(safariIndex + 1)", modifierFlags: [])
        XCTAssertTrue(panel.waitForNonExistence(timeout: 3))
        XCTAssertTrue(waitForFrontmost("com.apple.Safari"))

        try send("https://iana.org/help?browserpick=remembered")
        let reappeared = panel.waitForExistence(timeout: 2)
        if reappeared { attachScreen("remember-second-link") }
        XCTAssertFalse(reappeared, "The remembered domain now routes silently")
        XCTAssertTrue(waitForFrontmost("com.apple.Safari"))
    }
}
