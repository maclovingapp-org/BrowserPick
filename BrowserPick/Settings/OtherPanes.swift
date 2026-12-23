import BrowserPickCore
import SwiftUI

// MARK: - Shortcuts

struct ShortcutsPane: View {
    var body: some View {
        Form {
            Section("In the chooser") {
                ShortcutsLegend()
            }
            Section {
                LabeledContent("Open Copied Link…") { Text("⇧⌘V").font(.body.monospaced()) }
                    .help("In the menu bar popover and BrowserPick's File menu")
            } header: {
                Text("Menu bar")
            } footer: {
                Text("""
                BrowserPick has no system-wide keyboard shortcut: that would require Input Monitoring or Accessibility access, \
                which it never asks for. To get one, assign a key to the “Open Copied Link with Chooser” shortcut in the Shortcuts app.
                """)
            }
            Section("Shortcuts app & Spotlight") {
                LabeledContent("Open URL with BrowserPick", value: "Routes a link through your rules")
                LabeledContent("Open URL in Browser", value: "Skips the chooser")
                LabeledContent("Open Copied Link with Chooser", value: "Reads the clipboard only when run")
                LabeledContent("Set BrowserPick Mode", value: "Ask / Rules / Pause")
                LabeledContent("Toggle BrowserPick Rule", value: "Turns a rule on or off")
                Button("Open Shortcuts") {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.shortcuts") {
                        NSWorkspace.shared.openApplication(at: url, configuration: .init())
                    }
                }
                .help("Create automations with BrowserPick's actions")
            }
            Section {
                LabeledContent("Open with BrowserPick…", value: "Right-click selected text › Services")
            } header: {
                Text("Services menu")
            } footer: {
                Text("Enable or disable it in System Settings › Keyboard › Keyboard Shortcuts › Services.")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Privacy & Permissions

struct PrivacyPane: View {
    let app: AppModel
    @State private var confirmDelete = false

    var body: some View {
        @Bindable var settings = app.settings
        Form {
            Section("What BrowserPick uses") {
                PermissionRow(style: app.defaultBrowser.isDefault ? .uses : .optional, title: "Default browser registration",
                              detail: app.defaultBrowser.isDefault ? "Active — BrowserPick is your default browser." : "Not active.")
                PermissionRow(style: app.loginItem.isEnabled ? .uses : .optional, title: "Launch at login",
                              detail: app.loginItem.isEnabled ? "On — listed in System Settings › General › Login Items." : "Off.")
                PermissionRow(style: .uses, title: "Opening apps",
                              detail: "Hands each link to the browser you pick, the same way Finder does. It can't see what you do there.")
                HStack {
                    Button("Open Login Items") { app.loginItem.openLoginItemsSettings() }
                    Button("Open Privacy & Security") { openSettings("x-apple.systempreferences:com.apple.preference.security") }
                }
            }

            Section {
                PermissionsContent.neverList
            } header: {
                Text("What BrowserPick never uses")
            } footer: {
                Text("BrowserPick triggers no macOS permission prompts. It has no network access of its own; the optional update check runs in Sparkle's separate helper.")
            }

            Section("Optional features") {
                ForEach(app.browsers.all.filter(\.supportsProfiles)) { browser in
                    LabeledContent {
                        if app.settings.profilesEnabled.contains(browser.id) {
                            Button("Revoke") { app.profiles.revokeAccess(for: browser.id) }
                        } else {
                            Text("Not granted").foregroundStyle(.secondary)
                        }
                    } label: {
                        Label("\(browser.displayName) profile folder", systemImage: "folder")
                    }
                    .help("Access you granted by choosing the folder in an Open dialog")
                }
                LabeledContent {
                    Text(app.updater.automaticallyChecks ? "On" : "Off").foregroundStyle(.secondary)
                } label: {
                    Label("Automatic update check", systemImage: "network")
                }
                .help("Sends your app version and macOS version to the update feed. Change it in Updates.")
            }

            Section {
                Toggle("Keep a history of opened links", isOn: $settings.historyEnabled)
                    .help("Stored only on this Mac, inside BrowserPick's sandbox")
                Picker("Keep history for", selection: $settings.historyRetention) {
                    ForEach(HistoryRetention.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .disabled(!settings.historyEnabled)
            } header: {
                Text("History")
            } footer: {
                Text("Off by default. Up to 200 links, never uploaded anywhere.")
            }

            Section {
                Button("Delete All Local Data…", role: .destructive) { confirmDelete = true }
                    .help("Removes rules, history, preferences and folder access")
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Delete all BrowserPick data?", isPresented: $confirmDelete) {
            Button("Delete Everything", role: .destructive) { app.deleteAllLocalData() }
        } message: {
            Text("Your rules, history, preferences and granted folder access will be removed. This can't be undone.")
        }
    }

    private func openSettings(_ link: String) {
        if let url = URL(string: link) { NSWorkspace.shared.open(url) }
    }
}

/// Shared permission copy for Settings and Onboarding (§7).
enum PermissionsContent {
    static let never: [(String, LocalizedStringKey)] = [
        ("accessibility", "Accessibility"),
        ("rectangle.dashed.badge.record", "Screen Recording"),
        ("keyboard", "Input Monitoring"),
        ("internaldrive", "Full Disk Access"),
        ("camera", "Camera"),
        ("mic", "Microphone"),
        ("location", "Location"),
        ("person.crop.circle", "Contacts"),
        ("calendar", "Calendar"),
        ("photo", "Photos"),
        ("dot.radiowaves.left.and.right", "Bluetooth"),
        ("network", "Local Network"),
        ("clock.arrow.circlepath", "Any browser's history"),
        ("doc.on.clipboard", "Clipboard monitoring"),
        ("antenna.radiowaves.left.and.right", "Network, except the optional update check")
    ]

    @ViewBuilder
    static var neverList: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(never, id: \.0) { item in
                HStack(spacing: 8) {
                    Image(systemName: "shield.lefthalf.filled").foregroundStyle(.secondary)
                    Text(item.1).foregroundStyle(.secondary)
                }
                .font(.callout)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text("Never uses \(Text(item.1))"))
            }
        }
    }
}

// MARK: - History

struct HistoryPane: View {
    let app: AppModel
    @State private var query = ""
    @State private var confirmClear = false

    var body: some View {
        @Bindable var settings = app.settings
        VStack(spacing: 0) {
            HStack {
                Toggle("Keep history", isOn: $settings.historyEnabled)
                    .toggleStyle(.switch)
                    .help("Off by default. Stored only on this Mac.")
                Picker("Keep for", selection: $settings.historyRetention) {
                    ForEach(HistoryRetention.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .fixedSize()
                .disabled(!settings.historyEnabled)
                Spacer()
                Button("Clear…") { confirmClear = true }
                    .disabled(app.history.entries.isEmpty)
                    .help("Delete every history entry")
            }
            .padding(Tokens.Spacing.m)
            Divider()
            if !settings.historyEnabled {
                EmptyStateView(symbol: "clock.badge.xmark", title: "History is off",
                               message: "Turn it on to see the last 200 links you opened, which browser they went to, and where they came from.")
            } else if app.history.entries.isEmpty {
                EmptyStateView(symbol: "clock", title: "No links yet", message: "Links you open from now on will appear here.")
            } else {
                Table(app.history.buffer.search(query)) {
                    TableColumn("Link") { entry in
                        Text(entry.url.absoluteString).lineLimit(1).truncationMode(.middle).help(entry.url.absoluteString)
                    }
                    TableColumn("Browser", value: \.browserName).width(min: 90, ideal: 120)
                    TableColumn("From") { entry in Text(entry.sourceName ?? "—") }.width(min: 70, ideal: 100)
                    TableColumn("When") { entry in Text(entry.date, format: .dateTime.day().month().hour().minute()) }
                        .width(min: 90, ideal: 120)
                }
                .contextMenu(forSelectionType: HistoryEntry.ID.self) { ids in
                    Button("Open with Chooser") {
                        let urls = app.history.entries.filter { ids.contains($0.id) }.map(\.url)
                        app.router.showChooser(for: urls)
                    }
                }
            }
        }
        .searchable(text: $query, placement: .toolbar, prompt: "Search history")
        .onAppear { app.history.loadIfNeeded() }
        .confirmationDialog("Clear all history?", isPresented: $confirmClear) {
            Button("Clear History", role: .destructive) { app.history.clear() }
        }
    }
}

// MARK: - Updates

struct UpdatesPane: View {
    @Bindable var updater: UpdaterService

    var body: some View {
        Form {
            Section {
                Toggle("Check for updates automatically", isOn: $updater.automaticallyChecks)
                    .help("Off by default. Sends only BrowserPick's version and your macOS version.")
                Picker("Check", selection: $updater.checkInterval) {
                    Text("Daily").tag(TimeInterval(86_400))
                    Text("Weekly").tag(TimeInterval(604_800))
                    Text("Monthly").tag(TimeInterval(2_592_000))
                }
                .disabled(!updater.automaticallyChecks)
                Toggle("Get beta updates", isOn: $updater.betaUpdates)
                    .help("Also offers test versions before everyone else gets them")
                HStack {
                    Button("Check Now") { updater.checkForUpdates() }
                        .disabled(!updater.canCheck)
                        .buttonStyle(.adaptiveGlassProminent)
                    if let last = updater.lastCheck {
                        Text("Last checked \(last.formatted(.relative(presentation: .named)))").foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("The update check is the only network request BrowserPick can make. It runs in Sparkle's sandboxed helper and is verified with an EdDSA signature.")
            }
            Section("Version") {
                LabeledContent("Version", value: UpdaterService.version)
            }
            Section("What's new") {
                ChangelogView()
            }
        }
        .formStyle(.grouped)
    }
}

private struct ChangelogView: View {
    private enum Line: Hashable {
        case heading(String)
        case bullet(String)
        case text(String)
    }

    /// The bundled CHANGELOG.md, parsed into headings and bullets (the top-level title is dropped).
    private static let lines: [Line] = {
        guard let url = Bundle.main.url(forResource: "CHANGELOG", withExtension: "md"),
              let markdown = try? String(contentsOf: url, encoding: .utf8) else { return [.text("No changelog bundled.")] }
        return markdown.split(whereSeparator: \.isNewline).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## ") { return .heading(String(line.dropFirst(3))) }
            if line.hasPrefix("# ") || line.isEmpty { return nil }
            if line.hasPrefix("- ") || line.hasPrefix("* ") { return .bullet(String(line.dropFirst(2))) }
            return .text(line)
        }
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(Self.lines.enumerated()), id: \.offset) { _, line in
                    switch line {
                    case .heading(let text):
                        Text(text).font(.headline).padding(.top, 4)
                    case .bullet(let text):
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("•").foregroundStyle(.secondary)
                            Text(LocalizedStringKey(text))
                        }
                    case .text(let text):
                        Text(LocalizedStringKey(text)).foregroundStyle(.secondary)
                    }
                }
            }
            .font(.callout)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 140, maxHeight: 240)
    }
}
