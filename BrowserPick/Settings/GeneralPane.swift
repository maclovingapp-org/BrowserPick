import BrowserPickCore
import MaclovingKit
import SwiftUI

struct GeneralPane: View {
    let app: AppModel
    @State private var restoreFailed = false
    @State private var confirmUninstall = false

    var body: some View {
        @Bindable var settings = app.settings
        Form {
            Section("Default browser") {
                HStack {
                    DefaultStatusBadge(isDefault: app.defaultBrowser.isDefault)
                    Spacer()
                    Button("Make BrowserPick the Default") {
                        Task { await app.defaultBrowser.makeDefault() }
                    }
                    .buttonStyle(.adaptiveGlassProminent)
                    .disabled(app.defaultBrowser.isDefault || app.defaultBrowser.isChanging)
                    .help("macOS will ask you to confirm — click “Use BrowserPick”.")
                    .accessibilityIdentifier("general.makeDefault")
                }
                if !app.defaultBrowser.isDefault {
                    Text("macOS will show a confirmation. Click **Use “BrowserPick”**.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if let previous = app.settings.previousDefaultBrowserID, app.defaultBrowser.isDefault {
                    HStack {
                        Text("Before BrowserPick: \(app.browsers.name(for: previous))")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Restore Previous Default") {
                            Task { restoreFailed = !(await app.defaultBrowser.restorePreviousDefault()) }
                        }
                        .help("Hand web links back to \(app.browsers.name(for: previous))")
                    }
                }
            }

            Section("Routing") {
                Picker("Mode", selection: Binding(
                    get: { app.settings.effectiveMode },
                    set: { mode in
                        if mode == .paused { app.router.pause(for: nil) } else {
                            app.router.resume()
                            app.settings.routingMode = mode
                        }
                    }
                )) {
                    ForEach(RoutingMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .help("Ask every time ignores rules; Pause sends every link to the fallback browser.")

                Picker("When no rule matches", selection: $settings.fallbackBehavior) {
                    ForEach(FallbackBehavior.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .help("What BrowserPick does with a link no rule matches")

                BrowserPicker(title: "Fallback browser", browsers: app.browsers.visible, selection: $settings.fallbackBrowserID)
                    .help("Used by Return in the chooser, by Pause, and when no rule matches (if set to open)")

                Picker("Always show the chooser while holding", selection: $settings.overrideModifier) {
                    ForEach(OverrideModifier.allCases) { Text($0.title).tag($0) }
                }
                .help("Hold this key while clicking a link to pick a browser even when a rule matches")
            }

            Section("Chooser") {
                Picker("Position", selection: $settings.chooserPosition) {
                    ForEach(ChooserPosition.allCases) { Text($0.title).tag($0) }
                }
                .help("Where the chooser appears")
                Toggle("Open in the fallback browser automatically", isOn: $settings.autoDismissEnabled)
                    .help("Counts down while the chooser is open; pauses while the pointer is over it")
                if settings.autoDismissEnabled {
                    Stepper(value: $settings.autoDismissSeconds, in: 3...15) {
                        Text("After \(settings.autoDismissSeconds) seconds").monospacedDigit()
                    }
                    .help("Seconds before the link opens in the fallback browser")
                }
            }

            Section {
                Toggle("Launch at login", isOn: Binding(
                    get: { app.loginItem.isEnabled || app.loginItem.needsApproval },
                    set: { app.loginItem.setEnabled($0) }
                ))
                .help("Keeps BrowserPick ready before you click your first link")
                if app.loginItem.needsApproval {
                    HStack {
                        Text("Waiting for approval in Login Items.").foregroundStyle(.orange)
                        Spacer()
                        Button("Open Login Items") { app.loginItem.openLoginItemsSettings() }
                    }
                    .font(.callout)
                }
                if let error = app.loginItem.lastError {
                    Text(error).font(.callout).foregroundStyle(.red)
                }
                Toggle("Show BrowserPick in the Dock", isOn: $settings.showDockIcon)
                    .help("BrowserPick normally lives only in the menu bar")
                Toggle("Show menu bar icon", isOn: $settings.showMenuBarIcon)
                    .help("When hidden, open BrowserPick from Applications to reach Settings")
                if !settings.showMenuBarIcon {
                    Text("To get back here, open BrowserPick from the Applications folder, or hold \(settings.overrideModifier.title) while clicking any link.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Toggle("Open local HTML files with BrowserPick", isOn: Binding(
                    get: { settings.handleHTMLFiles },
                    set: { enabled in
                        settings.handleHTMLFiles = enabled
                        Task { await app.defaultBrowser.setHandlesHTMLFiles(enabled) }
                    }
                ))
                .help("Off: BrowserPick stays out of “Open With” for .html files on disk")
            } header: {
                Text("App")
            } footer: {
                Text("Login items can also be managed in System Settings › General › Login Items.")
            }

            Section {
                HStack(spacing: Tokens.Spacing.s) {
                    Button("About BrowserPick") { MaclovingAbout.show() }
                        .accessibilityIdentifier("general.about")
                    Button("Show Welcome Guide") { app.windows.showOnboarding() }
                        .accessibilityIdentifier("general.welcome")
                    Spacer()
                    Button("Uninstall BrowserPick…", role: .destructive) { confirmUninstall = true }
                        .help("Restores your default browser, removes the login item and local data, then shows the app in Finder")
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Uninstall BrowserPick?", isPresented: $confirmUninstall) {
            Button("Uninstall", role: .destructive) { Task { await uninstall() } }
        } message: {
            Text("""
            BrowserPick will restore your previous default browser, remove itself from Login Items and delete its rules, history and preferences. \
            Finder then shows the app so you can move it to the Trash.
            """)
        }
        .alert("Couldn't restore the previous browser", isPresented: $restoreFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("It may have been uninstalled. Choose a browser in System Settings › Desktop & Dock › Default web browser.")
        }
    }

    private func uninstall() async {
        _ = await app.defaultBrowser.restorePreviousDefault()
        if app.settings.handleHTMLFiles { await app.defaultBrowser.setHandlesHTMLFiles(false) }
        app.loginItem.setEnabled(false)
        app.deleteAllLocalData()
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        NSApp.terminate(nil)
    }
}

/// Picker listing installed browsers with their icons.
struct BrowserPicker: View {
    let title: LocalizedStringKey
    let browsers: [Browser]
    @Binding var selection: String?
    var allowsNone = false

    var body: some View {
        Picker(title, selection: $selection) {
            if allowsNone || selection == nil {
                Text("Choose…").tag(String?.none)
            }
            ForEach(browsers) { browser in
                Label {
                    Text(browser.displayName)
                } icon: {
                    Image(nsImage: browser.smallIcon)
                }
                .tag(Optional(browser.id))
            }
            if let selection, !browsers.contains(where: { $0.id == selection }) {
                Text("\(BrowserCatalog.lookup(selection)?.name ?? selection) (not installed)").tag(Optional(selection))
            }
        }
    }
}
