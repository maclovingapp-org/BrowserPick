import SwiftUI

enum SettingsPane: String, CaseIterable, Identifiable {
    case general
    case browsers
    case rules
    case cleaning
    case shortcuts
    case privacy
    case history
    case updates

    var id: String { rawValue }

    /// Short label for the sidebar; `title` is used for the pane itself.
    var sidebarTitle: LocalizedStringKey {
        self == .privacy ? "Privacy" : title
    }

    var title: LocalizedStringKey {
        switch self {
        case .general: "General"
        case .browsers: "Browsers"
        case .rules: "Rules"
        case .cleaning: "Link Cleaning"
        case .shortcuts: "Shortcuts"
        case .privacy: "Privacy & Permissions"
        case .history: "History"
        case .updates: "Updates"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .browsers: "safari"
        case .rules: "list.bullet.rectangle"
        case .cleaning: "wand.and.sparkles"
        case .shortcuts: "command"
        case .privacy: "hand.raised"
        case .history: "clock.arrow.circlepath"
        case .updates: "arrow.triangle.2.circlepath"
        }
    }

    var tint: Color {
        switch self {
        case .general: .gray
        case .browsers: .blue
        case .rules: .indigo
        case .cleaning: .purple
        case .shortcuts: .pink
        case .privacy: .green
        case .history: .orange
        case .updates: .teal
        }
    }
}

@Observable
final class SettingsNavigation {
    var selection: SettingsPane = .general
}

struct SettingsView: View {
    let app: AppModel
    @Bindable var navigation: SettingsNavigation

    var body: some View {
        NavigationSplitView {
            List(SettingsPane.allCases, selection: Binding(
                get: { navigation.selection },
                set: { if let pane = $0 { navigation.selection = pane } }
            )) { pane in
                Label {
                    Text(pane.sidebarTitle)
                } icon: {
                    Image(systemName: pane.symbol)
                        .foregroundStyle(pane.tint)
                        .symbolRenderingMode(.hierarchical)
                }
                .tag(pane)
                .accessibilityIdentifier("settings.sidebar.\(pane.rawValue)")
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 230, max: 280)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            detail
                .navigationTitle(Text(navigation.selection.title))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 780, minHeight: 540)
    }

    @ViewBuilder
    private var detail: some View {
        switch navigation.selection {
        case .general: GeneralPane(app: app)
        case .browsers: BrowsersPane(app: app)
        case .rules: RulesPane(app: app)
        case .cleaning: CleaningPane(settings: app.settings)
        case .shortcuts: ShortcutsPane()
        case .privacy: PrivacyPane(app: app)
        case .history: HistoryPane(app: app)
        case .updates: UpdatesPane(updater: app.updater)
        }
    }
}
