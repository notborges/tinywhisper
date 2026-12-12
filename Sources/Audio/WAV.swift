import Accelerate
import Foundation

/// 16 kHz mono 16-bit PCM WAV files, as History keeps them.
enum WAV {
    private static let header = 44

    /// Quantize the archive copy a microphone block at a time. Fixed chunks avoid copying a
    /// growing recording on the audio thread or allocating several full-size buffers at release.
    struct Recording {
        private var chunks: [[Int16]] = []
        private var current: [Int16] = []
        private var count = 0

        mutating func append(_ samples: UnsafeBufferPointer<Float>) {
            guard !samples.isEmpty else { return }
            if current.count >= 64 * 1024 {
                chunks.append(current)
                current = []
            }
            if current.isEmpty { current.reserveCapacity(64 * 1024) }
            let n = vDSP_Length(samples.count)
            withUnsafeTemporaryAllocation(of: Float.self, capacity: samples.count) { scratch in
                var lo: Float = -1, hi: Float = 1, scale: Float = 32767
                vDSP_vclip(samples.baseAddress!, 1, &lo, &hi, scratch.baseAddress!, 1, n)
                vDSP_vsmul(scratch.baseAddress!, 1, &scale, scratch.baseAddress!, 1, n)
                let offset = current.count
                current.append(contentsOf: repeatElement(0, count: samples.count))
                current.withUnsafeMutableBufferPointer {
                    vDSP_vfixr16(scratch.baseAddress!, 1, $0.baseAddress! + offset, 1, n)
                }
            }
            count += samples.count
        }

        /// Called in a new entry folder, before publishing entry.json.
        func write(to url: URL) throws {
            var d = Data(capacity: header)
            func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
            func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
            guard let bytes = UInt32(exactly: count * 2), bytes <= UInt32.max - 36 else {
                throw EngineError.failed("The recording is too long for a WAV file.")
            }
            d.append(contentsOf: "RIFF".utf8); u32(36 + bytes)
            d.append(contentsOf: "WAVEfmt ".utf8); u32(16); u16(1); u16(1); u32(16000); u32(32000); u16(2); u16(16)
            d.append(contentsOf: "data".utf8); u32(bytes)
            try d.write(to: url)
            let out = try FileHandle(forWritingTo: url)
            defer { try? out.close() }
            try out.seekToEnd()
            for chunk in chunks { try chunk.withUnsafeBytes { try out.write(contentsOf: $0) } }
            try current.withUnsafeBytes { try out.write(contentsOf: $0) }
        }
    }

    static func read(_ url: URL) throws -> [Float] {
        let d = try Data(contentsOf: url, options: .mappedIfSafe)
        guard d.count >= header, d.prefix(4).elementsEqual("RIFF".utf8) else {
            throw EngineError.failed("\(url.lastPathComponent) is not a WAV file Tinywhisper wrote.")
        }
        let count = (d.count - header) / 2
        guard count > 0 else { return [] }
        return d.withUnsafeBytes { bytes in
            let pcm = bytes.baseAddress!.advanced(by: header).assumingMemoryBound(to: Int16.self)
            return [Float](unsafeUninitializedCapacity: count) { buffer, initialized in
                var scale: Float = 32767
                vDSP_vflt16(pcm, 1, buffer.baseAddress!, 1, vDSP_Length(count))
                vDSP_vsdiv(buffer.baseAddress!, 1, &scale, buffer.baseAddress!, 1, vDSP_Length(count))
                initialized = count
            }
        }
    }
}
