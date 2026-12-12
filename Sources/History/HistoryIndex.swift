import Foundation

/// A rebuildable cache of dates and counts. Text, original transcripts and audio stay in the entry folders.
/// Records are oldest first, so the common case of adding a dictation is an append.
struct HistoryIndex {
    struct Record: Codable {
        let id: String
        let date: Date
        let modified: Date
        let words: Int
        let seconds: Double?
        let app: String?

        init(_ entry: Entry, modified: Date) {
            id = entry.id
            // entry.json stores ISO 8601 dates at whole-second precision.
            date = Date(timeIntervalSince1970: floor(entry.date.timeIntervalSince1970))
            self.modified = modified
            words = entry.text.wordCount
            seconds = entry.file == nil ? entry.seconds : nil
            app = entry.file == nil ? entry.app : nil
        }

        static func earlier(_ a: Self, _ b: Self) -> Bool {
            a.date == b.date ? a.id < b.id : a.date < b.date
        }
    }

    struct Totals: Equatable {
        var count = 0
        var words = 0
        var dictated = 0
        var seconds = 0.0
        var apps = 0
    }

    private(set) var totals = Totals()
    private var uses: [String: Int] = [:]
    private(set) var records: [Record] = []
    private var dirty = false

    /// Validate cached counts against folder modification times. Atomic entry.json replacements change
    /// the enclosing folder's timestamp. A missing cache costs one background pass over the old files.
    init(folders: [URL], cache: URL, read: (String) -> Entry?) throws {
        let cached = (try? PropertyListDecoder().decode([Record].self, from: Data(contentsOf: cache))) ?? []
        let byID = Dictionary(cached.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        records.reserveCapacity(folders.count)
        for folder in folders {
            try Task.checkCancellation()
            let id = folder.lastPathComponent
            let modified = Self.modified(folder)
            let record: Record
            if let r = byID[id], r.modified == modified, modified != .distantPast {
                record = r
            } else {
                guard let entry = read(id) else { continue }
                record = Record(entry, modified: modified)
                dirty = true
            }
            records.append(record)
            count(record, 1)
        }
        records.sort(by: Record.earlier)
        dirty = dirty || cached.count != records.count
    }

    private static func modified(_ folder: URL) -> Date {
        (try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    /// Save a single compact snapshot when the window closes, never on the dictation path.
    mutating func save(to url: URL) {
        guard dirty else { return }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(records).write(to: url, options: .atomic)
            dirty = false
        } catch { /* The JSON files are authoritative. */ }
    }

    mutating func add(_ entry: Entry, folder: URL) {
        let record = Record(entry, modified: Self.modified(folder))
        if let last = records.last, Record.earlier(record, last) {
            let i = records.lastIndex { Record.earlier($0, record) }
            records.insert(record, at: i.map { $0 + 1 } ?? 0)
        } else {
            records.append(record)
        }
        count(record, 1)
        dirty = true
    }

    mutating func remove(_ id: String) {
        guard let i = records.lastIndex(where: { $0.id == id }) else { return }
        let record = records.remove(at: i)
        count(record, -1)
        dirty = true
    }

    private mutating func count(_ r: Record, _ delta: Int) {
        totals.count += delta
        totals.words += delta * r.words
        guard let seconds = r.seconds else { return }
        totals.dictated += delta * r.words
        totals.seconds += Double(delta) * seconds
        if let app = r.app {
            uses[app, default: 0] += delta
            if uses[app] == 0 { uses[app] = nil }
            totals.apps = uses.count
        }
    }
}

extension String {
    /// Count without allocating a substring and an array slot for every word in a long file.
    var wordCount: Int {
        var words = 0, inWord = false
        for c in self {
            if c.isWhitespace { inWord = false }
            else if !inWord { words += 1; inWord = true }
        }
        return words
    }
}
