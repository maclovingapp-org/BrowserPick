import AppKit
import MaclovingOnboarding
import SwiftUI

/// Creates the Settings and Onboarding windows lazily and tears them down when closed (§8),
/// so an idle BrowserPick holds no window hierarchies except the pre-warmed chooser.
final class WindowManager: NSObject, NSWindowDelegate {
    private unowned let app: AppModel
    private var settingsWindow: NSWindow?
    let settingsNavigation = SettingsNavigation()

    init(app: AppModel) {
        self.app = app
    }

    var isOnboardingVisible: Bool { MaclovingOnboarding.isShowing }

    func showSettings(_ pane: SettingsPane? = nil) {
        if let pane { settingsNavigation.selection = pane }
        if settingsWindow == nil {
            let controller = NSHostingController(rootView: SettingsView(app: app, navigation: settingsNavigation))
            controller.sceneBridgingOptions = [.toolbars, .title]
            let window = NSWindow(contentViewController: controller)
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.toolbarStyle = .unified
            window.title = String(localized: "BrowserPick Settings")
            window.identifier = NSUserInterfaceItemIdentifier("settings")
            window.contentMinSize = NSSize(width: 780, height: 540)
            window.setContentSize(NSSize(width: 860, height: 600))
            window.isReleasedWhenClosed = false
            window.delegate = self
            if AppModel.isUITesting {
                window.center()
            } else {
                window.setFrameAutosaveName("BrowserPickSettings")
                if !window.setFrameUsingName("BrowserPickSettings") { window.center() }
            }
            settingsWindow = window
        }
        present(settingsWindow)
        app.defaultBrowser.refresh()
        app.loginItem.refresh()
        app.profiles.reloadAll()
    }

    /// The first-run guide, drawn by the shared Macloving onboarding template.
    func showOnboarding() {
        BrowserPickOnboarding.show(app: app)
    }

    private func present(_ window: NSWindow?) {
        guard let window else { return }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        // Tear down the SwiftUI hierarchy once the close animation has finished.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                if window === self?.settingsWindow {
                    self?.settingsWindow?.contentViewController = nil
                    self?.settingsWindow = nil
                }
                self?.app.statusItem.applyActivationPolicy()
            }
        }
    }
}
