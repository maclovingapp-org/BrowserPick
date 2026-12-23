import Foundation

public enum BrowserEngine: String, Codable, Sendable {
    case webkit
    case chromium
    case gecko
    case other
}

/// Static knowledge about a browser that discovery through LaunchServices cannot provide.
public struct KnownBrowser: Hashable, Sendable {
    public let bundleID: String
    public let name: String
    public let engine: BrowserEngine
    /// Command-line flag that opens a private window, if the browser honours one.
    public let privateFlag: String?
    /// What the browser calls its private mode ("Incognito", "Private", "InPrivate").
    public let privateLabel: String
    /// Folder inside `~/Library/Application Support` holding `Local State` / `profiles.ini`.
    public let profileFolder: String?
    /// True when every window is already private (Tor Browser).
    public let alwaysPrivate: Bool

    public var supportsPrivateWindows: Bool { privateFlag != nil }
    public var supportsProfiles: Bool { profileFolder != nil }

    init(
        _ bundleID: String,
        _ name: String,
        _ engine: BrowserEngine,
        privateFlag: String? = nil,
        privateLabel: String = "Private",
        profileFolder: String? = nil,
        alwaysPrivate: Bool = false
    ) {
        self.bundleID = bundleID
        self.name = name
        self.engine = engine
        self.privateFlag = privateFlag
        self.privateLabel = privateLabel
        self.profileFolder = profileFolder
        self.alwaysPrivate = alwaysPrivate
    }
}

public enum BrowserCatalog {
    static let incognito = "--incognito"
    static let privateWindow = "--private-window"

    /// Curated table of browsers. Order is only a tie-breaker for the default display order.
    public static let known: [KnownBrowser] = [
        KnownBrowser("com.apple.Safari", "Safari", .webkit),
        KnownBrowser("com.apple.SafariTechnologyPreview", "Safari Technology Preview", .webkit),
        KnownBrowser("com.google.Chrome", "Google Chrome", .chromium,
                     privateFlag: incognito, privateLabel: "Incognito", profileFolder: "Google/Chrome"),
        KnownBrowser("com.google.Chrome.beta", "Google Chrome Beta", .chromium,
                     privateFlag: incognito, privateLabel: "Incognito", profileFolder: "Google/Chrome Beta"),
        KnownBrowser("com.google.Chrome.dev", "Google Chrome Dev", .chromium,
                     privateFlag: incognito, privateLabel: "Incognito", profileFolder: "Google/Chrome Dev"),
        KnownBrowser("com.google.Chrome.canary", "Google Chrome Canary", .chromium,
                     privateFlag: incognito, privateLabel: "Incognito", profileFolder: "Google/Chrome Canary"),
        KnownBrowser("org.chromium.Chromium", "Chromium", .chromium,
                     privateFlag: incognito, privateLabel: "Incognito", profileFolder: "Chromium"),
        KnownBrowser("company.thebrowser.Browser", "Arc", .chromium, privateFlag: incognito, privateLabel: "Incognito"),
        KnownBrowser("company.thebrowser.dia", "Dia", .chromium, privateFlag: incognito, privateLabel: "Incognito"),
        KnownBrowser("com.brave.Browser", "Brave Browser", .chromium,
                     privateFlag: incognito, privateLabel: "Private", profileFolder: "BraveSoftware/Brave-Browser"),
        KnownBrowser("com.brave.Browser.beta", "Brave Browser Beta", .chromium,
                     privateFlag: incognito, privateLabel: "Private", profileFolder: "BraveSoftware/Brave-Browser-Beta"),
        KnownBrowser("com.brave.Browser.nightly", "Brave Browser Nightly", .chromium,
                     privateFlag: incognito, privateLabel: "Private", profileFolder: "BraveSoftware/Brave-Browser-Nightly"),
        KnownBrowser("com.microsoft.edgemac", "Microsoft Edge", .chromium,
                     privateFlag: "--inprivate", privateLabel: "InPrivate", profileFolder: "Microsoft Edge"),
        KnownBrowser("com.microsoft.edgemac.Beta", "Microsoft Edge Beta", .chromium,
                     privateFlag: "--inprivate", privateLabel: "InPrivate", profileFolder: "Microsoft Edge Beta"),
        KnownBrowser("com.microsoft.edgemac.Dev", "Microsoft Edge Dev", .chromium,
                     privateFlag: "--inprivate", privateLabel: "InPrivate", profileFolder: "Microsoft Edge Dev"),
        KnownBrowser("com.microsoft.edgemac.Canary", "Microsoft Edge Canary", .chromium,
                     privateFlag: "--inprivate", privateLabel: "InPrivate", profileFolder: "Microsoft Edge Canary"),
        KnownBrowser("com.vivaldi.Vivaldi", "Vivaldi", .chromium,
                     privateFlag: incognito, privateLabel: "Private", profileFolder: "Vivaldi"),
        KnownBrowser("com.operasoftware.Opera", "Opera", .chromium, privateFlag: "--private", privateLabel: "Private"),
        KnownBrowser("com.operasoftware.OperaGX", "Opera GX", .chromium, privateFlag: "--private", privateLabel: "Private"),
        KnownBrowser("org.mozilla.firefox", "Firefox", .gecko, privateFlag: privateWindow, profileFolder: "Firefox"),
        KnownBrowser("org.mozilla.firefoxdeveloperedition", "Firefox Developer Edition", .gecko,
                     privateFlag: privateWindow, profileFolder: "Firefox"),
        KnownBrowser("org.mozilla.nightly", "Firefox Nightly", .gecko, privateFlag: privateWindow, profileFolder: "Firefox"),
        KnownBrowser("app.zen-browser.zen", "Zen", .gecko, privateFlag: privateWindow, profileFolder: "zen"),
        KnownBrowser("net.waterfox.waterfox", "Waterfox", .gecko, privateFlag: privateWindow, profileFolder: "Waterfox"),
        KnownBrowser("io.gitlab.librewolf-community", "LibreWolf", .gecko, privateFlag: privateWindow, profileFolder: "librewolf"),
        KnownBrowser("org.torproject.torbrowser", "Tor Browser", .gecko, alwaysPrivate: true),
        KnownBrowser("com.kagi.kagimacOS", "Orion", .webkit),
        KnownBrowser("com.duckduckgo.macos.browser", "DuckDuckGo", .webkit),
        KnownBrowser("com.sigmaos.sigmaos.macos", "SigmaOS", .webkit),
        KnownBrowser("com.electron.min", "Min", .chromium)
    ]

    static let index: [String: KnownBrowser] = Dictionary(
        known.map { ($0.bundleID.lowercased(), $0) },
        uniquingKeysWith: { first, _ in first }
    )

    public static func lookup(_ bundleID: String) -> KnownBrowser? {
        index[bundleID.lowercased()]
    }

    public static func engine(for bundleID: String) -> BrowserEngine {
        lookup(bundleID)?.engine ?? .other
    }

    /// Suggested initial position for a browser in the chooser (lower first).
    public static func defaultRank(of bundleID: String) -> Int {
        known.firstIndex { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame } ?? known.count
    }
}
