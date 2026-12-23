import AppKit
import BrowserPickCore
import Observation

/// One link waiting in the chooser.
struct PendingLink: Identifiable, Hashable {
    let id = UUID()
    /// The URL as it arrived.
    let original: URL
    /// The URL that will be opened (after cleaning / rewrite rules).
    var url: URL
    /// Set when link cleaning changed the URL, for the before → after header.
    var cleaning: CleaningResult?
    let source: SourceApp?

    var host: String {
        url.host(percentEncoded: false).map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 } ?? url.absoluteString
    }

    var ruleHost: String? {
        HostNormalizer.host(of: url).map { _ in host.lowercased() }
    }
}

enum RememberChoice: Hashable {
    case once
    case domain
    case source
}

/// State for the chooser panel. Views read it; `ChooserController` mutates it.
@Observable
final class ChooserModel {
    enum Page: Hashable { case browsers, shortcuts }

    var links: [PendingLink] = []
    var browsers: [Browser] = []
    var fallbackID: String?
    var selection = 0
    var page: Page = .browsers
    var rememberExpanded = false
    var remember: RememberChoice = .once
    /// Browser whose secondary actions (private window, profiles, share…) are showing.
    var optionsFor: String?
    var notice: String?
    var presentationID = UUID()
    var copiedMessage: String?

    // Auto-dismiss countdown.
    var countdownSeconds: Int?
    var countdownProgress: Double = 1
    var isHovering = false

    var primary: PendingLink? { links.first }
    var source: SourceApp? { links.first?.source }
    var columns: Int { browsers.count > 6 ? min(6, Int((Double(browsers.count) / 2).rounded(.up))) : max(browsers.count, 1) }

    var fallbackIndex: Int? {
        guard let fallbackID else { return nil }
        return browsers.firstIndex { $0.id == fallbackID }
    }

    var selectedBrowser: Browser? {
        browsers.indices.contains(selection) ? browsers[selection] : nil
    }

    var optionsBrowser: Browser? {
        optionsFor.flatMap { id in browsers.first { $0.id == id } }
    }

    func moveSelection(by delta: Int) {
        guard !browsers.isEmpty else { return }
        selection = (selection + delta + browsers.count) % browsers.count
    }

    func cycleRemember(forward: Bool) {
        var choices: [RememberChoice] = [.once]
        if primary?.ruleHost != nil { choices.append(.domain) }
        if source != nil { choices.append(.source) }
        guard let index = choices.firstIndex(of: remember) else { remember = .once; return }
        remember = choices[(index + (forward ? 1 : choices.count - 1)) % choices.count]
    }
}
