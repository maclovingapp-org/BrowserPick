import BrowserPickCore
import SwiftUI

struct BrowsersPane: View {
    let app: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if app.browsers.all.isEmpty {
                EmptyStateView(
                    symbol: "safari",
                    title: "No browsers found",
                    message: "Install a browser in Applications and it will appear here automatically.",
                    secondarySymbol: "magnifyingglass"
                )
            } else {
                List {
                    Section {
                        ForEach(app.browsers.all) { browser in
                            BrowserRow(app: app, browser: browser)
                        }
                        .onMove { app.browsers.move(from: $0, to: $1) }
                    } header: {
                        Text("Drag to reorder — the order sets the 1–9 shortcuts in the chooser.")
                    }
                }
                .listStyle(.inset)
                Divider()
                Text(footer)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    // No vertical fixedSize here: measured at the split view's narrowest width it asks for thousands of
                    // points of height, which pushes the whole Settings content out of the window.
                    .padding(Tokens.Spacing.m)
            }
        }
        .onAppear { app.browsers.refresh() }
    }

    private var footer: LocalizedStringKey {
        """
        Private windows use each browser's own command-line flag, so no permission is needed. \
        Safari has no such option: opening a Safari private window from another app requires Accessibility access, which BrowserPick never requests.
        """
    }
}

private struct BrowserRow: View {
    let app: AppModel
    let browser: Browser
    @State private var label: String = ""

    var body: some View {
        HStack(spacing: Tokens.Spacing.m) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Image(nsImage: browser.icon)
                .resizable()
                .frame(width: 32, height: 32)
                .opacity(browser.isHidden ? 0.4 : 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                TextField("Label", text: $label, prompt: Text(browser.appName))
                    .textFieldStyle(.plain)
                    .font(.body.weight(.medium))
                    .onSubmit { app.browsers.setLabel(browser.id, label) }
                    .onChange(of: label) { app.browsers.setLabel(browser.id, label) }
                    .help("Rename how \(browser.appName) appears in the chooser")
                    .accessibilityLabel("Label for \(browser.appName)")
                HStack(spacing: 6) {
                    capability
                    profiles
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                app.settings.fallbackBrowserID = browser.id
            } label: {
                Image(systemName: isFallback ? "star.fill" : "star")
                    .foregroundStyle(isFallback ? AnyShapeStyle(Tokens.brandGradient) : AnyShapeStyle(.secondary))
            }
            .buttonStyle(.plain)
            .help(isFallback ? "Fallback browser" : "Make \(browser.displayName) the fallback browser")
            .accessibilityLabel(isFallback ? "Fallback browser" : "Make fallback browser")
            Toggle("Show", isOn: Binding(
                get: { !browser.isHidden },
                set: { app.browsers.setHidden(browser.id, !$0) }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .help(browser.isHidden ? "Hidden from the chooser" : "Shown in the chooser")
            .accessibilityLabel("Show \(browser.displayName) in the chooser")
        }
        .padding(.vertical, 4)
        .onAppear { label = app.settings.customLabels[browser.id] ?? "" }
    }

    private var isFallback: Bool { app.settings.fallbackBrowserID == browser.id }

    @ViewBuilder
    private var capability: some View {
        if browser.known?.alwaysPrivate == true {
            Label("Always private", systemImage: "eye.slash")
        } else if browser.supportsPrivate {
            Label("\(browser.privateLabel) windows", systemImage: "eye.slash")
        } else {
            Label("No private windows", systemImage: "eye")
                .help(browser.id == "com.apple.Safari"
                      ? "Safari can only open private windows from other apps through Accessibility access, which BrowserPick never requests."
                      : "This browser has no command-line option for private windows.")
        }
    }

    @ViewBuilder
    private var profiles: some View {
        if browser.supportsProfiles {
            Text("·")
            if app.settings.profilesEnabled.contains(browser.id) {
                let count = app.profiles.profiles(for: browser.id).count
                Text("\(count) profiles")
                Button("Stop reading profiles") { app.profiles.revokeAccess(for: browser.id) }
                    .buttonStyle(.link)
                    .help("Forget the folder access you granted")
            } else {
                Button("Show profiles…") { _ = app.profiles.requestAccess(for: browser) }
                    .buttonStyle(.link)
                    .help("Choose \(browser.displayName)'s settings folder so BrowserPick can list profile names. Off until you do.")
            }
        }
    }
}
