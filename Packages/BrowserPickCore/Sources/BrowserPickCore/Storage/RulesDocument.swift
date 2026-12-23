import Foundation

/// On-disk representation of `rules.json`. `schemaVersion` drives migrations.
public struct RulesDocument: Codable, Hashable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var rules: [Rule]

    public init(rules: [Rule], schemaVersion: Int = RulesDocument.currentSchemaVersion) {
        self.schemaVersion = schemaVersion
        self.rules = rules
    }

    public enum LoadError: Error, Equatable, Sendable {
        case unreadable
        case newerSchema(Int)
        case wrongFormat
    }

    /// Decodes and migrates any supported historical shape:
    /// - schema 0 (pre-release builds): a bare JSON array of rules;
    /// - schema 1: `{ "schemaVersion": 1, "rules": [...] }`.
    public static func decode(_ data: Data) throws(LoadError) -> RulesDocument {
        let decoder = JSONDecoder()
        if let bare = try? decoder.decode([Rule].self, from: data) {
            return RulesDocument(rules: bare)
        }
        struct Header: Decodable { let schemaVersion: Int? }
        guard let header = try? decoder.decode(Header.self, from: data) else { throw .unreadable }
        let version = header.schemaVersion ?? 0
        if version > currentSchemaVersion { throw .newerSchema(version) }
        guard var document = try? decoder.decode(RulesDocument.self, from: data) else { throw .unreadable }
        document.schemaVersion = currentSchemaVersion
        return document
    }

    public func encoded() throws -> Data {
        try Self.encoder.encode(self)
    }

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
}

/// The `.browserpickrules` export format.
public struct RulesExport: Codable, Hashable, Sendable {
    public static let formatIdentifier = "com.macloving.browserpick.rules"
    public static let fileExtension = "browserpickrules"

    public var format: String
    public var schemaVersion: Int
    public var exportedAt: Date
    public var rules: [Rule]

    public init(rules: [Rule], exportedAt: Date = Date()) {
        self.format = Self.formatIdentifier
        self.schemaVersion = RulesDocument.currentSchemaVersion
        self.exportedAt = exportedAt
        self.rules = rules
    }

    public func encoded() throws -> Data {
        try RulesDocument.encoder.encode(self)
    }

    public static func decode(_ data: Data) throws(RulesDocument.LoadError) -> RulesExport {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let export = try? decoder.decode(RulesExport.self, from: data) {
            guard export.format == formatIdentifier else { throw .wrongFormat }
            if export.schemaVersion > RulesDocument.currentSchemaVersion { throw .newerSchema(export.schemaVersion) }
            return export
        }
        // Also accept a raw rules.json document.
        let document = try RulesDocument.decode(data)
        return RulesExport(rules: document.rules)
    }

    /// Appends imported rules to `existing`, giving any duplicate identifiers fresh ones.
    public static func merge(_ imported: [Rule], into existing: [Rule]) -> [Rule] {
        var seen = Set(existing.map(\.id))
        var result = existing
        for var rule in imported {
            if seen.contains(rule.id) { rule.id = UUID() }
            seen.insert(rule.id)
            result.append(rule)
        }
        return result
    }
}

/// Minimal atomic JSON file persistence.
public struct JSONFileStore: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func read() throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    public func write(_ data: Data) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic])
    }

    public func delete() throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.removeItem(at: url)
    }
}
