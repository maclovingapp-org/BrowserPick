import BrowserPickCore
import Foundation
import Observation

/// Opt-in local history (off by default). A compact JSON ring buffer in the sandbox container.
/// Nothing is loaded or written while history is off.
@Observable
final class HistoryRepository {
    private(set) var buffer = HistoryBuffer()
    @ObservationIgnored private let store: JSONFileStore
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private let writer: HistoryWriter

    static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "BrowserPick", directoryHint: .isDirectory)
            .appending(path: "history.json")
    }

    init(settings: AppSettings, url: URL = HistoryRepository.defaultURL) {
        self.settings = settings
        self.store = JSONFileStore(url: url)
        self.writer = HistoryWriter(store: store)
    }

    var entries: [HistoryEntry] { buffer.entries }

    /// Lazily loads the file the first time history is needed.
    func loadIfNeeded() {
        guard settings.historyEnabled, !loaded else { return }
        loaded = true
        if let data = try? store.read(), let decoded = try? JSONDecoder().decode(HistoryBuffer.self, from: data) {
            buffer = decoded
        }
        purge()
    }

    func record(_ entry: HistoryEntry) {
        guard settings.historyEnabled else { return }
        loadIfNeeded()
        buffer.append(entry)
        buffer.purge(settings.historyRetention)
        save()
    }

    /// Applies the retention period to the file too, not only to what's in memory.
    private func purge() {
        if buffer.purge(settings.historyRetention) { save() }
    }

    /// True when there is anything to clear, including a file left from before history was turned off.
    var canClear: Bool {
        !buffer.entries.isEmpty || FileManager.default.fileExists(atPath: store.url.path)
    }

    func clear() {
        buffer.removeAll()
        Task { await writer.delete() }
    }

    private func save() {
        let snapshot = buffer
        Task { await writer.write(snapshot) }
    }
}

actor HistoryWriter {
    let store: JSONFileStore

    init(store: JSONFileStore) {
        self.store = store
    }

    func write(_ buffer: HistoryBuffer) {
        guard let data = try? JSONEncoder().encode(buffer) else { return }
        try? store.write(data)
    }

    func delete() {
        try? store.delete()
    }
}
