import AVFoundation

/// Decodes the sound of an audio or video file as 16 kHz mono samples, one buffer at a time. Opened on any thread,
/// then used by one thread at a time.
final class AudioReader: @unchecked Sendable {
    /// Seconds, or 0 when the file doesn't say.
    let duration: Double
    private let reader: AVAssetReader
    private let output: AVAssetReaderAudioMixOutput

    static let rate = 16000.0

    private init(duration: Double, reader: AVAssetReader, output: AVAssetReaderAudioMixOutput) {
        self.duration = duration
        self.reader = reader
        self.output = output
    }

    static func open(_ url: URL) async throws -> AudioReader {
        let asset = AVURLAsset(url: url)
        let unreadable = EngineError.failed("\(url.lastPathComponent) has no audio Tinywhisper can read.")
        guard let tracks = try? await asset.loadTracks(withMediaType: .audio), !tracks.isEmpty,
              let duration = try? await asset.load(.duration)
        else { throw unreadable }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? unreadable }
        return AudioReader(duration: duration.seconds.isFinite ? duration.seconds : 0, reader: reader, output: output)
    }

    /// Append directly from the asset reader's buffer. Some decoders supply discontiguous data.
    func appendNext(to samples: inout [Float]) throws -> Bool {
        guard let buffer = output.copyNextSampleBuffer() else {
            if reader.status == .failed { throw reader.error ?? EngineError.failed("The file could not be read.") }
            return false
        }
        guard let block = CMSampleBufferGetDataBuffer(buffer) else { return true }
        let length = CMBlockBufferGetDataLength(block)
        guard length > 0 else { return true }
        let invalid = EngineError.failed("The audio buffer could not be read.")
        guard length.isMultiple(of: MemoryLayout<Float>.size) else { throw invalid }
        var pointer: UnsafeMutablePointer<Int8>?
        var contiguous = 0
        if CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: &contiguous,
                                       totalLengthOut: nil, dataPointerOut: &pointer) == noErr,
           let pointer, contiguous == length, Int(bitPattern: pointer).isMultiple(of: MemoryLayout<Float>.alignment) {
            let bytes = UnsafeRawBufferPointer(start: pointer, count: length)
            withExtendedLifetime(block) { samples.append(contentsOf: bytes.bindMemory(to: Float.self)) }
        } else {
            let offset = samples.count
            samples.append(contentsOf: repeatElement(0, count: length / MemoryLayout<Float>.size))
            let status = samples.withUnsafeMutableBufferPointer {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: $0.baseAddress! + offset)
            }
            guard status == noErr else { throw invalid }
        }
        return true
    }

    func cancel() { reader.cancelReading() }
}
