import AppKit
import XCTest

/// End-to-end checks of the real app. Every launch uses `-uiTesting`, which points BrowserPick at a
/// throwaway preferences suite and rules file, so tests never touch the user's configuration.
@MainActor
final class BrowserPickUITests: XCTestCase {
    private let app: XCUIApplication = {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        return app
    }()

    override nonisolated func setUp() {
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        app.terminate()
    }

    private func attachScreenshot(_ name: String, of element: XCUIElement? = nil) {
        let shot = (element ?? app).screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func sidebarItem(_ pane: String, in window: XCUIElement) -> XCUIElement {
        window.outlines.firstMatch.descendants(matching: .any).matching(identifier: "settings.sidebar.\(pane)").firstMatch
    }

    func testLaunchShowsOnboardingAndNavigatesEveryPage() {
        app.launchArguments += ["-forceOnboarding"]
        app.launch()
        let window = app.windows["Welcome to BrowserPick"]
        XCTAssertTrue(window.waitForExistence(timeout: 10), "Onboarding window should appear on first launch")
        attachScreenshot("onboarding-1", of: window)

        // The shared Macloving template: Continue on each page, Done on the last. Bounded.
        var clicks = 0
        while window.buttons["Continue"].exists && clicks < 6 {
            app.activate()
            window.buttons["Continue"].click()
            clicks += 1
            attachScreenshot("onboarding-step-\(clicks)", of: window)
        }
        XCTAssertEqual(clicks, 3, "Onboarding has four pages")
        XCTAssertTrue(window.buttons["Back"].exists, "Later pages offer Back")
        window.buttons["Back"].click()
        XCTAssertTrue(window.buttons["Continue"].waitForExistence(timeout: 2), "Back returns to the previous page")
        window.buttons["Continue"].click()
        window.buttons["Done"].click()
        XCTAssertTrue(window.waitForNonExistence(timeout: 5), "Done closes onboarding")
    }

    func testSettingsPanesRender() {
        // Each pane is opened directly (the same code path as clicking the sidebar) in a fresh launch,
        // which keeps the test deterministic on a Mac that is in use.
        let panes = ["general", "browsers", "rules", "cleaning", "shortcuts", "privacy", "history", "updates"]
        for pane in panes {
            app.launchArguments = ["-uiTesting", "-skipOnboarding", "-showSettings", "-settingsPane", pane]
            app.launch()
            let window = app.windows["settings"]
            XCTAssertTrue(window.waitForExistence(timeout: 10), "Settings opens on \(pane)")
            XCTAssertTrue(sidebarItem(pane, in: window).waitForExistence(timeout: 3), "Sidebar lists \(pane)")
            attachScreenshot("settings-\(pane)", of: window)
            if pane == "general" {
                XCTAssertTrue(window.buttons["general.makeDefault"].exists, "General shows the default-browser button")
                XCTAssertTrue(window.buttons["general.welcome"].exists, "General shows the Welcome Guide button")
                XCTAssertTrue(window.buttons["general.about"].exists, "General opens the shared About window")
            }
            app.terminate()
        }
    }

    func testCreatingARuleThroughTheUI() {
        app.launchArguments += ["-skipOnboarding", "-showSettings", "-settingsPane", "rules", "-testLink", "https://example.com/page"]
        app.launch()
        let window = app.windows["settings"]
        XCTAssertTrue(window.waitForExistence(timeout: 10))

        let add = window.buttons["rules.add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 3))
        add.click()

        let name = window.textFields["rule.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 3), "The inspector shows the new rule")
        name.click()
        name.typeKey("a", modifierFlags: .command)
        name.typeText("Work links\r")

        let list = window.descendants(matching: .any)["rules.list"]
        XCTAssertTrue(list.waitForExistence(timeout: 3))
        XCTAssertTrue(list.staticTexts["Work links"].waitForExistence(timeout: 3), "Renamed rule appears in the list")

        // The tester is pre-filled via -testLink; renaming the rule updates its explanation live.
        XCTAssertTrue(window.textFields.matching(identifier: "rules.tester").firstMatch.waitForExistence(timeout: 3))
        let explanation = NSPredicate(format: "label CONTAINS 'Matches Work links' OR value CONTAINS 'Matches Work links'")
        XCTAssertTrue(window.staticTexts.containing(explanation).firstMatch
            .waitForExistence(timeout: 3), "Test a link explains which rule matches")
        attachScreenshot("rules-created", of: window)
    }

    func testChooserAppearsWhenTheAppReceivesALink() throws {
        app.launchArguments += ["-skipOnboarding"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.wait(for: .runningForeground, timeout: 1))

        // Equivalent to `open -a BrowserPick https://example.com`.
        // Target the instance under test (not an installed copy elsewhere).
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.macloving.browserpick")
        let appURL = try XCTUnwrap(running.last?.bundleURL)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        let opened = expectation(description: "URL handed to BrowserPick")
        NSWorkspace.shared.open([URL(string: "https://example.com/ui-test")!], withApplicationAt: appURL, configuration: configuration) { _, _ in
            opened.fulfill()
        }
        wait(for: [opened], timeout: 10)

        let panel = app.descendants(matching: .any)["chooser.panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "Chooser panel appears")
        XCTAssertTrue(app.staticTexts["example.com"].exists, "Header shows the host")
        XCTAssertTrue(app.descendants(matching: .any)["chooser.tile.0"].exists, "At least one browser tile")
        attachScreenshot("chooser", of: panel)

        panel.typeKey(XCUIKeyboardKey.escape, modifierFlags: [])
        XCTAssertTrue(panel.waitForNonExistence(timeout: 3), "Escape dismisses without opening")
    }
}
