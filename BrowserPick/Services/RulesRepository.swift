import BrowserPickCore
import Foundation
import Observation
import OSLog

/// Owns the rule list, keeps a compiled engine in sync and persists `rules.json` atomically off the main thread.
@Observable
final class RulesRepository {
    private(set) var engine = RulesEngine.empty
    private(set) var conflicts: [UUID: ShadowDetector.Conflict] = [:]
    private(set) var loadError: String?

    var rules: [Rule] = [] {
        didSet {
            guard rules != oldValue else { return }
            rebuild()
            scheduleSave()
        }
    }

    @ObservationIgnored private let store: JSONFileStore
    /// Created after loading: it refuses to write over a file that couldn't be read.
    @ObservationIgnored private var writer: RulesWriter
    @ObservationIgnored private var loading = false

    static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appending(path: "BrowserPick", directoryHint: .isDirectory).appending(path: "rules.json")
    }

    init(url: URL = RulesRepository.defaultURL) {
        store = JSONFileStore(url: url)
        writer = RulesWriter(store: store)
        load()
        if loadError != nil { writer = RulesWriter(store: store, isProtected: true) }
    }

    /// Synchronous by design: this small file is one of the two stores read at launch (§8).
    private func load() {
        loading = true
        defer { loading = false }
        do {
            if let data = try store.read() {
                rules = try RulesDocument.decode(data).rules
            }
        } catch let error as RulesDocument.LoadError {
            loadError = switch error {
            case .newerSchema(let version): "rules.json was written by a newer BrowserPick (schema \(version)); it was left untouched."
            case .unreadable, .wrongFormat: "rules.json could not be read; it was left untouched."
            }
            Log.rules.error("Failed to load rules: \(String(describing: error), privacy: .public)")
        } catch {
            loadError = error.localizedDescription
        }
        rebuild()
    }

    private func rebuild() {
        engine = RulesEngine(rules: rules)
        conflicts = Dictionary(ShadowDetector.conflicts(in: rules).map { ($0.shadowed, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private func scheduleSave() {
        guard !loading, loadError == nil else { return }
        let document = RulesDocument(rules: rules)
        Task { await save(document) }
    }

    // MARK: - Mutations

    func add(_ rule: Rule) { rules.append(rule) }

    func insertAtTop(_ rule: Rule) { rules.insert(rule, at: 0) }

    func update(_ rule: Rule) {
        guard let index = rules.firstIndex(where: { $0.id == rule.id }) else { return }
        rules[index] = rule
    }

    func remove(ids: Set<UUID>) { rules.removeAll { ids.contains($0.id) } }

    func duplicate(_ id: UUID) {
        guard let index = rules.firstIndex(where: { $0.id == id }) else { return }
        rules.insert(rules[index].duplicated(), at: index + 1)
    }

    func move(from source: IndexSet, to destination: Int) { rules.move(fromOffsets: source, toOffset: destination) }

    func setEnabled(_ id: UUID, _ enabled: Bool) {
        guard let index = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[index].isEnabled = enabled
    }

    /// Replaces an existing rule with the same single domain condition, or adds a new one at the top.
    func upsertDomainRule(host: String, target: BrowserTarget, origin: Rule.Origin) {
        if let index = rules.firstIndex(where: { $0.conditions == [.domain(host)] && $0.action.kind == .openBrowser }) {
            rules[index].action = .open(target)
            rules[index].isEnabled = true
        } else {
            insertAtTop(.domain(host, opensIn: target, origin: origin))
        }
    }

    func upsertSourceRule(bundleID: String, name: String?, target: BrowserTarget) {
        if let index = rules.firstIndex(where: { $0.conditions == [.sourceApp(bundleID, name: name)] }) {
            rules[index].action = .open(target)
            rules[index].isEnabled = true
        } else {
            add(.sourceApp(bundleID: bundleID, name: name, opensIn: target))
        }
    }

    /// Rules that point at a browser which is no longer installed.
    func staleRuleIDs(installed: Set<String>) -> Set<UUID> {
        Set(rules.filter { rule in
            guard rule.action.kind == .openBrowser, let id = rule.action.target?.bundleID, !id.isEmpty else { return false }
            return !installed.contains(id)
        }.map(\.id))
    }

    func deleteFile() throws {
        try store.delete()
        // Whatever couldn't be read is gone now, so new rules can be saved again.
        writer = RulesWriter(store: store)
        loadError = nil
    }

    func flush() async {
        await save(RulesDocument(rules: rules))
    }

    private func save(_ document: RulesDocument) async {
        do {
            try await writer.write(document)
        } catch {
            Log.rules.error("Failed to save rules: \(error.localizedDescription, privacy: .public)")
        }
    }
}
