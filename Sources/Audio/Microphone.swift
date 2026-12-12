import AVFoundation
import AudioToolbox

/// Records the picked microphone, or the automatic one (see `InputDevice.resolve`), as 16 kHz mono float samples.
/// An audio queue opens only that device and never the system's default input: opening a Bluetooth headset's
/// microphone, even for a moment, switches it to call quality. The queue exists only while recording, so the
/// microphone and its memory are released in between. Starting and stopping can take a moment, more with Bluetooth,
/// so both happen on their own queue and never hold up a key press.
final class Microphone {
    private let queue = DispatchQueue(label: "tinywhisper.microphone", qos: .userInteractive)
    private let callbacks = DispatchQueue(label: "tinywhisper.microphone.samples", qos: .userInteractive)
    private var audio: AudioQueueRef?
    private var watcher: Watcher?
    private var device: String?

    static var permission: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }

    static func requestPermission(_ done: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async { done(ok) } }
    }

    /// Calls onSamples on the audio thread with each converted block and the `Spectrum` frames it completed, and
    /// onFailure on the main thread when the microphone cannot start. When the device goes away while recording, as
    /// when headphones disconnect, capture moves to the automatic choice. Samples are borrowed until onSamples returns.
    func start(device: String?, onSamples: @escaping (UnsafeBufferPointer<Float>, [[Float]]) -> Void, onFailure: @escaping (Error) -> Void) {
        queue.async {
            self.device = device
            self.begin(onSamples, onFailure)
        }
    }

    func stop() {
        queue.async { self.end() }
    }

    private func begin(_ onSamples: @escaping (UnsafeBufferPointer<Float>, [[Float]]) -> Void, _ onFailure: @escaping (Error) -> Void) {
        do {
            try run(onSamples)
        } catch {
            end()
            DispatchQueue.main.async { onFailure(error) }
            return
        }
        let current = audio
        watcher?.lost = { [weak self] in
            self?.queue.async { [weak self] in
                guard let self, let current, audio == current else { return }
                end()
                device = nil
                begin(onSamples, onFailure)
            }
        }
    }

    private func end() {
        guard let audio else { return }
        self.audio = nil
        AudioQueueStop(audio, true)
        AudioQueueDispose(audio, true)
        watcher = nil
    }

    private func run(_ onSamples: @escaping (UnsafeBufferPointer<Float>, [[Float]]) -> Void) throws {
        guard let input = InputDevice.resolve(device) else { throw EngineError.failed("No microphone is available.") }
        var format = AudioStreamBasicDescription(mSampleRate: 16000, mFormatID: kAudioFormatLinearPCM,
                                                 mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                                                 mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
                                                 mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        let spectrum = Spectrum()
        var made: AudioQueueRef?
        try check(AudioQueueNewInputWithDispatchQueue(&made, &format, 0, callbacks) { queue, buffer, _, _, _ in
            let count = Int(buffer.pointee.mAudioDataByteSize) / MemoryLayout<Float>.size
            if count > 0 {
                let p = buffer.pointee.mAudioData.assumingMemoryBound(to: Float.self)
                let samples = UnsafeBufferPointer(start: p, count: count)
                onSamples(samples, spectrum.add(samples))
            }
            AudioQueueEnqueueBuffer(queue, buffer, 0, nil)
        })
        guard let made else { throw EngineError.failed("The microphone could not start.") }
        audio = made
        let uid = input.uid as CFString
        try check(withUnsafePointer(to: uid) {
            AudioQueueSetProperty(made, kAudioQueueProperty_CurrentDevice, $0, UInt32(MemoryLayout<CFString>.size))
        })
        // 32 ms blocks keep the level meter live.
        for _ in 0..<4 {
            var buffer: AudioQueueBufferRef?
            try check(AudioQueueAllocateBuffer(made, 512 * 4, &buffer))
            if let buffer { AudioQueueEnqueueBuffer(made, buffer, 0, nil) }
        }
        let watcher = Watcher()
        self.watcher = watcher
        try check(AudioQueueAddPropertyListener(made, kAudioQueueProperty_IsRunning, { context, queue, _ in
            var running: UInt32 = 1
            var size = UInt32(MemoryLayout<UInt32>.size)
            AudioQueueGetProperty(queue, kAudioQueueProperty_IsRunning, &running, &size)
            if running == 0, let context { Unmanaged<Watcher>.fromOpaque(context).takeUnretainedValue().lost?() }
        }, Unmanaged.passUnretained(watcher).toOpaque()))
        try check(AudioQueueStart(made, nil))
    }

    private func check(_ status: OSStatus) throws {
        if status != noErr { throw EngineError.failed("The microphone could not start (error \(status)).") }
    }

    /// Hears from the queue when it stops on its own, as when its device disappears. Kept alive by the Microphone
    /// for as long as the queue exists.
    private final class Watcher {
        var lost: (() -> Void)?
    }
}
