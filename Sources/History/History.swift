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

    var words: Int { text.split(whereSeparator: { $0.isWhitespace }).count }
    var folder: URL { Paths.history.appendingPathComponent(id, isDirectory: true) }
    var audio: URL { folder.appendingPathComponent("audio.wav") }
    var hasAudio: Bool { FileManager.default.fileExists(atPath: audio.path) }
    fileprivate var json: URL { folder.appendingPathComponent("entry.json") }
}

/// One folder per transcript in Paths.history: entry.json, and audio.wav when audio is kept. Nothing is held in
/// memory; the window reads the folder when it opens. Every change runs in order on one queue.
enum History {
    private static let queue = DispatchQueue(label: "tinywhisper.history", qos: .utility)
    static let changed = Notification.Name("tinywhisper.history.changed")
    /// How long transcripts are kept (0: always) and whether their audio is. Read and written on the queue.
    private static var retention = (days: 0, keepAudio: true)

    /// Applies the retention settings now and to every transcript added after.
    static func setRetention(days: Int, keepAudio: Bool) {
        queue.async {
            retention = (days, keepAudio)
            prune(notify: true)
        }
    }

    /// Saves a new transcript, with its audio when audio is kept, then removes what the retention settings no
    /// longer keep.
    static func add(_ entry: Entry, samples: [Float]?) {
        queue.async {
            do {
                try FileManager.default.createDirectory(at: entry.folder, withIntermediateDirectories: true)
                if retention.keepAudio, let samples { try WAV.write(samples, to: entry.audio) }
                try write(entry)
            } catch {
                try? FileManager.default.removeItem(at: entry.folder)
            }
            prune(notify: false)
            notify()
        }
    }

    /// Rewrites an entry that still exists; one deleted in the meantime stays deleted.
    static func update(_ entry: Entry, done: @escaping (Bool) -> Void) {
        queue.async {
            let ok = FileManager.default.fileExists(atPath: entry.json.path) && (try? write(entry)) != nil
            if ok { notify() }
            DispatchQueue.main.async { done(ok) }
        }
    }

    static func delete(_ entry: Entry) {
        queue.async {
            try? FileManager.default.removeItem(at: entry.folder)
            notify()
        }
    }

    static func load(_ done: @escaping ([Entry]) -> Void) {
        queue.async {
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            let dirs = (try? FileManager.default.contentsOfDirectory(at: Paths.history, includingPropertiesForKeys: nil)) ?? []
            let entries = dirs.compactMap { dir -> Entry? in
                guard let data = try? Data(contentsOf: dir.appendingPathComponent("entry.json")),
                      let entry = try? dec.decode(Entry.self, from: data), entry.id == dir.lastPathComponent
                else { return nil }
                return entry
            }.sorted { $0.date > $1.date }
            DispatchQueue.main.async { done(entries) }
        }
    }

    /// Waits for the changes still queued, so quitting right after a dictation keeps it.
    static func flush() { queue.sync {} }

    static func newID(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: date) + "-" + String(UUID().uuidString.prefix(4)).lowercased()
    }

    /// Deletes transcripts older than the retention, and all audio when audio is not kept.
    private static func prune(notify announce: Bool) {
        let (days, keepAudio) = retention
        let fm = FileManager.default
        let dirs = (try? fm.contentsOfDirectory(at: Paths.history, includingPropertiesForKeys: [.creationDateKey])) ?? []
        let cutoff = Date().addingTimeInterval(-Double(days) * 86400)
        var removed = false
        for dir in dirs {
            let created = (try? dir.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
            if days > 0 && created < cutoff {
                removed = (try? fm.removeItem(at: dir)) != nil || removed
            } else if !keepAudio {
                removed = (try? fm.removeItem(at: dir.appendingPathComponent("audio.wav"))) != nil || removed
            }
        }
        if removed && announce { notify() }
    }

    private static func write(_ entry: Entry) throws {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(entry).write(to: entry.json, options: .atomic)
    }

    private static func notify() {
        DispatchQueue.main.async { NotificationCenter.default.post(name: changed, object: nil) }
    }
}
