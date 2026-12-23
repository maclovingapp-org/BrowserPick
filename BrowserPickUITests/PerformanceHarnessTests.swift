import AppKit
import XCTest

/// Drives the *installed* Release build (/Applications/BrowserPick.app) to collect latency samples.
/// Skipped unless `BP_PERF=1`. Prints `BPPERF` lines; BrowserPick's own `perf` log lines give the
/// in-app timings (see docs/ARCHITECTURE.md › Performance).
@MainActor
final class PerformanceHarnessTests: XCTestCase {
    private let app = XCUIApplication(url: URL(filePath: "/Applications/BrowserPick.app"))
    private let installed = URL(filePath: "/Applications/BrowserPick.app")

    override func setUp() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BP_PERF"] == "1", "Set BP_PERF=1")
        continueAfterFailure = true
    }

    private var panel: XCUIElement { app.descendants(matching: .any)["chooser.panel"] }

    private func send(_ link: String) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        let done = expectation(description: "sent")
        print(String(format: "BPPERF sent %.3f %@", Date().timeIntervalSince1970, link))
        NSWorkspace.shared.open([URL(string: link)!], withApplicationAt: installed, configuration: configuration) { _, _ in done.fulfill() }
        wait(for: [done], timeout: 10)
    }

    func testColdThenResidentLatency() {
        // Cold: BrowserPick not running; the link launches it.
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: "com.macloving.browserpick") {
            app.forceTerminate()
        }
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        send("https://example.com/?perf=cold")
        XCTAssertTrue(panel.waitForExistence(timeout: 10))
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        panel.typeKey(XCUIKeyboardKey.escape, modifierFlags: [])
        _ = panel.waitForNonExistence(timeout: 3)
        // Let launch settle before resident samples.
        RunLoop.current.run(until: Date().addingTimeInterval(3))

        for index in 1...10 {
            send("https://example.com/?perf=resident\(index)")
            XCTAssertTrue(panel.waitForExistence(timeout: 5))
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
            panel.typeKey(XCUIKeyboardKey.escape, modifierFlags: [])
            _ = panel.waitForNonExistence(timeout: 3)
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        }

        // Choice → hand-off: pick the first browser with the keyboard.
        send("https://example.com/?perf=choice")
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        panel.typeKey("1", modifierFlags: [])
        _ = panel.waitForNonExistence(timeout: 3)
    }
}
