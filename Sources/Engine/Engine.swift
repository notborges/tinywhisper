import CFstt
import Foundation
import Fstt

enum EngineError: LocalizedError {
    case missing(ModelFile)
    case missingSpeech(Mode)
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .missing(let m): "\(m.title) is not installed."
        case .missingSpeech(let mode): "Install the speech model for “\(mode.name)” in Models."
        case .failed(let s): s
        }
    }
}

/// A transcript as the mode wants it, and why rewriting failed when it did, in which case the text is as transcribed.
struct Rewrite {
    var text: String
    var failure: String?
}

/// Owns the model handles. Every call must run on `queue`, since a handle is not thread-safe. Handles are released
/// after a minute without use, so an idle app holds no working memory; loading again takes a few milliseconds
/// because the weights are memory-mapped.
final class Engine {
    let queue = DispatchQueue(label: "tinywhisper.engine", qos: .userInitiated)
    private var stt: Fstt?
    private var sttModel: ModelFile?
    private var sttVocabulary: [String] = []
    private var llm: OpaquePointer?
    private var llmControl: String?
    private var release: DispatchWorkItem?

    static let autoThreads: Int = {
        var n: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.perflevel0.physicalcpu", &n, &size, nil, 0) != 0 || n <= 0 {
            n = Int32(ProcessInfo.processInfo.activeProcessorCount)
        }
        return min(Int(n), 8)
    }()

    func speech(_ model: ModelFile, vocabulary: [String], threads: Int) throws -> Fstt {
        dispatchPrecondition(condition: .onQueue(queue))
        holdHandles()
        if sttModel != model || stt == nil {
            guard model.installed else { throw EngineError.missing(model) }
            stt = nil
            stt = try Fstt(modelPath: model.url.path, threads: threads)
            sttModel = model
            sttVocabulary = []
        }
        let stt = stt!
        stt.threads = threads
        if sttVocabulary != vocabulary {
            try stt.setVocabulary(vocabulary)
            sttVocabulary = vocabulary
        }
        return stt
    }

    /// The mode's rewrite of a transcript, or the transcript itself when the mode doesn't rewrite or rewriting fails.
    func rewrite(_ text: String, mode: Mode, threads: Int, previous: String? = nil) -> Rewrite {
        guard mode.cleanup, !text.isEmpty else { return Rewrite(text: text) }
        do {
            return Rewrite(text: try clean(text, style: mode.style, lists: mode.lists, threads: threads, previous: previous))
        } catch {
            return Rewrite(text: text, failure: "Rewriting failed, so the text is as transcribed. \(error.localizedDescription)")
        }
    }

    private func clean(_ text: String, style: CleanupStyle, lists: Bool, threads: Int, previous: String?) throws -> String {
        let control = try prepareCleanup(style: style, lists: lists, threads: threads)
        var out = [CChar](repeating: 0, count: max(4096, text.utf8.count * 4))
        if previous != nil { fstt_llm_set_draft(llm, 16) }
        defer { if previous != nil { fstt_llm_set_draft(llm, 8) } }
        guard fstt_llm_clean_with_draft(llm, text, control, previous, &out, out.count) >= 0 else {
            throw EngineError.failed("The cleanup model failed.")
        }
        return String(cString: out)
    }

    /// Loads the cleanup model and computes its prompt for this style, so a cleanup soon after only processes the
    /// transcript. A dictation calls it as it starts. Returns the control line.
    @discardableResult
    func prepareCleanup(style: CleanupStyle, lists: Bool, threads: Int) throws -> String {
        dispatchPrecondition(condition: .onQueue(queue))
        holdHandles()
        let control = "[Styling: \(style.rawValue)] [Structure: \(lists ? "lists" : "prose")] [Context: general]"
        if llm == nil {
            guard ModelFile.cleanup.installed else { throw EngineError.missing(.cleanup) }
            var err = [CChar](repeating: 0, count: 256)
            guard let l = fstt_llm_load(ModelFile.cleanup.url.path, &err, err.count) else {
                throw EngineError.failed(String(cString: err))
            }
            llm = l
            llmControl = nil
        }
        fstt_llm_set_threads(llm, Int32(threads))
        if llmControl != control {
            fstt_llm_prepare(llm, control)
            llmControl = control
        }
        return control
    }

    /// Keep the handles loaded; call releaseLater once the work is done.
    private func holdHandles() {
        release?.cancel()
        release = nil
    }

    func releaseLater() {
        dispatchPrecondition(condition: .onQueue(queue))
        release?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.releaseHandles() }
        release = item
        queue.asyncAfter(deadline: .now() + 60, execute: item)
    }

    /// Drops the handles once the current work is done, so a model file replaced on disk is loaded anew.
    func reload() {
        queue.async { [weak self] in self?.releaseHandles() }
    }

    private func releaseHandles() {
        stt = nil
        sttModel = nil
        sttVocabulary = []
        if let l = llm { fstt_llm_free(l) }
        llm = nil
        llmControl = nil
    }
}
