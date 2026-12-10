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
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? unreadable }
        return AudioReader(duration: duration.seconds.isFinite ? duration.seconds : 0, reader: reader, output: output)
    }

    /// The next samples, or nil at the end of the file.
    func next() throws -> [Float]? {
        guard let buffer = output.copyNextSampleBuffer() else {
            if reader.status == .failed { throw reader.error ?? EngineError.failed("The file could not be read.") }
            return nil
        }
        guard let block = CMSampleBufferGetDataBuffer(buffer) else { return [] }
        let length = CMBlockBufferGetDataLength(block)
        var out = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
        out.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: $0.baseAddress!) }
        return out
    }

    func cancel() { reader.cancelReading() }
}
