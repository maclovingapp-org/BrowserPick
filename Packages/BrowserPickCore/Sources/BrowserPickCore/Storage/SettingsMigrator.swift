import Foundation

/// Abstracts `UserDefaults` so settings migrations are testable.
public protocol KeyValueStore: AnyObject {
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
    func removeObject(forKey key: String)
}

extension UserDefaults: KeyValueStore {}

/// In-memory store for tests and previews.
public final class MemoryKeyValueStore: KeyValueStore {
    public private(set) var values: [String: Any]

    public init(_ values: [String: Any] = [:]) {
        self.values = values
    }

    public func object(forKey key: String) -> Any? { values[key] }
    public func set(_ value: Any?, forKey key: String) { values[key] = value }
    public func removeObject(forKey key: String) { values[key] = nil }
}

/// Upgrades stored preferences between schema versions.
public enum SettingsMigrator {
    public static let versionKey = "settingsSchemaVersion"
    public static let currentVersion = 2

    /// Runs every pending migration and records the new version. Returns the versions applied.
    @discardableResult
    public static func migrate(_ store: KeyValueStore) -> [Int] {
        var version = store.object(forKey: versionKey) as? Int ?? (store.object(forKey: "askEveryTime") == nil ? currentVersion : 0)
        var applied: [Int] = []
        while version < currentVersion {
            version += 1
            switch version {
            case 1: migrateTo1(store)
            case 2: migrateTo2(store)
            default: break
            }
            applied.append(version)
        }
        store.set(currentVersion, forKey: versionKey)
        return applied
    }

    /// v0 (pre-release) stored a Bool `askEveryTime`; v1 uses the `routingMode` enum.
    static func migrateTo1(_ store: KeyValueStore) {
        if let ask = store.object(forKey: "askEveryTime") as? Bool {
            store.set(ask ? RoutingMode.askAlways.rawValue : RoutingMode.useRules.rawValue, forKey: "routingMode")
            store.removeObject(forKey: "askEveryTime")
        }
    }

    /// v2 split the single `autoDismiss` seconds value into an enable flag plus duration.
    static func migrateTo2(_ store: KeyValueStore) {
        if let seconds = store.object(forKey: "autoDismiss") as? Int {
            store.set(seconds > 0, forKey: "autoDismissEnabled")
            store.set(max(3, min(15, seconds == 0 ? 8 : seconds)), forKey: "autoDismissSeconds")
            store.removeObject(forKey: "autoDismiss")
        }
    }
}
