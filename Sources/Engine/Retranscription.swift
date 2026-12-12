import Foundation

/// Transcribes a History entry's audio again with a mode and saves the new text into the entry.
enum Retranscription {
    static func run(_ entry: Entry, mode: Mode, config: Config, engine: Engine, done: @escaping (String?) -> Void) {
        guard let model = ModelFile(rawValue: mode.model), model.installed else {
            done(EngineError.missingSpeech(mode).localizedDescription)
            return
        }
        engine.queue.async {
            defer { engine.releaseLater() }
            var e = entry
            let result: Rewrite
            do {
                let samples = try WAV.read(entry.audio)
                let stt = try engine.speech(model, vocabulary: config.vocabulary,
                                            threads: config.threads(for: Double(samples.count) / 16000))
                e.raw = try stt.transcribe(samples, language: mode.language == "auto" ? nil : mode.language,
                                           clean: !mode.verbatim)
                result = engine.rewrite(e.raw, mode: mode, threads: config.cleanupThreads)
            } catch {
                let message = error.localizedDescription
                DispatchQueue.main.async { done(message) }
                return
            }
            e.text = Replacements.apply(config.replacements, to: result.text)
            e.mode = mode.name
            History.shared.update(e) { saved in
                done(saved ? result.failure : "The entry was deleted, so the new text was not saved.")
            }
        }
    }
}
