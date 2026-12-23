import MaclovingOnboarding
import SwiftUI

/// BrowserPick's first-run onboarding, built on the shared Macloving template. The kit draws the window, the
/// app's real icon, type, light and dark mode, VoiceOver and the keyboard; this file supplies only the pages.
@MainActor
enum BrowserPickOnboarding {
    @OnboardingBuilder
    static func pages(app: AppModel) -> [OnboardingPage] {
        OnboardingPage.welcome(
            title: MaclovingOnboarding.welcomeTitle,
            message: "Pick the browser for every link you click.",
            items: [
                OnboardingItem(symbol: "list.bullet.rectangle", title: "Rules for sites and apps",
                               detail: "Send GitHub to Chrome, or links from Slack to Edge."),
                OnboardingItem(symbol: "wand.and.sparkles", title: "Cleaner links", detail: "Tracking parameters are removed before a link opens.")
            ]
        ) {
            PickerPreview(browsers: Array(app.browsers.visible.prefix(4)))
        }
        OnboardingPage.custom(
            id: "default",
            title: "Make BrowserPick your default browser",
            message: "Links you click in other apps then come to BrowserPick first.",
            symbol: OnboardingSymbol("arrow.triangle.branch", tint: .blue)
        ) {
            DefaultBrowserStep(app: app)
        }
        OnboardingPage.choices(
            title: "A few choices",
            message: "You can change these later in Settings.",
            toggles: [
                OnboardingToggle("Open at login", detail: "So the picker is ready for your first link.", isOn: Binding(
                    get: { app.loginItem.isEnabled || app.loginItem.needsApproval },
                    set: { app.loginItem.setEnabled($0) }
                )),
                OnboardingToggle("Show in the menu bar", detail: "Rules, recent links, Pause and Settings live there.", isOn: Binding(
                    get: { app.settings.showMenuBarIcon },
                    set: { app.settings.showMenuBarIcon = $0 }
                )),
                OnboardingToggle("Check for updates automatically", detail: "The only network request BrowserPick makes.", isOn: Binding(
                    get: { app.updater.automaticallyChecks },
                    set: { app.updater.automaticallyChecks = $0 }
                ))
            ]
        )
        OnboardingPage.done(
            title: "You’re ready",
            message: "Click any link to see the picker.",
            items: [
                OnboardingItem(symbol: "option", title: "Hold \(app.settings.overrideModifier.title) to always see it",
                               detail: "Even when a rule would choose for you."),
                OnboardingItem(symbol: "questionmark.circle", title: "Press ? in the picker", detail: "It lists every shortcut."),
                OnboardingItem(symbol: "menubar.rectangle", title: "BrowserPick is in the menu bar",
                               detail: "Reopen this guide from Help › \(MaclovingOnboarding.welcomeTitle).")
            ],
            finishTitle: "Done"
        )
    }

    /// Shows the onboarding now (first run, Help menu, Settings › General).
    static func show(app: AppModel) {
        MaclovingOnboarding.show(pages: { pages(app: app) }, onFinish: { _ in
            app.settings.onboardingVersion = AppSettings.currentOnboardingVersion
            app.statusItem.applyActivationPolicy()
        })
    }
}

/// A small, real piece of the picker: the person's own browsers with their number keys, the first one selected.
private struct PickerPreview: View {
    let browsers: [Browser]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(browsers.enumerated()), id: \.element.id) { index, browser in
                VStack(spacing: 4) {
                    Image(nsImage: browser.icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 30, height: 30)
                    Text(browser.tileName)
                        .font(.caption)
                        .foregroundStyle(index == 0 ? .primary : .secondary)
                        .lineLimit(1)
                }
                .frame(width: 66)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(index == 0 ? Color.accentColor.opacity(0.14) : .clear))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(index == 0 ? Color.accentColor.opacity(0.6) : .clear, lineWidth: 1.5)
                )
                .overlay(alignment: .topTrailing) { Keycap(text: "\(index + 1)").padding(4) }
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.background.secondary))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("The picker shows your browsers, each with a number key")
    }
}

/// Live default-browser status with the button that asks macOS to switch.
struct DefaultBrowserStep: View {
    let app: AppModel

    #if DEBUG
    /// Lets the screenshot review show both states on a Mac where BrowserPick is already the default.
    nonisolated(unsafe) static var forcedState: Bool?
    private var isDefault: Bool { Self.forcedState ?? app.defaultBrowser.isDefault }
    #else
    private var isDefault: Bool { app.defaultBrowser.isDefault }
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                DefaultStatusBadge(isDefault: isDefault)
                Spacer()
                Button("Make Default") {
                    Task { await app.defaultBrowser.makeDefault() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isDefault || app.defaultBrowser.isChanging)
            }
            Text(isDefault
                 ? "Done. You can switch back any time in System Settings › Desktop & Dock."
                 : "macOS asks you to confirm. Click Use “BrowserPick”.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { app.defaultBrowser.refresh() }
    }
}

#if DEBUG
// MARK: - Screenshot review (Debug builds only)

extension BrowserPickOnboarding {
    /// `-snapshotOnboarding <dir>`: renders every page in light and dark to PNGs for the owner's review. Each
    /// window sits below the desktop picture, never becomes key and never activates the app, so nothing appears
    /// on screen and the person's focus is untouched. Controls are told they're in the key window so buttons
    /// draw in their real colours.
    static func writeSnapshots(app: AppModel, to directory: URL) throws -> [URL] {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let pages = pages(app: app)
        var written: [URL] = []
        var shots: [(index: Int, suffix: String, forced: Bool)] = pages.indices.map { ($0, "", false) }
        if let index = pages.firstIndex(where: { $0.id == "default" }) { shots.append((index, "-done", true)) }
        for shot in shots {
            let index = shot.index, page = pages[index]
            DefaultBrowserStep.forcedState = shot.forced
            for (label, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let flow = OnboardingFlow(pages: pages, startAt: index)
                let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500),
                                      styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
                window.standardWindowButton(.miniaturizeButton)?.isHidden = true
                window.standardWindowButton(.zoomButton)?.isHidden = true
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: appearance)
                window.contentView = NSHostingView(rootView: MaclovingOnboardingView(flow: flow).environment(\.controlActiveState, .key))
                window.ignoresMouseEvents = true
                window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
                if let visible = NSScreen.main?.visibleFrame { window.setFrameOrigin(NSPoint(x: visible.minX + 40, y: visible.minY + 40)) }
                window.orderFrontRegardless()
                RunLoop.main.run(until: Date().addingTimeInterval(1.6))
                guard let frameView = window.contentView?.superview else { continue }
                frameView.layoutSubtreeIfNeeded()
                guard let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { continue }
                frameView.cacheDisplay(in: frameView.bounds, to: rep)
                let url = directory.appendingPathComponent(String(format: "%02d-%@%@-%@.png", index + 1, page.id, shot.suffix, label))
                try rep.representation(using: .png, properties: [:])?.write(to: url)
                written.append(url)
                window.orderOut(nil)
            }
        }
        DefaultBrowserStep.forcedState = nil
        return written
    }
}
#endif
