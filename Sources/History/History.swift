import Foundation

struct Entry: Codable, Identifiable, Hashable {
    var id: String
    var date: Date
    var text: String
    /// The transcript before rewriting and replacements.
    var raw: String
    var mode: String
    var app: String?
    var appName: String?
    /// The name of the transcribed file, for a file rather than a dictation.
    var file: String? = nil
    var seconds: Double

    var folder: URL { Paths.history.appendingPathComponent(id, isDirectory: true) }
    var audio: URL { folder.appendingPathComponent("audio.wav") }
}

/// Writes, retention and index mutations run in order. Readers take a copy-on-write snapshot and do
/// their file I/O outside the queue, so even a search with no matches can't block a save or quit.
final class History: @unchecked Sendable {
    static let shared = History(directory: Paths.history, cache: Paths.downloads.deletingLastPathComponent()
        .appendingPathComponent("HistoryCounts.plist"))
    static let changed = Notification.Name("tinywhisper.history.changed")
    private let queue = DispatchQueue(label: "tinywhisper.history", qos: .utility)
    private let directory: URL
    private let cache: URL
    private var index: HistoryIndex?
    private var revision = 0
    private var indexedDirectoryDate: Date?
    private var retention = (days: 0, keepAudio: true)
    private var nextExpiry = Date.distantFuture

    init(directory: URL, cache: URL) {
        self.directory = directory
        self.cache = cache
    }

    private func folder(_ id: String) -> URL { directory.appendingPathComponent(id, isDirectory: true) }

    func setRetention(days: Int, keepAudio: Bool) {
        queue.async { [self] in
            retention = (days, keepAudio)
            if prune() { notify() }
        }
    }

    func add(_ entry: Entry, audio: WAV.Recording?) {
        queue.async { [self] in
            checkDirectory()
            let dir = folder(entry.id)
            let fm = FileManager.default
            do {
                try fm.createDirectory(at: directory, withIntermediateDirectories: true)
                try fm.createDirectory(at: dir, withIntermediateDirectories: false)
            } catch { return }
            do {
                if retention.keepAudio, let audio { try audio.write(to: dir.appendingPathComponent("audio.wav")) }
                try write(entry, in: dir)
            } catch {
                try? fm.removeItem(at: dir)
                return
            }
            index?.add(entry, folder: dir)
            let now = Date()
            if now >= nextExpiry {
                _ = prune()
            } else if retention.days > 0 {
                nextExpiry = min(nextExpiry, now.addingTimeInterval(Double(retention.days) * 86400))
            }
            notify()
        }
    }

    /// A transcript deleted while being retranscribed stays deleted.
    func update(_ entry: Entry, done: @escaping (Bool) -> Void) {
        queue.async { [self] in
            checkDirectory()
            let dir = folder(entry.id)
            let ok = FileManager.default.fileExists(atPath: dir.appendingPathComponent("entry.json").path)
                && (try? write(entry, in: dir)) != nil
            if ok {
                index?.remove(entry.id)
                index?.add(entry, folder: dir)
                notify()
            }
            DispatchQueue.main.async { done(ok) }
        }
    }

    func delete(_ item: Item) {
        queue.async { [self] in
            checkDirectory()
            let dir = folder(item.id)
            do { try FileManager.default.removeItem(at: dir) }
            catch { if FileManager.default.fileExists(atPath: dir.path) { return } }
            index?.remove(item.id)
            notify()
        }
    }

    /// Only a small preview lives in a view, even for an hours-long transcribed file.
    struct Item: Identifiable {
        let id: String
        let date: Date
        let text: String
        let mode: String
        let app: String?
        let appName: String?
        let file: String?
        let seconds: Double
        let hasAudio: Bool
        let hasOriginal: Bool
        let folder: URL
        var audio: URL { folder.appendingPathComponent("audio.wav") }

        init(_ entry: Entry, folder: URL) {
            id = entry.id
            date = entry.date
            let prefix = entry.text.prefix(1200)
            text = prefix.endIndex == entry.text.endIndex ? entry.text : String(prefix) + "…"
            mode = entry.mode
            app = entry.app
            appName = entry.appName
            file = entry.file
            seconds = entry.seconds
            hasOriginal = entry.text != entry.raw
            self.folder = folder
            hasAudio = FileManager.default.fileExists(atPath: folder.appendingPathComponent("audio.wav").path)
        }
    }

    struct Page {
        var items: [Item] = []
        var totals = HistoryIndex.Totals()
        var number = 0
        var hasMore = false
    }

    /// Search state belongs to the window. Keep only the positions of hits and resume at the next
    /// unexamined record when paging. A change to the archive invalidates those positions.
    actor Search {
        private var revision = -1
        private var query = ""
        private var hits: [Int] = []
        private var scanned = 0

        fileprivate func matches(_ text: String, through limit: Int, records: [HistoryIndex.Record],
                                 revision: Int, history: History) throws -> [Int] {
            if query != text || self.revision != revision {
                self.revision = revision
                query = text
                hits = []
                scanned = 0
            }
            while hits.count < limit, scanned < records.count {
                try Task.checkCancellation()
                let i = records.count - 1 - scanned
                if history.read(records[i].id)?.text.localizedCaseInsensitiveContains(text) == true {
                    hits.append(i)
                }
                scanned += 1
            }
            return hits
        }
    }

    /// Before counts are available, use the timestamped folder names to show just the newest
    /// previews. The index supplies the exact UTC order (including across time zone changes).
    func preview(size: Int = 20) async throws -> Page? {
        try Task.checkCancellation()
        guard await serialized({ self.index == nil }),
              let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path),
              names.count > size else { return nil }
        var result = Page()
        for id in names.sorted(by: >) where !id.hasPrefix(".") {
            try Task.checkCancellation()
            guard let entry = read(id) else { continue }
            result.items.append(Item(entry, folder: folder(id)))
            if result.items.count == size { break }
        }
        return result
    }

    func page(_ number: Int = 0, size: Int = 20, query: String = "", search: Search? = nil) async throws -> Page {
        try Task.checkCancellation()
        let (snapshot, version) = try await snapshot()
        try Task.checkCancellation()
        let hits = query.isEmpty ? nil : try await (search ?? Search()).matches(query, through: (number + 1) * size + 1,
            records: snapshot.records, revision: version, history: self)
        let count = hits?.count ?? snapshot.records.count
        let page = min(number, max(0, count - 1) / size)
        let end = min(count, (page + 1) * size)
        var result = Page(totals: snapshot.totals, number: page, hasMore: end < count)
        for offset in (page * size)..<end {
            try Task.checkCancellation()
            let i = hits?[offset] ?? (count - 1 - offset)
            let id = snapshot.records[i].id
            if let entry = read(id) { result.items.append(Item(entry, folder: folder(id))) }
        }
        return result
    }

    /// Skip file imports and read the complete text, even when the preview was truncated.
    func lastDictation() async throws -> String? {
        let (snapshot, _) = try await snapshot()
        guard let record = snapshot.records.last(where: { $0.seconds != nil }) else { return nil }
        return read(record.id)?.text
    }

    func entry(for item: Item) async -> Entry? { read(item.id) }

    private func read(_ id: String) -> Entry? {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: folder(id).appendingPathComponent("entry.json")),
              let entry = try? dec.decode(Entry.self, from: data), entry.id == id else { return nil }
        return entry
    }

    private func serialized<T>(_ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }

    private func snapshot() async throws -> (HistoryIndex, Int) {
        let (existing, version) = await serialized { (self.index, self.revision) }
        if let existing { return (existing, version) }
        try Task.checkCancellation()
        let folders = try? FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)
        let built = try HistoryIndex(folders: folders ?? [], cache: cache, read: read)
        // A save, retention change or closed window supersedes an in-flight initial scan.
        let current = await serialized {
            guard self.revision == version else { return false }
            self.index = built
            self.indexedDirectoryDate = self.directoryDate
            return true
        }
        guard current else { throw CancellationError() }
        return (built, version)
    }

    private var directoryDate: Date? {
        (try? FileManager.default.attributesOfItem(atPath: directory.path)[.modificationDate]) as? Date
    }

    func checkForExternalChanges() {
        queue.async { self.checkDirectory() }
    }

    /// Check on activation and before writes. A dictation made in another app can otherwise
    /// replace the timestamp of a change made in Finder before the window comes forward.
    private func checkDirectory() {
        guard index != nil, indexedDirectoryDate != directoryDate else { return }
        index?.save(to: cache)
        index = nil
        notify()
    }

    func closeWindow() {
        queue.async { [self] in
            index?.save(to: cache)
            index = nil
            revision += 1
        }
    }

    /// Wait for pending writes on quit.
    func flush() { queue.sync {} }

    static func newID(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: date) + "-" + String(UUID().uuidString.prefix(8)).lowercased()
    }

    /// Scan at launch, on a settings change and when the oldest folder expires. New entries
    /// already respect keepAudio, so disabling audio doesn't require a sweep on every save.
    private func prune() -> Bool {
        let (days, keepAudio) = retention
        nextExpiry = .distantFuture
        guard days > 0 || !keepAudio else { return false }
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.creationDateKey, .isDirectoryKey, .isSymbolicLinkKey]
        let dirs = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys),
                                               options: .skipsHiddenFiles)) ?? []
        let now = Date()
        var removed = false
        for dir in dirs {
            guard let info = try? dir.resourceValues(forKeys: keys), info.isDirectory == true, info.isSymbolicLink != true else { continue }
            if days > 0, let created = info.creationDate {
                let expiry = created.addingTimeInterval(Double(days) * 86400)
                if expiry < now, (try? fm.removeItem(at: dir)) != nil {
                    removed = true
                    continue
                }
                nextExpiry = min(nextExpiry, expiry)
            }
            if !keepAudio, (try? fm.removeItem(at: dir.appendingPathComponent("audio.wav"))) != nil { removed = true }
        }
        if removed {
            index = nil
            try? fm.removeItem(at: cache)
        }
        return removed
    }

    private func write(_ entry: Entry, in dir: URL) throws {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(entry).write(to: dir.appendingPathComponent("entry.json"), options: .atomic)
    }

    private func notify() {
        if index != nil { indexedDirectoryDate = directoryDate }
        revision += 1
        DispatchQueue.main.async { NotificationCenter.default.post(name: Self.changed, object: nil) }
    }
}
