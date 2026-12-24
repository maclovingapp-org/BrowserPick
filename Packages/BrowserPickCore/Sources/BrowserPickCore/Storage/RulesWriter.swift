import Foundation

/// Serialises writes so they never block the main thread and never interleave.
public actor RulesWriter {
    let store: JSONFileStore
    /// Set when the file on disk couldn't be read: it then still holds the user's rules, so it is never overwritten.
    let isProtected: Bool

    public init(store: JSONFileStore, isProtected: Bool = false) {
        self.store = store
        self.isProtected = isProtected
    }

    public func write(_ document: RulesDocument) throws {
        guard !isProtected else { return }
        try store.write(try document.encoded())
    }
}
