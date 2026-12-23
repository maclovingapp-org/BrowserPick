import BrowserPickCore
import SwiftUI

/// Content of the menu bar popover.
struct MenuBarView: View {
    let app: AppModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.m) {
            header
            ModeSection(app: app)
            if app.settings.historyEnabled {
                RecentLinks(app: app, close: close)
            }
            if let last = app.lastLink, let host = last.ruleHost {
                QuickRuleMenu(app: app, host: host)
            }
            Divider()
            actions
        }
        .padding(Tokens.Spacing.l)
        .frame(width: 320)
        .onDrop(of: [.url, .fileURL, .plainText], isTargeted: nil) { providers in
            DropSupport.loadURLs(from: providers) { urls in
                close()
                app.router.handleDropped(urls)
            }
            return true
        }
    }

    private var header: some View {
        HStack(spacing: Tokens.Spacing.m) {
            AppIconView(size: 36)
            VStack(alignment: .leading, spacing: 4) {
                Text("BrowserPick").font(.headline)
                DefaultStatusBadge(isDefault: app.defaultBrowser.isDefault, compact: true)
            }
            Spacer()
            if !app.defaultBrowser.isDefault {
                Button("Make Default") {
                    Task { await app.defaultBrowser.makeDefault() }
                }
                .buttonStyle(.adaptiveGlassProminent)
                .controlSize(.small)
                .help("Make BrowserPick the default web browser. macOS will ask you to confirm.")
            }
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 2) {
            MenuRow(title: "Open Copied Link…", symbol: "doc.on.clipboard", shortcut: "⇧⌘V") {
                close()
                app.router.showChooser(for: DropSupport.urls(from: .general))
            }
            .keyboardShortcut("v", modifiers: [.command, .shift])
            MenuRow(title: "Settings…", symbol: "gearshape", shortcut: "⌘,") {
                close()
                app.windows.showSettings()
            }
            .keyboardShortcut(",", modifiers: .command)
            MenuRow(title: "Check for Updates…", symbol: "arrow.triangle.2.circlepath", shortcut: nil) {
                close()
                app.updater.checkForUpdates()
            }
            .disabled(!app.updater.canCheck)
            MenuRow(title: "Quit BrowserPick", symbol: "power", shortcut: "⌘Q") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        }
    }
}

private struct ModeSection: View {
    let app: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.s) {
            Picker("Mode", selection: Binding(
                get: { app.settings.effectiveMode },
                set: { mode in
                    if mode == .paused { app.router.pause(for: nil) } else {
                        app.router.resume()
                        app.settings.routingMode = mode
                    }
                }
            )) {
                ForEach(RoutingMode.allCases, id: \.self) { mode in
                    Text(mode.shortTitle).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .help("Ask every time, apply your rules, or pause and send everything to the fallback browser")

            if app.settings.effectiveMode == .paused {
                HStack(spacing: 6) {
                    Image(systemName: "pause.circle.fill")
                        .foregroundStyle(.orange)
                        .symbolEffect(.pulse, isActive: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
                    if let until = app.settings.pausedUntil {
                        Text("Paused until \(until.formatted(date: .omitted, time: .shortened))")
                    } else {
                        Text("Paused — links go to \(app.browsers.name(for: app.settings.fallbackBrowserID ?? ""))")
                    }
                    Spacer()
                    Menu("For…") {
                        Button("30 minutes") { app.router.pause(for: 30 * 60) }
                        Button("1 hour") { app.router.pause(for: 3600) }
                        Button("Until tomorrow") { app.router.pauseUntilTomorrow() }
                        Button("Until I resume") { app.router.pause(for: nil) }
                    }
                    .menuStyle(.button)
                    .fixedSize()
                    .controlSize(.small)
                    .help("Resume automatically after a while")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }
}

private struct RecentLinks: View {
    let app: AppModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Recent").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            let recent = app.history.buffer.recent(5)
            if recent.isEmpty {
                Text("Links you open will appear here.").font(.caption).foregroundStyle(.tertiary)
            }
            ForEach(recent) { entry in
                Button {
                    close()
                    app.router.showChooser(for: [entry.url])
                } label: {
                    HStack(spacing: 8) {
                        if let browser = app.browsers.browser(withID: entry.browserBundleID) {
                            Image(nsImage: browser.icon).resizable().frame(width: 16, height: 16)
                        }
                        Text(entry.host).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(entry.date, style: .relative).foregroundStyle(.tertiary).font(.caption2)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .font(.callout)
                .help("Open \(entry.url.absoluteString) again with the chooser")
            }
        }
    }
}

private struct QuickRuleMenu: View {
    let app: AppModel
    let host: String

    var body: some View {
        Menu {
            ForEach(app.browsers.visible) { browser in
                Button(browser.displayName) {
                    app.rules.upsertDomainRule(host: host, target: BrowserTarget(bundleID: browser.id), origin: .chooser)
                    HUD.shared.show(String(localized: "Links to \(host) will open in \(browser.displayName)"), symbol: "checklist")
                }
            }
        } label: {
            Label("Always open \(host) in…", systemImage: "checklist")
        }
        .menuStyle(.borderlessButton)
        .help("Create a rule for the last link's domain")
    }
}

private struct MenuRow: View {
    let title: LocalizedStringKey
    let symbol: String
    let shortcut: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                if let shortcut {
                    Text(shortcut).foregroundStyle(.tertiary).font(.callout.monospaced())
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(hovering ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

extension RoutingMode {
    var shortTitle: String {
        switch self {
        case .askAlways: String(localized: "Ask")
        case .useRules: String(localized: "Rules")
        case .paused: String(localized: "Pause")
        }
    }
}
