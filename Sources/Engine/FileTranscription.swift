import Foundation
import Fstt

/// Transcribes an audio or video file with a mode. The audio is decoded and transcribed about 30 s at a time, cut at
/// the quietest moment, so a long recording needs little memory and its text shows up as it goes. Speech runs on
/// its own handle and queue, so dictating while a file is transcribed still works; the rewrite shares the engine's.
/// `phase` belongs to the main thread; the worker reaches it only through `publish`.
final class FileTranscription: ObservableObject, @unchecked Sendable {
    enum Phase: Equatable {
        case idle
        case running(file: String, done: Double, total: Double, pieces: [String])
        /// `note` says why the text was not rewritten, when rewriting failed.
        case finished(file: String, seconds: Double, text: String, words: Int, note: String?)
        case failed(String)
    }

    @Published private(set) var phase = Phase.idle
    private let engine: Engine
    private let queue = DispatchQueue(label: "tinywhisper.file", qos: .utility)
    private let stopped = Flag()

    private static let piece = 30.0, earliestCut = 20.0

    init(engine: Engine) { self.engine = engine }

    var running: Bool {
        if case .running = phase { return true }
        return false
    }

    func cancel() { stopped.set(true) }
    func reset() { if !running { phase = .idle } }

    func dismissNote() {
        if case let .finished(file, seconds, text, words, _) = phase {
            phase = .finished(file: file, seconds: seconds, text: text, words: words, note: nil)
        }
    }

    func start(_ url: URL, mode: Mode, config: Config) {
        guard !running else { return }
        guard let model = ModelFile(rawValue: mode.model), model.installed else {
            phase = .failed(EngineError.missingSpeech(mode).localizedDescription)
            return
        }
        let file = url.lastPathComponent
        phase = .running(file: file, done: 0, total: 0, pieces: [])
        stopped.set(false)
        Task { @MainActor in
            do {
                let reader = try await AudioReader.open(url)
                guard !stopped.get() else {
                    phase = .idle
                    return
                }
                phase = .running(file: file, done: 0, total: reader.duration, pieces: [])
                queue.async { self.run(reader, file: file, model: model, mode: mode, config: config) }
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    private func run(_ reader: AudioReader, file: String, model: ModelFile, mode: Mode, config: Config) {
        let total = reader.duration
        let language = mode.language == "auto" ? nil : mode.language
        var originals: [String] = [], pieces: [String] = [], note: String?, done = 0.0
        do {
            let stt = try Fstt(modelPath: model.url.path, threads: config.threads(for: total))
            try stt.setVocabulary(config.vocabulary)
            var pending: [Float] = []
            pending.reserveCapacity(Int(Self.piece * AudioReader.rate) + 4096)
            func transcribe(_ count: Int) throws {
                if stopped.get() { throw CancellationError() }
                let t: String
                if count == pending.count {
                    t = try stt.transcribe(pending, language: language, clean: !mode.verbatim)
                    pending.removeAll(keepingCapacity: true)
                } else {
                    t = try stt.transcribe(Array(pending.prefix(count)), language: language, clean: !mode.verbatim)
                    pending.removeFirst(count)
                }
                if stopped.get() { throw CancellationError() }
                if !t.isEmpty {
                    var output = t
                    if mode.cleanup {
                        originals.append(t)
                        let rewrite = engine.queue.sync {
                            defer { engine.releaseLater() }
                            return engine.rewrite(t, mode: mode, threads: config.cleanupThreads)
                        }
                        note = note ?? rewrite.failure
                        output = rewrite.text
                    }
                    if !output.isEmpty { pieces.append(output) }
                }
                done += Double(count) / AudioReader.rate
                publish(.running(file: file, done: total > 0 ? min(done, total) : done, total: total, pieces: pieces))
            }
            while try reader.appendNext(to: &pending) {
                if stopped.get() { throw CancellationError() }
                while Double(pending.count) >= Self.piece * AudioReader.rate { try transcribe(Self.cut(pending)) }
            }
            if !pending.isEmpty { try transcribe(pending.count) }
        } catch is CancellationError {
            reader.cancel()
            publish(.idle)
            return
        } catch {
            publish(.failed(error.localizedDescription))
            return
        }
        let text = pieces.joined(separator: " ")
        let raw = mode.cleanup ? originals.joined(separator: " ") : text
        let result = Replacements.apply(config.replacements, to: text), seconds = done
        let words = result.wordCount
        DispatchQueue.main.async {
            guard !self.stopped.get() else {
                self.phase = .idle
                return
            }
            let date = Date()
            History.shared.add(Entry(id: History.newID(date), date: date, text: result, raw: raw, mode: mode.name, app: nil,
                              appName: nil, file: file, seconds: seconds), audio: nil)
            self.phase = .finished(file: file, seconds: seconds, text: result, words: words, note: note)
        }
    }

    /// Shows progress unless the job was cancelled; a cancelled job only ever ends as idle.
    private func publish(_ phase: Phase) {
        DispatchQueue.main.async {
            if case .running = phase, self.stopped.get() { return }
            self.phase = phase
        }
    }

    /// Where to end the next piece: the quietest tenth of a second between 20 and 30 s in.
    private static func cut(_ s: [Float]) -> Int {
        let rate = AudioReader.rate
        let frame = Int(rate / 10)
        var best = Int(piece * rate), quietest = Float.greatestFiniteMagnitude
        var at = Int(earliestCut * rate)
        while at + frame <= min(s.count, Int(piece * rate)) {
            var energy: Float = 0
            for i in at..<(at + frame) { energy += s[i] * s[i] }
            if energy < quietest {
                quietest = energy
                best = at + frame / 2
            }
            at += frame
        }
        return best
    }

}

/// A Bool shared between threads.
private final class Flag: @unchecked Sendable {
    private var value = false
    private let lock = NSLock()
    func set(_ v: Bool) { lock.withLock { value = v } }
    func get() -> Bool { lock.withLock { value } }
}
