import Foundation

/// Decides which of the URLs macOS hands over BrowserPick will open.
public enum IncomingLink {
    /// Far bigger than any real `.webloc` file.
    static let maximumWeblocSize = 1 << 20

    /// Accepts http(s) links, local HTML files and `.webloc` files; rejects everything else.
    public static func normalize(_ url: URL) -> URL? {
        guard url.isFileURL, url.pathExtension.lowercased() == "webloc" else { return direct(url) }
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= maximumWeblocSize,
              let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let string = plist["URL"] as? String, let target = URL(string: string) else { return nil }
        // A .webloc that points to another one is refused: it could point back to itself.
        return direct(target)
    }

    private static func direct(_ url: URL) -> URL? {
        switch url.scheme?.lowercased() {
        case "http", "https": url
        case "file": ["html", "htm", "xhtml", "shtml"].contains(url.pathExtension.lowercased()) ? url : nil
        default: nil
        }
    }
}
