import AppKit
import BrowserPickCore

/// Imports a `.browserpickrules` file opened with BrowserPick (double-click, `open -a`, drag onto the icon).
/// Always asks first, so another app can't add routing rules behind the user's back.
enum RulesImporter {
    static func isRulesFile(_ url: URL) -> Bool {
        url.isFileURL && url.pathExtension.lowercased() == RulesExport.fileExtension
    }

    static func confirmAndImport(_ url: URL, into repository: RulesRepository, browsers: BrowserDiscovery) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let alert = NSAlert()
        let imported: [Rule]
        do {
            imported = try RulesExport.decode(try Data(contentsOf: url)).rules
        } catch {
            alert.alertStyle = .warning
            alert.messageText = String(localized: "“\(url.lastPathComponent)” isn't a BrowserPick rules file")
            alert.informativeText = String(localized: "It may be damaged or from a newer version of BrowserPick.")
            NSApp.activate()
            alert.runModal()
            return
        }
        guard !imported.isEmpty else { return }

        alert.messageText = String(localized: "Add \(imported.count) rules from “\(url.lastPathComponent)”?")
        let lines = imported.prefix(8).map { rule in "• \(rule.name) → \(describe(rule.action, browsers))" }
        let more = imported.count > 8 ? "\n" + String(localized: "…and \(imported.count - 8) more") : ""
        alert.informativeText = lines.joined(separator: "\n") + more
            + "\n\n" + String(localized: "They're added after your existing rules. You can edit or remove them in Settings › Rules.")
        alert.addButton(withTitle: String(localized: "Add Rules"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        repository.rules = RulesExport.merge(imported, into: repository.rules)
        HUD.shared.show(String(localized: "Added \(imported.count) rules"), symbol: "checklist")
    }

    private static func describe(_ action: RuleAction, _ browsers: BrowserDiscovery) -> String {
        switch action.kind {
        case .openBrowser: browsers.name(for: action.target?.bundleID ?? "")
        case .showChooser: String(localized: "always ask")
        case .rewrite: String(localized: "rewrite the link")
        case .block: String(localized: "ignore")
        }
    }
}
