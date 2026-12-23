import AppKit
import UniformTypeIdentifiers

/// Extracts web URLs from drags, pasteboards and plain text.
enum DropSupport {
    static let pasteboardTypes: [NSPasteboard.PasteboardType] = [.URL, .fileURL, .string]

    static func urls(from pasteboard: NSPasteboard) -> [URL] {
        var result: [URL] = []
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] {
            result += urls
        }
        if result.isEmpty, let text = pasteboard.string(forType: .string) {
            result += urls(in: text)
        }
        return result
    }

    /// Finds http(s) links in free text.
    static func urls(in text: String) -> [URL] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme), url.host() != nil {
            return [url]
        }
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        return detector.matches(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)).compactMap { match in
            guard let url = match.url, let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else { return nil }
            return url
        }
    }

    /// SwiftUI drop support: resolves URLs from item providers on the main actor.
    static func loadURLs(from providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
        Task {
            var urls: [URL] = []
            for provider in providers {
                if provider.canLoadObject(ofClass: URL.self), let url = try? await provider.loadURL() {
                    urls.append(url)
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                          let text = try? await provider.loadText() {
                    urls += Self.urls(in: text)
                }
            }
            if !urls.isEmpty { completion(urls) }
        }
    }
}

private extension NSItemProvider {
    func loadURL() async throws -> URL? {
        try await withCheckedThrowingContinuation { continuation in
            _ = loadObject(ofClass: URL.self) { url, error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume(returning: url) }
            }
        }
    }

    func loadText() async throws -> String? {
        try await withCheckedThrowingContinuation { continuation in
            _ = loadObject(ofClass: NSString.self) { string, error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume(returning: string as? String) }
            }
        }
    }
}
