import AppIntents
import BrowserPickCore
import Foundation

// MARK: - Entities

struct BrowserEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Browser"
    static let defaultQuery = BrowserEntityQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct BrowserEntityQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [BrowserEntity] {
        AppModel.shared.browsers.all.filter { identifiers.contains($0.id) }.map { BrowserEntity(id: $0.id, name: $0.displayName) }
    }

    @MainActor
    func suggestedEntities() async throws -> [BrowserEntity] {
        AppModel.shared.browsers.visible.map { BrowserEntity(id: $0.id, name: $0.displayName) }
    }
}

struct RuleEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Rule"
    static let defaultQuery = RuleEntityQuery()

    let id: UUID
    let name: String
    let summary: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: "\(summary)") }
}

struct RuleEntityQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [RuleEntity] {
        AppModel.shared.rules.rules.filter { identifiers.contains($0.id) }.map(RuleEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [RuleEntity] {
        AppModel.shared.rules.rules.map(RuleEntity.init)
    }
}

extension RuleEntity {
    init(_ rule: Rule) {
        self.init(id: rule.id, name: rule.name, summary: rule.conditionSummary)
    }
}

enum ModeAppEnum: String, AppEnum {
    case ask
    case rules
    case pause

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Mode"
    static let caseDisplayRepresentations: [ModeAppEnum: DisplayRepresentation] = [
        .ask: "Ask every time",
        .rules: "Use rules",
        .pause: "Pause"
    ]

    var routingMode: RoutingMode {
        switch self {
        case .ask: .askAlways
        case .rules: .useRules
        case .pause: .paused
        }
    }
}

// MARK: - Intents

struct OpenURLWithBrowserPickIntent: AppIntent {
    static let title: LocalizedStringResource = "Open URL with BrowserPick"
    static let description = IntentDescription("Routes a link through your BrowserPick rules, or shows the chooser.")

    @Parameter(title: "URL") var url: URL
    @Parameter(title: "Always show the chooser", default: false) var alwaysAsk: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$url) with BrowserPick") { \.$alwaysAsk }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        if alwaysAsk { AppModel.shared.router.showChooser(for: [url]) } else { AppModel.shared.router.route([url]) }
        return .result()
    }
}

struct OpenURLInBrowserIntent: AppIntent {
    static let title: LocalizedStringResource = "Open URL in Browser"
    static let description = IntentDescription("Opens a link in a specific browser, skipping the chooser.")

    @Parameter(title: "URL") var url: URL
    @Parameter(title: "Browser") var browser: BrowserEntity
    @Parameter(title: "Private window", default: false) var privateWindow: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$url) in \(\.$browser)") { \.$privateWindow }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard await AppModel.shared.router.open([url], inBrowser: browser.id, privateWindow: privateWindow) else {
            throw IntentError.browserUnavailable
        }
        return .result()
    }
}

struct OpenClipboardLinkIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Copied Link with Chooser"
    static let description = IntentDescription("Shows the BrowserPick chooser for the link on the clipboard. Reads the clipboard only when run.")

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.shared.router.showChooser(for: DropSupport.urls(from: .general))
        return .result()
    }
}

struct SetModeIntent: AppIntent {
    static let title: LocalizedStringResource = "Set BrowserPick Mode"
    static let description = IntentDescription("Ask every time, use rules, or pause BrowserPick.")

    @Parameter(title: "Mode") var mode: ModeAppEnum

    static var parameterSummary: some ParameterSummary { Summary("Set BrowserPick to \(\.$mode)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let app = AppModel.shared
        if mode == .pause { app?.router.pause(for: nil) } else {
            app?.router.resume()
            app?.settings.routingMode = mode.routingMode
        }
        return .result()
    }
}

struct ToggleRuleIntent: AppIntent {
    static let title: LocalizedStringResource = "Toggle BrowserPick Rule"
    static let description = IntentDescription("Turns a rule on or off.")

    @Parameter(title: "Rule") var rule: RuleEntity
    @Parameter(title: "Enabled") var enabled: Bool?

    static var parameterSummary: some ParameterSummary { Summary("Toggle \(\.$rule)") { \.$enabled } }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        let repository = AppModel.shared.rules
        guard let current = repository.rules.first(where: { $0.id == rule.id }) else { throw IntentError.ruleMissing }
        let newValue = enabled ?? !current.isEnabled
        repository.setEnabled(rule.id, newValue)
        return .result(value: newValue)
    }
}

enum IntentError: Error, CustomLocalizedStringResourceConvertible {
    case browserUnavailable
    case ruleMissing

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .browserUnavailable: "That browser isn't installed."
        case .ruleMissing: "That rule no longer exists."
        }
    }
}

struct BrowserPickShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenClipboardLinkIntent(),
            phrases: ["Open copied link with \(.applicationName)", "\(.applicationName) clipboard link"],
            shortTitle: "Open Copied Link",
            systemImageName: "doc.on.clipboard"
        )
        AppShortcut(
            intent: OpenURLWithBrowserPickIntent(),
            phrases: ["Open a link with \(.applicationName)"],
            shortTitle: "Open URL",
            systemImageName: "link"
        )
        AppShortcut(
            intent: SetModeIntent(),
            phrases: ["Set \(.applicationName) mode", "Pause \(.applicationName)"],
            shortTitle: "Set Mode",
            systemImageName: "pause.circle"
        )
    }
}
