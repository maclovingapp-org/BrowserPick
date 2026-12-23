import BrowserPickCore
import SwiftUI

/// Inspector for a single rule. Edits apply immediately (and are saved atomically in the background).
struct RuleEditor: View {
    let app: AppModel
    let ruleID: UUID

    private var rule: Binding<Rule> {
        Binding(
            get: { app.rules.rules.first { $0.id == ruleID } ?? Rule(name: "", conditions: [], action: .showChooser) },
            set: { app.rules.update($0) }
        )
    }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: rule.name)
                    .accessibilityIdentifier("rule.name")
                    .help("A name to recognise this rule by")
                Toggle("Enabled", isOn: rule.isEnabled)
                    .help("Disabled rules are skipped")
                if let conflict = app.rules.conflicts[ruleID] {
                    Label("This rule can never match: “\(conflict.byName)” above it matches every link it would. Drag it higher to fix.",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.callout)
                }
            }

            Section {
                if rule.wrappedValue.conditions.isEmpty {
                    Text("No conditions — matches every link.").foregroundStyle(.secondary)
                }
                ForEach(rule.conditions.indices, id: \.self) { index in
                    ConditionEditor(app: app, condition: rule.conditions[index]) {
                        rule.wrappedValue.conditions.remove(at: index)
                    }
                }
                Menu("Add Condition") {
                    ForEach(RuleCondition.Kind.allCases, id: \.self) { kind in
                        Button(kind.title) { rule.wrappedValue.conditions.append(defaultCondition(kind)) }
                    }
                }
                .fixedSize()
                .help("Every condition must match")
            } header: {
                Text("When all of these match")
            }

            Section("Then") {
                ActionEditor(app: app, action: rule.action)
            }
        }
        .formStyle(.grouped)
    }

    private func defaultCondition(_ kind: RuleCondition.Kind) -> RuleCondition {
        switch kind {
        case .domain: .domain("")
        case .urlGlob: .glob("https://")
        case .urlRegex: .regex("")
        case .sourceApp: .sourceApp("")
        case .scheme: .scheme("https")
        case .port: .port(8080)
        case .pathPrefix: .pathPrefix("/")
        case .queryContains: .queryContains("")
        case .timeWindow: .time(.workHours)
        }
    }
}

private struct ConditionEditor: View {
    let app: AppModel
    @Binding var condition: RuleCondition
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Picker("Condition", selection: $condition.kind) {
                    ForEach(RuleCondition.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                editor
                Button(action: remove) {
                    Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Remove this condition")
                .accessibilityLabel("Remove condition")
            }
            if condition.kind == .domain {
                Toggle("Also match the domain itself for *.wildcards", isOn: Binding(
                    get: { condition.includeRoot ?? true }, set: { condition.includeRoot = $0 }
                ))
                .toggleStyle(.checkbox)
                .font(.callout)
                .help("Whether *.example.com also matches example.com itself")
            }
            if let problem = PatternCompiler.validate(condition) {
                Label(problem, systemImage: "exclamationmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if let hint {
                Text(verbatim: hint).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var hint: String? {
        switch condition.kind {
        case .domain: String(localized: "“example.com” matches example.com and www.example.com. “*.example.com” also matches subdomains.")
        case .urlGlob: String(localized: "* matches anything, ? matches one character. Matched against the whole URL.")
        case .urlRegex: String(localized: "Case-insensitive regular expression, matched anywhere in the URL.")
        default: nil
        }
    }

    @ViewBuilder
    private var editor: some View {
        switch condition.kind {
        case .domain:
            TextField("Domain", text: $condition.value, prompt: Text("*.example.com"))
                .labelsHidden()
        case .urlGlob, .urlRegex:
            TextField("Pattern", text: $condition.value, prompt: Text(condition.kind == .urlGlob ? "https://github.com/org/*" : #"github\.com/.+/pull/\d+"#))
                .labelsHidden()
                .font(.body.monospaced())
        case .sourceApp:
            SourceAppPicker(app: app, condition: $condition)
        case .scheme:
            Picker("Scheme", selection: $condition.value) {
                Text("https").tag("https")
                Text("http").tag("http")
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .fixedSize()
        case .port:
            TextField("Port", text: $condition.value, prompt: Text("8080"))
                .labelsHidden()
                .frame(width: 80)
        case .pathPrefix:
            TextField("Path", text: $condition.value, prompt: Text("/docs"))
                .labelsHidden()
        case .queryContains:
            TextField("Text", text: $condition.value, prompt: Text("ref=newsletter"))
                .labelsHidden()
        case .timeWindow:
            TimeWindowEditor(window: Binding(
                get: { condition.timeWindow ?? .workHours },
                set: { condition.timeWindow = $0 }
            ))
        }
    }
}

private struct SourceAppPicker: View {
    let app: AppModel
    @Binding var condition: RuleCondition
    @State private var choosing = false

    var body: some View {
        Menu {
            ForEach(running, id: \.bundleID) { source in
                Button(source.name) {
                    condition.value = source.bundleID
                    condition.label = source.name
                }
            }
            Divider()
            Button("Choose from Applications…") { choosing = true }
        } label: {
            HStack {
                if let source = SourceAppResolver.installed(bundleID: condition.value), let icon = source.icon {
                    Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                }
                Text(condition.label ?? (condition.value.isEmpty ? String(localized: "Choose an app") : condition.value))
            }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.application]) { result in
            guard let url = try? result.get(), let id = Bundle(url: url)?.bundleIdentifier else { return }
            condition.value = id
            condition.label = SourceAppResolver.installed(bundleID: id)?.name
        }
        .help("Links opened from this app match")
    }

    private var running: [SourceApp] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap(SourceAppResolver.make)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

private struct TimeWindowEditor: View {
    @Binding var window: TimeWindow
    private let symbols = Calendar.current.veryShortWeekdaySymbols

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                ForEach(1...7, id: \.self) { day in
                    Toggle(symbols[day - 1], isOn: Binding(
                        get: { window.weekdays.contains(day) },
                        set: { if $0 { window.weekdays.insert(day) } else { window.weekdays.remove(day) } }
                    ))
                    .toggleStyle(.button)
                    .accessibilityLabel(Calendar.current.weekdaySymbols[day - 1])
                }
            }
            HStack {
                DatePicker("From", selection: time(\.startMinute), displayedComponents: .hourAndMinute)
                DatePicker("to", selection: time(\.endMinute), displayedComponents: .hourAndMinute)
            }
            .fixedSize()
        }
    }

    private func time(_ keyPath: WritableKeyPath<TimeWindow, Int>) -> Binding<Date> {
        Binding(
            get: { Calendar.current.startOfDay(for: Date()).addingTimeInterval(TimeInterval(window[keyPath: keyPath] * 60)) },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                window[keyPath: keyPath] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }
}

private struct ActionEditor: View {
    let app: AppModel
    @Binding var action: RuleAction

    var body: some View {
        Picker("Action", selection: Binding(
            get: { action.kind },
            set: { kind in
                action.kind = kind
                if kind == .openBrowser, action.target == nil {
                    action.target = BrowserTarget(bundleID: app.settings.fallbackBrowserID ?? "")
                }
                if kind == .rewrite, action.rewrite == nil { action.rewrite = RewriteSpec() }
            }
        )) {
            ForEach(RuleAction.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .help("What happens when this rule matches")

        switch action.kind {
        case .openBrowser:
            let target = Binding(get: { action.target ?? BrowserTarget(bundleID: "") }, set: { action.target = $0 })
            BrowserPicker(title: "Browser", browsers: app.browsers.all, selection: Binding(
                get: { target.wrappedValue.bundleID.isEmpty ? nil : target.wrappedValue.bundleID },
                set: { target.wrappedValue = BrowserTarget(bundleID: $0 ?? "") }
            ))
            let browser = app.browsers.browser(withID: target.wrappedValue.bundleID)
            let profiles = app.profiles.profiles(for: target.wrappedValue.bundleID)
            if !profiles.isEmpty {
                Picker("Profile", selection: Binding(
                    get: { target.wrappedValue.profile },
                    set: { id in
                        target.wrappedValue.profile = id
                        target.wrappedValue.profileName = profiles.first { $0.id == id }?.name
                    }
                )) {
                    Text("Browser's choice").tag(String?.none)
                    ForEach(profiles) { Text($0.name).tag(Optional($0.id)) }
                }
            } else if let browser, browser.supportsProfiles {
                LabeledContent("Profile") {
                    Button("Show profiles…") { _ = app.profiles.requestAccess(for: browser) }
                }
            }
            if let browser, browser.supportsPrivate {
                Toggle("Open in a \(browser.privateLabel) window", isOn: target.privateWindow)
            }
        case .rewrite:
            let spec = Binding(get: { action.rewrite ?? RewriteSpec() }, set: { action.rewrite = $0 })
            Toggle("Remove tracking parameters", isOn: spec.stripTracking)
            Toggle("Unwrap redirect links", isOn: spec.unwrapRedirects)
            TextField("Find (regex)", text: Binding(get: { spec.wrappedValue.find ?? "" }, set: { spec.wrappedValue.find = $0.isEmpty ? nil : $0 }))
                .font(.body.monospaced())
            TextField("Replace with", text: Binding(get: { spec.wrappedValue.replace ?? "" }, set: { spec.wrappedValue.replace = $0 }))
                .font(.body.monospaced())
            Text("After rewriting, the following rules are checked against the new link.")
                .font(.caption).foregroundStyle(.secondary)
        case .showChooser:
            Text("Always shows the chooser for these links, even in “Use rules” mode.").foregroundStyle(.secondary)
        case .block:
            Text("Matching links are silently dropped — useful for tracking or telemetry links.").foregroundStyle(.secondary)
        }
    }
}
