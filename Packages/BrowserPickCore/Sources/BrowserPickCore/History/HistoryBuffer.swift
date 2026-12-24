import Foundation

public struct HistoryEntry: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var url: URL
    public var host: String
    public var browserBundleID: String
    public var browserName: String
    public var sourceBundleID: String?
    public var sourceName: String?
    public var ruleName: String?

    public init(
        id: UUID = UUID(),
        date: Date = Date(),
        url: URL,
        browserBundleID: String,
        browserName: String,
        sourceBundleID: String? = nil,
        sourceName: String? = nil,
        ruleName: String? = nil
    ) {
        self.id = id
        self.date = date
        self.url = url
        self.host = url.host(percentEncoded: false) ?? url.absoluteString
        self.browserBundleID = browserBundleID
        self.browserName = browserName
        self.sourceBundleID = sourceBundleID
        self.sourceName = sourceName
        self.ruleName = ruleName
    }
}

public enum HistoryRetention: String, Codable, CaseIterable, Sendable {
    case forever
    case day
    case week
    case month

    public var title: String {
        switch self {
        case .forever: "Keep last 200"
        case .day: "24 hours"
        case .week: "7 days"
        case .month: "30 days"
        }
    }

    public var interval: TimeInterval? {
        switch self {
        case .forever: nil
        case .day: 86_400
        case .week: 7 * 86_400
        case .month: 30 * 86_400
        }
    }
}

/// Newest-first ring buffer of opened links (opt-in history).
public struct HistoryBuffer: Codable, Hashable, Sendable {
    public static let defaultCapacity = 200

    public private(set) var entries: [HistoryEntry]
    public let capacity: Int

    public init(entries: [HistoryEntry] = [], capacity: Int = HistoryBuffer.defaultCapacity) {
        self.capacity = max(1, capacity)
        self.entries = Array(entries.prefix(self.capacity))
    }

    public mutating func append(_ entry: HistoryEntry) {
        entries.insert(entry, at: 0)
        if entries.count > capacity { entries.removeLast(entries.count - capacity) }
    }

    /// Drops entries older than the retention period. Returns true when any were dropped.
    @discardableResult
    public mutating func purge(_ retention: HistoryRetention, now: Date = Date()) -> Bool {
        guard let interval = retention.interval else { return false }
        let cutoff = now.addingTimeInterval(-interval)
        let count = entries.count
        entries.removeAll { $0.date < cutoff }
        return entries.count != count
    }

    public mutating func removeAll() {
        entries.removeAll()
    }

    public func search(_ query: String) -> [HistoryEntry] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return entries }
        return entries.filter { entry in
            entry.url.absoluteString.localizedCaseInsensitiveContains(needle)
                || entry.browserName.localizedCaseInsensitiveContains(needle)
                || (entry.sourceName?.localizedCaseInsensitiveContains(needle) ?? false)
        }
    }

    public func recent(_ count: Int) -> [HistoryEntry] {
        Array(entries.prefix(count))
    }
}
