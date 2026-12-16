import AppKit
import Fstt

/// One dictation from key press to pasted text. Audio goes into an fstt stream as it is recorded, and the work is
/// done while the user speaks rather than after: a preview transcribes the speech so far whenever new speech has
/// come in (with live text, as it comes; otherwise at each pause), and at a pause the rewrite runs on that preview.
/// When only silence follows the last preview, releasing the key reuses both, so the text lands at once.
final class Dictation {
    enum State { case idle, recording, transcribing }

    private(set) var state = State.idle {
        didSet { onState(state) }
    }
    var onState: (State) -> Void = { _ in }
    var onError: (String) -> Void = { _ in }

    private let store: Store
    private let engine: Engine
    private let recorder: RecorderPanel
    private let mic = Microphone()
    private var session: Session?
    private var pressedAt = Date.distantPast

    init(store: Store, engine: Engine, recorder: RecorderPanel) {
        self.store = store
        self.engine = engine
        self.recorder = recorder
    }

    // MARK: Triggers

    /// Holding the trigger records until it is released; a short tap records hands-free until the next tap.
    func triggerDown() {
        switch state {
        case .idle:
            pressedAt = Date()
            start(handsFree: false)
        case .recording:
            if session?.handsFree == true { stop() }
        case .transcribing: break
        }
    }

    func triggerUp() {
        guard state == .recording, let s = session, !s.handsFree else { return }
        if Date().timeIntervalSince(pressedAt) < 0.35 {
            s.handsFree = true
            recorder.setHandsFree()
        } else {
            stop()
        }
    }

    /// Another key while the trigger is held right after the press: it was a keyboard shortcut.
    func keyWhileHeld() {
        guard state == .recording, let s = session, !s.handsFree, Date().timeIntervalSince(pressedAt) < 1 else { return }
        cancel(silently: true)
    }

    func toggle() {
        switch state {
        case .idle: start(handsFree: true)
        case .recording: stop()
        case .transcribing: break
        }
    }

    // MARK: Recording

    private func start(handsFree: Bool) {
        let config = store.config
        let front = NSWorkspace.shared.frontmostApplication
        let app = front?.bundleIdentifier == Bundle.main.bundleIdentifier ? nil : front
        let mode = config.mode(forApp: app?.bundleIdentifier)
        guard let model = ModelFile(rawValue: mode.model), model.installed else {
            onError(EngineError.missingSpeech(mode).localizedDescription)
            return
        }
        guard Microphone.permission == .authorized else {
            onError("Tinywhisper needs access to the microphone.")
            return
        }
        let s = Session(mode: mode, app: app, config: config, handsFree: handsFree)
        session = s
        state = .recording
        if config.sounds { Sound.start.play() }
        recorder.show(style: config.recorder, position: config.recorderPosition, live: s.live, handsFree: handsFree)
        mic.start(device: config.microphone, onSamples: { [weak self, weak s] samples, frames in
            s?.append(samples, voiced: frames.contains(where: Spectrum.voiced))
            guard config.recorder != .hidden, !frames.isEmpty else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, state == .recording, session === s else { return }
                recorder.setLevels(frames)
            }
        }, onFailure: { [weak self] error in
            guard let self, state == .recording, session === s else { return }
            if s.seconds < 0.3 {
                cancel(silently: true)
                onError(error.localizedDescription)
            } else {
                stop()
            }
        })

        engine.queue.async { [weak self, engine] in
            do {
                let stt = try engine.speech(model, vocabulary: s.vocabulary, threads: s.threads)
                s.stt = stt
                s.stream = try stt.startStream(language: s.language, clean: !mode.verbatim)
                s.stream?.previewThreads = 1
                if mode.cleanup {
                    _ = try? engine.prepareCleanup(mode: mode, threads: Self.aheadThreads(s))
                }
            } catch {
                let message = error.localizedDescription
                s.failure = message
                DispatchQueue.main.async { [weak self] in
                    guard let self, state == .recording, session === s else { return }
                    cancel(silently: true)
                    onError(message)
                }
            }
        }
        watch(s)
    }

    /// Looks ten times a second for work to do ahead of the release.
    private func watch(_ s: Session) {
        engine.queue.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self, !s.isClosed else { return }
            ahead(s)
            watch(s)
        }
    }

    /// Transcribes the speech so far when new speech has come in: with live text at most every half second, less often
    /// as the dictation grows so previews never take more than about a sixth of the time; otherwise at each pause,
    /// or every 10 s so a long dictation's 35 s pieces are finished while recording. While the user speaks, previews
    /// run on one thread, where no CPU goes to threads waiting on each other. At a pause the text is likely final and
    /// the release may be near, so it runs on every thread, and the rewrite follows on a few. Silence is fed every
    /// 10 s without a preview, so a quiet hands-free recording holds no growing buffer.
    private func ahead(_ s: Session) {
        guard let stream = s.stream, s.failure == nil else { return }
        let now = CACurrentMediaTime()
        let paused = s.silence >= 0.25
        do {
            if s.hasSpeech, s.live ? now >= s.nextPreview || paused : paused || s.pendingSeconds >= 10 {
                s.stt?.threads = s.threads
                try stream.feed(s.take().samples)
                let text: String
                if paused {
                    text = try stream.transcribe()
                } else {
                    // Keep a nearly finished draft. Only interrupt if release needs newer speech.
                    let start = CACurrentMediaTime()
                    let cutoff = start + 0.75 * s.lastPreviewDuration
                    guard let preview = try stream.preview(cancelIf: {
                        s.isClosed && s.hasSpeech && CACurrentMediaTime() < cutoff
                    }) else { return }
                    s.lastPreviewDuration = CACurrentMediaTime() - start
                    text = preview
                }
                let changed = s.preview != text
                s.preview = text
                s.nextPreview = CACurrentMediaTime() + max(0.5, 6 * (CACurrentMediaTime() - now))
                if s.live, changed { DispatchQueue.main.async { [weak self] in if self?.session === s { self?.recorder.setText(text) } } }
            } else if !s.hasSpeech, s.pendingSeconds >= 10 {
                let (samples, speech) = s.take()
                try stream.feed(samples)
                if speech { s.keepSpeech() }
            }
        } catch {
            s.failure = error.localizedDescription
            return
        }
        if paused, !s.isClosed, s.mode.cleanup, let text = s.preview, s.rewritten?.raw != text {
            s.rewritten = (text, engine.rewrite(text, mode: s.mode, threads: Self.aheadThreads(s), previous: s.cleanupDraft))
        }
    }

    /// A rewrite ahead of the release shares the CPU with the recording, so it stays on a few threads.
    private static func aheadThreads(_ s: Session) -> Int { min(s.config.cleanupThreads, 4) }

    func cancel(silently: Bool = false) {
        guard state == .recording, let s = session else { return }
        s.close()
        mic.stop()
        session = nil
        state = .idle
        recorder.hide()
        if store.config.sounds && !silently { Sound.cancel.play() }
        engine.queue.async { [engine] in
            s.stream = nil
            s.stt = nil
            engine.releaseLater()
        }
    }

    private func stop() {
        guard state == .recording, let s = session else { return }
        if s.seconds < 0.3 {
            cancel(silently: true)
            return
        }
        s.close()
        mic.stop()
        let target = NSWorkspace.shared.frontmostApplication?.processIdentifier
        state = .transcribing
        if s.config.sounds { Sound.stop.play() }
        recorder.setProcessing()
        let canPaste = s.config.paste && Hotkeys.trusted
        let focus = canPaste ? target.map(Paster.checkFocus) : nil
        let clipboard = canPaste && s.config.restoreClipboard ? Paster.prepare() : nil
        engine.queue.async { [weak self, engine] in
            var raw = "", result = Rewrite(text: "", failure: nil), failure = s.failure
            if let stream = s.stream, failure == nil {
                do {
                    let (rest, speech) = s.take()
                    if speech || s.preview == nil {
                        s.stt?.threads = s.threads
                        try stream.feed(rest)
                    }
                    raw = try stream.transcribe()
                    if let ahead = s.rewritten, ahead.raw == raw {
                        result = ahead.result
                    } else {
                        result = engine.rewrite(raw, mode: s.mode, threads: s.config.cleanupThreads, previous: s.cleanupDraft)
                    }
                } catch {
                    failure = error.localizedDescription
                }
            }
            result.text = Replacements.apply(s.config.replacements, to: result.text)
            s.stream = nil
            s.stt = nil
            engine.releaseLater()
            DispatchQueue.main.async {
                self?.deliver(s, raw: raw, result: result, failure: failure, target: target, clipboard: clipboard, focus: focus)
            }
        }
    }

    /// Pastes into the app that was in front at the release. If another app came forward since, the text is only
    /// copied, so it never lands somewhere unexpected. A failed rewrite is reported once the paste has landed, since
    /// the report brings the window forward.
    private func deliver(_ s: Session, raw: String, result: Rewrite, failure: String?, target: pid_t?,
                         clipboard: Task<Paster.Snapshot?, Never>?, focus: Task<Paster.Focus, Never>?) {
        session = nil
        state = .idle
        recorder.hide()
        if let failure {
            onError(failure)
            return
        }
        let text = result.text
        if !text.isEmpty {
            let config = store.config
            if config.paste && Hotkeys.trusted && NSWorkspace.shared.frontmostApplication?.processIdentifier == target {
                Paster.paste(text, restore: config.restoreClipboard, prepared: clipboard, focus: focus) { [weak self] in
                    guard let self, self.state == .idle else { return }
                    self.recorder.showRecovery(config.pasteLast)
                }
            } else {
                Paster.copy(text)
            }
            History.shared.add(Entry(id: History.newID(s.started), date: s.started, text: text, raw: raw, mode: s.mode.name,
                              app: s.app?.bundleIdentifier, appName: s.app?.localizedName, seconds: s.seconds), audio: s.audio)
        }
        if let warning = result.failure {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.onError(warning) }
        }
    }
}

/// What a dictation needs, copied at its start, the audio recorded so far, and the work done ahead of the release.
/// The audio is written on the audio thread and read under the lock; `handsFree` belongs to the main thread; the
/// rest belongs to the engine queue.
private final class Session {
    let mode: Mode
    let app: NSRunningApplication?
    let config: Config
    let started = Date()
    var handsFree: Bool
    var stt: Fstt?
    var stream: Fstt.Stream?
    var failure: String?
    /// The text of everything fed to the stream so far, once a preview has run.
    var preview: String?
    /// The rewrite of a preview, kept for the release when the text is still the same.
    var rewritten: (raw: String, result: Rewrite)?
    var cleanupDraft: String? {
        guard let result = rewritten?.result, result.failure == nil else { return nil }
        return result.text
    }
    var lastPreviewDuration: CFTimeInterval = 0
    var nextPreview: CFTimeInterval = 0

    private let lock = NSLock()
    private var pending: [Float] = []
    private var pendingSpeech = false
    private var count = 0
    private var lastSpeech = 0
    private var closed = false
    private var kept: WAV.Recording?

    init(mode: Mode, app: NSRunningApplication?, config: Config, handsFree: Bool) {
        self.mode = mode
        self.app = app
        self.config = config
        self.handsFree = handsFree
        if config.keepAudio { kept = WAV.Recording() }
    }

    var vocabulary: [String] { config.vocabulary }
    /// For the audio so far, so a dictation moves to more threads once it runs past 10 s.
    var threads: Int { config.threads(for: seconds) }
    var language: String? { mode.language == "auto" ? nil : mode.language }
    var live: Bool { mode.liveText && config.recorder == .text }
    var seconds: Double { lock.withLock { Double(count) / 16000 } }
    var pendingSeconds: Double { lock.withLock { Double(pending.count) / 16000 } }
    /// Whether the audio not yet fed holds speech.
    var hasSpeech: Bool { lock.withLock { pendingSpeech } }
    /// Seconds since the last speech.
    var silence: Double { lock.withLock { Double(count - lastSpeech) / 16000 } }
    var isClosed: Bool { lock.withLock { closed } }
    /// The whole recording, when audio is kept.
    var audio: WAV.Recording? { lock.withLock { kept } }

    func append(_ samples: UnsafeBufferPointer<Float>, voiced: Bool) {
        lock.withLock {
            guard !closed else { return }
            pending.append(contentsOf: samples)
            kept?.append(samples)
            count += samples.count
            if voiced {
                pendingSpeech = true
                lastSpeech = count
            }
        }
    }

    /// Ends the recording: audio that still arrives while the microphone stops is ignored, and the look-ahead stops.
    func close() { lock.withLock { closed = true } }

    /// Speech that came in with fed silence still wants a preview on the next look.
    func keepSpeech() { lock.withLock { pendingSpeech = true } }

    /// The audio not yet fed, and whether it holds speech.
    func take() -> (samples: [Float], speech: Bool) {
        lock.withLock {
            defer {
                pending.removeAll(keepingCapacity: true)
                pendingSpeech = false
            }
            return (pending, pendingSpeech)
        }
    }
}
