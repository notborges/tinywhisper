import Foundation
import Testing
@testable import tinywhisper

private final class Archive {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var directory: URL { root.appendingPathComponent("History") }
    var cache: URL { root.appendingPathComponent("counts.plist") }
    lazy var history = History(directory: directory, cache: cache)

    deinit {
        history.flush()
        try? FileManager.default.removeItem(at: root)
    }

    func add(_ n: Int, text: String = "one two", file: Bool = false, audio: WAV.Recording? = nil) -> Entry {
        let entry = Entry(id: String(format: "entry-%04d", n), date: Date(timeIntervalSince1970: Double(n / 2)),
                          text: text, raw: "original \(n)", mode: "test", app: n.isMultiple(of: 2) ? "a" : "b",
                          appName: nil, file: file ? "large.wav" : nil, seconds: 2)
        history.add(entry, audio: audio)
        return entry
    }

    func update(_ entry: Entry) async -> Bool {
        await withCheckedContinuation { c in history.update(entry) { c.resume(returning: $0) } }
    }
}

@Test func paginationAndTotals() async throws {
    let archive = Archive()
    let h = archive.history
    for i in (0..<45).reversed() { _ = archive.add(i) }
    let file = archive.add(45, text: String(repeating: "abc ", count: 20_000), file: true)
    let home = try await h.page(size: 4)
    #expect(home.items.count == 4)
    #expect(home.totals == HistoryIndex.Totals(count: 46, words: 20090, dictated: 90, seconds: 90, apps: 2))
    let newest = try #require(home.items.first)
    #expect(newest.text.count <= 1201)
    #expect(newest.hasOriginal)
    #expect(await h.entry(for: newest) == file)
    var seen: [String] = []
    for n in 0...2 {
        let p = try await h.page(n)
        #expect(p.number == n)
        #expect(p.items.count == (n == 2 ? 6 : 20))
        #expect(p.hasMore == (n != 2))
        seen.append(contentsOf: p.items.map(\.id))
    }
    #expect(seen == (0..<46).reversed().map { String(format: "entry-%04d", $0) })
    h.closeWindow()
    h.flush()
    let reopened = try await h.page()
    #expect(reopened.totals == home.totals)
    #expect(reopened.items.map(\.id) == Array(seen.prefix(20)))
    let bytes = try Data(contentsOf: archive.cache)
    #expect(bytes.range(of: Data("original".utf8)) == nil)
    #expect(bytes.range(of: Data("abc abc".utf8)) == nil)
}

@Test func searchAndMutations() async throws {
    let archive = Archive()
    let h = archive.history
    let search = History.Search()
    for i in 0..<83 {
        _ = archive.add(i, text: i.isMultiple(of: 2) ? "Bom DIA café" : "no match")
    }
    let first = try await h.page(query: "dia CAFÉ", search: search)
    #expect(first.items.count == 20 && first.hasMore)
    let second = try await h.page(1, query: "dia CAFÉ", search: search)
    #expect(second.items.count == 20 && second.hasMore)
    let last = try await h.page(2, query: "dia CAFÉ", search: search)
    #expect(last.items.count == 2 && !last.hasMore)
    #expect(Set((first.items + second.items + last.items).map(\.id)).count == 42)
    let again = try await h.page(query: "dia CAFÉ", search: search)
    #expect(again.items.map(\.id) == first.items.map(\.id))
    let missing = try await h.page(query: "original", search: search)
    #expect(missing.items.isEmpty && missing.totals.count == 83)
    var edited = try #require(await h.entry(for: last.items[0]))
    edited.text = "Changed"
    #expect(await archive.update(edited))
    let changed = try await h.page(query: "changed", search: search)
    #expect(changed.items.map(\.id) == [edited.id])
    #expect(changed.totals.words == first.totals.words - 2)
    h.delete(last.items[1])
    let previous = try await h.page(2, query: "dia CAFÉ", search: search)
    #expect(previous.number == 1 && previous.items.count == 20 && !previous.hasMore)
    h.delete(last.items[0])
    #expect(await !archive.update(edited))
    _ = archive.add(90, text: "new")
    let fresh = try await h.page()
    #expect(fresh.items.first?.id == "entry-0090")
    #expect(fresh.totals.count == 82)
}

@Test func retentionAndRebuild() async throws {
    let archive = Archive()
    let h = archive.history
    var audio = WAV.Recording()
    [Float](repeating: 0.1, count: 512).withUnsafeBufferPointer { audio.append($0) }
    _ = archive.add(1, audio: audio)
    let withAudio = try await h.page()
    #expect(withAudio.items.first?.hasAudio == true)
    h.setRetention(days: 0, keepAudio: false)
    _ = archive.add(2, audio: audio)
    let withoutAudio = try await h.page()
    #expect(withoutAudio.items.count == 2)
    #expect(!withoutAudio.items.contains { $0.hasAudio })
    h.closeWindow()
    h.flush()
    try Data("corrupt cache".utf8).write(to: archive.cache)
    let bad = archive.directory.appendingPathComponent("bad")
    try FileManager.default.createDirectory(at: bad, withIntermediateDirectories: true)
    try Data("broken".utf8).write(to: bad.appendingPathComponent("entry.json"))
    let rebuilt = try await h.page()
    #expect(rebuilt.totals == withoutAudio.totals)
    let old = try #require(rebuilt.items.last)
    try FileManager.default.setAttributes([.creationDate: Date(timeIntervalSinceNow: -10 * 86400)], ofItemAtPath: old.folder.path)
    h.setRetention(days: 7, keepAudio: true)
    let pruned = try await h.page()
    #expect(pruned.items.count == 1 && pruned.totals.apps == 1)
    #expect(!FileManager.default.fileExists(atPath: old.folder.path))
}

@Test func wordCountingAndOrderedReplacement() {
    for s in ["", "  ", "絵文字🙂\n A  B\t", " João\r\n123\u{A0}morning "] {
        #expect(s.wordCount == s.split(whereSeparator: { $0.isWhitespace }).count)
    }
    let rules = [Replacement(from: "ai", to: "app"), Replacement(from: "app", to: "$1")]
    for _ in 0..<2 { #expect(Replacements.apply(rules, to: "Said AI aí.") == "Said $1 aí.") }
}

@Test func previewAndCacheReadBudget() async throws {
    let archive = Archive()
    let h = archive.history
    for i in 0..<120 { _ = archive.add(i) }
    let initial = try await h.preview()
    #expect(initial?.items.count == 20)
    let home = try await h.preview(size: 4)
    #expect(home?.items.count == 4)
    let page = try await h.page()
    #expect(initial?.items.map(\.id) == page.items.map(\.id))
    h.closeWindow()
    h.flush()
    let dirs = try FileManager.default.contentsOfDirectory(at: archive.directory, includingPropertiesForKeys: [.contentModificationDateKey])
    var reads = 0
    let cached = try HistoryIndex(folders: dirs, cache: archive.cache) { _ in
        reads += 1
        return nil
    }
    #expect(reads == 0)
    #expect(cached.totals == page.totals)
    let cancelled = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await h.page(query: "invisible")
    }
    cancelled.cancel()
    await #expect(throws: CancellationError.self) { try await cancelled.value }
}

@Test func finderChangesRefreshCounts() async throws {
    let archive = Archive()
    let h = archive.history
    _ = archive.add(1)
    _ = archive.add(2)
    let before = try await h.page()
    let first = try #require(before.items.first)
    try FileManager.default.removeItem(at: first.folder)
    h.checkForExternalChanges()
    let after = try await h.page()
    #expect(after.items.count == 1 && after.totals.count == 1 && after.totals.words == 2)
}

@Test func dictationBeforeWindowActivationPreservesFinderChanges() async throws {
    let archive = Archive()
    let h = archive.history
    _ = archive.add(1)
    let before = try await h.page()
    let first = try #require(before.items.first)
    try FileManager.default.removeItem(at: first.folder)
    let added = archive.add(2)
    h.checkForExternalChanges()
    let after = try await h.page()
    #expect(after.items.map(\.id) == [added.id])
    #expect(after.totals.count == 1 && after.totals.words == 2)
}

@Test func pasteLastSkipsFilesAndUsesFullSavedText() async throws {
    let archive = Archive()
    let h = archive.history
    #expect(try await h.lastDictation() == nil)
    _ = archive.add(1, text: "earlier")
    let latest = archive.add(2, text: String(repeating: "complete ", count: 300))
    _ = archive.add(3, file: true)
    #expect(try await h.lastDictation() == latest.text)
    let page = try await h.page()
    h.delete(page.items[1])
    #expect(try await h.lastDictation() == "earlier")
    #expect(try await h.page().totals.count == 2)
}
