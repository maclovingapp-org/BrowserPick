import BrowserPickCore
import SwiftUI
import UniformTypeIdentifiers

struct RulesPane: View {
    let app: AppModel
    @State private var tab = Tab.rules
    @State private var selection: UUID?
    @State private var confirmDelete = false
    @State private var importError: String?
    @State private var importing = false
    @State private var exporting = false

    enum Tab: Hashable { case rules, apps }

    var body: some View {
        VStack(spacing: 0) {
            Picker("View", selection: $tab) {
                Text("Rules").tag(Tab.rules)
                Text("From apps").tag(Tab.apps)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 260)
            .padding(.vertical, Tokens.Spacing.m)
            .help("“From apps” lists simple per-app defaults — source-app rules under the hood")

            switch tab {
            case .rules: rulesView
            case .apps: AppDefaultsView(app: app)
            }
        }
        .toolbar { toolbar }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.browserPickRules, .json]) { result in
            importRules(result)
        }
        .fileExporter(isPresented: $exporting, document: RulesFile(rules: app.rules.rules), contentType: .browserPickRules,
                      defaultFilename: "BrowserPick Rules") { _ in }
        .alert("Couldn't import rules", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
        .confirmationDialog("Delete this rule?", isPresented: $confirmDelete) {
            Button("Delete Rule", role: .destructive) {
                if let selection { app.rules.remove(ids: [selection]) }
                selection = nil
            }
        } message: {
            Text("This can't be undone.")
        }
    }

    private var rulesView: some View {
        VStack(spacing: 0) {
            RuleTester(app: app, highlighted: $selection)
                .padding(.horizontal, Tokens.Spacing.l)
                .padding(.bottom, Tokens.Spacing.m)
            if let error = app.rules.loadError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.callout)
                    .padding(.bottom, Tokens.Spacing.s)
            }
            Divider()
            HStack(spacing: 0) {
                ruleList
                    .frame(minWidth: 280, idealWidth: 320)
                Divider()
                Group {
                    if let selection, app.rules.rules.contains(where: { $0.id == selection }) {
                        RuleEditor(app: app, ruleID: selection)
                            .id(selection)
                    } else {
                        EmptyStateView(
                            symbol: "list.bullet.rectangle",
                            title: "Select a rule",
                            message: "Choose a rule to edit its conditions and action, or add a new one with +."
                        )
                    }
                }
                .frame(minWidth: 320, maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private var ruleList: some View {
        let rules = app.rules.rules.filter { $0.origin != .appDefault }
        if rules.isEmpty {
            VStack {
                EmptyStateView(
                    symbol: "checklist",
                    title: "No rules yet",
                    message: "Rules send links to the right browser without asking. Start with a template or press +.",
                    secondarySymbol: "plus.circle.fill"
                )
                TemplatesMenu(app: app) { selection = $0 }
                    .fixedSize()
                    .padding(.bottom, Tokens.Spacing.xl)
            }
        } else {
            List(selection: $selection) {
                ForEach(rules) { rule in
                    RuleRow(app: app, rule: rule)
                        .tag(rule.id)
                        .contextMenu {
                            Button("Duplicate") { app.rules.duplicate(rule.id) }
                            Button(rule.isEnabled ? "Disable" : "Enable") { app.rules.setEnabled(rule.id, !rule.isEnabled) }
                            Divider()
                            Button("Delete", role: .destructive) {
                                selection = rule.id
                                confirmDelete = true
                            }
                        }
                }
                .onMove { source, destination in moveVisible(source, destination, visible: rules) }
            }
            .listStyle(.inset)
            .onDeleteCommand { if selection != nil { confirmDelete = true } }
            .accessibilityIdentifier("rules.list")
        }
    }

    /// Moves within the visible (non app-default) subset while preserving the full list's other entries.
    private func moveVisible(_ source: IndexSet, _ destination: Int, visible: [Rule]) {
        var reordered = visible
        reordered.move(fromOffsets: source, toOffset: destination)
        let others = app.rules.rules.filter { $0.origin == .appDefault }
        app.rules.rules = reordered + others
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            Button {
                let rule = Rule(name: String(localized: "New rule"), conditions: [.domain("example.com")],
                                action: .open(BrowserTarget(bundleID: app.settings.fallbackBrowserID ?? "")))
                app.rules.add(rule)
                tab = .rules
                selection = rule.id
            } label: {
                Label("Add Rule", systemImage: "plus")
            }
            .help("Add a rule")
            .accessibilityIdentifier("rules.add")

            Button {
                confirmDelete = true
            } label: {
                Label("Delete Rule", systemImage: "minus")
            }
            .disabled(selection == nil)
            .help("Delete the selected rule")

            Button {
                if let selection { app.rules.duplicate(selection) }
            } label: {
                Label("Duplicate", systemImage: "plus.square.on.square")
            }
            .disabled(selection == nil)
            .help("Duplicate the selected rule")

            TemplatesMenu(app: app) { selection = $0 }

            Menu {
                Button("Import Rules…") { importing = true }
                Button("Export Rules…") { exporting = true }
                    .disabled(app.rules.rules.isEmpty)
            } label: {
                Label("Import or Export", systemImage: "square.and.arrow.up.on.square")
            }
            .help("Import or export rules as a .browserpickrules file")
        }
    }

    private func importRules(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let export = try RulesExport.decode(try Data(contentsOf: url))
            app.rules.rules = RulesExport.merge(export.rules, into: app.rules.rules)
            HUD.shared.show(String(localized: "Imported \(export.rules.count) rules"), symbol: "square.and.arrow.down")
        } catch RulesDocument.LoadError.newerSchema {
            importError = String(localized: "These rules were exported by a newer version of BrowserPick.")
        } catch {
            importError = String(localized: "The file isn't a BrowserPick rules file.")
        }
    }
}

private struct RuleRow: View {
    let app: AppModel
    let rule: Rule

    var body: some View {
        HStack(spacing: Tokens.Spacing.s) {
            Toggle("Enabled", isOn: Binding(get: { rule.isEnabled }, set: { app.rules.setEnabled(rule.id, $0) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .help(rule.isEnabled ? "Enabled" : "Disabled")
                .accessibilityLabel("Enable \(rule.name)")
            VStack(alignment: .leading, spacing: 2) {
                Text(rule.name).lineLimit(1)
                    .foregroundStyle(rule.isEnabled ? .primary : .secondary)
                Text(rule.conditionSummary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            warnings
            actionIcon
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var warnings: some View {
        if rule.action.needsBrowser {
            Image(systemName: "questionmark.circle.fill").foregroundStyle(.orange)
                .help("Pick a browser to activate this rule")
        } else if let id = rule.action.target?.bundleID, rule.action.kind == .openBrowser, !app.browsers.installedIDs.contains(id) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                .help("\(BrowserCatalog.lookup(id)?.name ?? id) isn't installed — matching links will show the chooser")
        } else if let conflict = app.rules.conflicts[rule.id] {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                .help("Never matches: “\(conflict.byName)” above it always wins")
        } else if !app.rules.engine.problems(for: rule.id).isEmpty {
            Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                .help("A condition is invalid")
        }
    }

    @ViewBuilder
    private var actionIcon: some View {
        switch rule.action.kind {
        case .openBrowser:
            if let id = rule.action.target?.bundleID, let browser = app.browsers.browser(withID: id) {
                Image(nsImage: browser.icon).resizable().frame(width: 20, height: 20)
                    .help("Opens in \(browser.displayName)")
            }
        case .showChooser:
            Image(systemName: "rectangle.grid.1x2").foregroundStyle(.secondary).help("Shows the chooser")
        case .rewrite:
            Image(systemName: "wand.and.sparkles").foregroundStyle(.secondary).help("Rewrites the link")
        case .block:
            Image(systemName: "hand.raised").foregroundStyle(.secondary).help("Ignores the link")
        }
    }
}

/// "Test a link" — shows which rule wins and why.
private struct RuleTester: View {
    let app: AppModel
    @Binding var highlighted: UUID?
    /// `-testLink <url>` pre-fills the field (used by UI tests and screenshots).
    @State private var text = UserDefaults.standard.string(forKey: "testLink") ?? ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "testtube.2").foregroundStyle(.secondary)
                TextField("Test a link", text: $text, prompt: Text("Paste a link to see which rule handles it"))
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("rules.tester")
                    .help("Evaluates your rules live, without opening anything")
            }
            if let url = testURL {
                let evaluation = app.rules.engine.evaluate(LinkContext(url: url), explain: true)
                resultView(evaluation, url: url)
            }
        }
    }

    private var testURL: URL? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if let url = URL(string: trimmed), url.scheme != nil { return url }
        return URL(string: "https://" + trimmed)
    }

    @ViewBuilder
    private func resultView(_ evaluation: RuleEvaluation, url: URL) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let rule = evaluation.matchedRule {
                Label {
                    Text("Matches **\(rule.name)** → \(actionText(rule.action))")
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
                .onAppear { highlighted = rule.id }
                .onChange(of: rule.id) { highlighted = rule.id }
            } else {
                Label("No rule matches → \(app.settings.fallbackBehavior.title.lowercased())", systemImage: "circle.dashed")
            }
            if evaluation.url != url {
                Text("Rewritten to \(evaluation.url.absoluteString)").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(Array(evaluation.steps.enumerated()), id: \.offset) { _, step in
                Text("• \(step.ruleName): \(explain(step.outcome))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .font(.callout)
        .frame(maxHeight: 140, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        .clipped()
    }

    private func actionText(_ action: RuleAction) -> String {
        switch action.kind {
        case .openBrowser: app.browsers.name(for: action.target?.bundleID ?? "")
        case .showChooser: String(localized: "show the chooser")
        case .block: String(localized: "ignore the link")
        case .rewrite: String(localized: "rewrite")
        }
    }

    private func explain(_ outcome: RuleEvaluation.Step.Outcome) -> String {
        switch outcome {
        case .matched: String(localized: "matched")
        case .rewrote(let url): String(localized: "rewrote to \(url.host() ?? url.absoluteString)")
        case .skippedDisabled: String(localized: "disabled")
        case .skippedNeedsBrowser: String(localized: "no browser chosen yet")
        case .skippedInvalid(let reason): String(localized: "invalid — \(reason)")
        case .failed(let condition): String(localized: "didn't match \(condition)")
        }
    }
}

/// One-click suggested rule sets (created disabled until a browser is chosen).
private struct TemplatesMenu: View {
    let app: AppModel
    let select: (UUID) -> Void

    var body: some View {
        Menu {
            Section("Suggested templates") {
                ForEach(RuleTemplate.all) { template in
                    Button {
                        let rules = template.makeRules()
                        app.rules.rules += rules
                        if let first = rules.first { select(first.id) }
                    } label: {
                        Label("\(template.name) — \(template.summary)", systemImage: template.symbol)
                    }
                }
            }
        } label: {
            Label("Templates", systemImage: "wand.and.stars")
        }
        .help("Add a starter set of rules; they stay off until you pick a browser")
    }
}

// MARK: - Per-app defaults

private struct AppDefaultsView: View {
    let app: AppModel
    @State private var choosingApp = false

    private var rules: [Rule] { app.rules.rules.filter { $0.origin == .appDefault } }

    var body: some View {
        VStack(spacing: 0) {
            if rules.isEmpty {
                EmptyStateView(
                    symbol: "app.badge",
                    title: "No per-app defaults",
                    message: "Send every link from an app — say, Xcode or Slack — to one browser.",
                    secondarySymbol: "arrow.right.circle.fill"
                )
            } else {
                List {
                    ForEach(rules) { rule in
                        AppDefaultRow(app: app, rule: rule)
                    }
                    .onDelete { offsets in app.rules.remove(ids: Set(offsets.map { rules[$0].id })) }
                }
                .listStyle(.inset)
            }
            Divider()
            HStack {
                Menu("Add App") {
                    Section("Running apps") {
                        ForEach(runningApps, id: \.bundleID) { source in
                            Button(source.name) { add(source) }
                        }
                    }
                    Divider()
                    Button("Choose from Applications…") { choosingApp = true }
                }
                .fixedSize()
                .help("Route every link from an app to one browser")
                Spacer()
                Text("Evaluated after your rules, top to bottom.").font(.caption).foregroundStyle(.secondary)
            }
            .padding(Tokens.Spacing.m)
        }
        .fileImporter(isPresented: $choosingApp, allowedContentTypes: [.application]) { result in
            guard let url = try? result.get(), let id = Bundle(url: url)?.bundleIdentifier,
                  let source = SourceAppResolver.installed(bundleID: id) else { return }
            add(source)
        }
    }

    private var runningApps: [SourceApp] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap(SourceAppResolver.make)
            .filter { !app.browsers.installedIDs.contains($0.bundleID) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func add(_ source: SourceApp) {
        let target = BrowserTarget(bundleID: app.settings.fallbackBrowserID ?? app.browsers.visible.first?.id ?? "")
        app.rules.upsertSourceRule(bundleID: source.bundleID, name: source.name, target: target)
    }
}

private struct AppDefaultRow: View {
    let app: AppModel
    let rule: Rule

    var body: some View {
        let bundleID = rule.conditions.first?.value ?? ""
        let source = SourceAppResolver.installed(bundleID: bundleID)
        HStack(spacing: Tokens.Spacing.m) {
            if let icon = source?.icon {
                Image(nsImage: icon).resizable().frame(width: 24, height: 24)
            } else {
                Image(systemName: "app.dashed").frame(width: 24, height: 24)
            }
            Text(source?.name ?? rule.conditions.first?.label ?? bundleID)
            Spacer()
            Image(systemName: "arrow.right").foregroundStyle(.tertiary)
            BrowserPicker(title: "Browser", browsers: app.browsers.visible, selection: Binding(
                get: { rule.action.target?.bundleID },
                set: { id in
                    var updated = rule
                    updated.action = .open(BrowserTarget(bundleID: id ?? ""))
                    app.rules.update(updated)
                }
            ))
            .labelsHidden()
            .frame(width: 200)
            Button {
                app.rules.remove(ids: [rule.id])
            } label: {
                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Remove this app default")
            .accessibilityLabel("Remove")
        }
    }
}

// MARK: - Export document

extension UTType {
    nonisolated static let browserPickRules = UTType(exportedAs: "com.macloving.browserpick.rules", conformingTo: .json)
}

struct RulesFile: FileDocument {
    static let readableContentTypes: [UTType] = [.browserPickRules, .json]
    let rules: [Rule]

    init(rules: [Rule]) {
        self.rules = rules
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        rules = try RulesExport.decode(data).rules
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try RulesExport(rules: rules).encoded())
    }
}
