import Foundation

public struct BrowserProfile: Codable, Hashable, Identifiable, Sendable {
    /// Chromium profile directory ("Default", "Profile 1") or Firefox profile name.
    public let id: String
    public let name: String
    /// Hex colour such as "#3367D6", when the browser records one.
    public let colorHex: String?
    public let isDefault: Bool

    public init(id: String, name: String, colorHex: String? = nil, isDefault: Bool = false) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.isDefault = isDefault
    }
}

/// Parses Chromium's `Local State` JSON. Only profile names and colours are read.
public enum ChromiumProfiles {
    public static let fileName = "Local State"

    public static func parse(_ data: Data) -> [BrowserProfile] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profile = root["profile"] as? [String: Any],
              let cache = profile["info_cache"] as? [String: Any] else { return [] }
        let lastUsed = profile["last_used"] as? String
        var profiles: [BrowserProfile] = cache.compactMap { directory, value in
            guard let info = value as? [String: Any] else { return nil }
            let name = (info["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? (info["gaia_name"] as? String) ?? directory
            let color = (info["profile_highlight_color"] as? NSNumber).map { hex(argb: $0.int64Value) }
                ?? (info["default_avatar_fill_color"] as? NSNumber).map { hex(argb: $0.int64Value) }
            return BrowserProfile(id: directory, name: name, colorHex: color, isDefault: directory == (lastUsed ?? "Default"))
        }
        let order = profile["profiles_order"] as? [String] ?? []
        profiles.sort { lhs, rhs in
            let li = order.firstIndex(of: lhs.id) ?? Int.max
            let ri = order.firstIndex(of: rhs.id) ?? Int.max
            if li != ri { return li < ri }
            if lhs.id == "Default" { return true }
            if rhs.id == "Default" { return false }
            return lhs.id.localizedStandardCompare(rhs.id) == .orderedAscending
        }
        return profiles
    }

    /// Chromium stores colours as signed 32-bit ARGB integers.
    static func hex(argb: Int64) -> String {
        let value = UInt32(truncatingIfNeeded: argb)
        return String(format: "#%06X", value & 0xFFFFFF)
    }
}

/// Parses Firefox-family `profiles.ini`.
public enum FirefoxProfiles {
    public static let fileName = "profiles.ini"

    public static func parse(_ text: String) -> [BrowserProfile] {
        var sections: [(name: String, values: [String: String])] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix(";") || line.hasPrefix("#") { continue }
            if line.hasPrefix("["), line.hasSuffix("]") {
                sections.append((String(line.dropFirst().dropLast()), [:]))
            } else if let equals = line.firstIndex(of: "="), !sections.isEmpty {
                let key = line[..<equals].trimmingCharacters(in: .whitespaces)
                let value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
                sections[sections.count - 1].values[key] = value
            }
        }
        // Newer Firefox marks the default in an [Install…] section by path.
        let installDefaults = Set(sections.filter { $0.name.hasPrefix("Install") }.compactMap { $0.values["Default"] })
        return sections.compactMap { section in
            guard section.name.hasPrefix("Profile"), let name = section.values["Name"] else { return nil }
            let path = section.values["Path"] ?? ""
            let isDefault = section.values["Default"] == "1" || installDefaults.contains(path)
            return BrowserProfile(id: name, name: name, isDefault: isDefault)
        }
    }
}
