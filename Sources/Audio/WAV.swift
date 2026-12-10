import Accelerate
import Foundation

/// 16 kHz mono 16-bit PCM WAV files, as History keeps them.
enum WAV {
    private static let header = 44

    static func write(_ samples: [Float], to url: URL) throws {
        var pcm = [Int16](repeating: 0, count: samples.count)
        vDSP.convertElements(of: vDSP.multiply(32767, vDSP.clip(samples, to: -1...1)), to: &pcm, rounding: .towardNearestInteger)
        var d = Data(capacity: header + pcm.count * 2)
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let bytes = UInt32(pcm.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + bytes)
        d.append(contentsOf: Array("WAVEfmt ".utf8)); u32(16); u16(1); u16(1); u32(16000); u32(32000); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(bytes)
        pcm.withUnsafeBytes { d.append(contentsOf: $0) }
        try d.write(to: url, options: .atomic)
    }

    static func read(_ url: URL) throws -> [Float] {
        let d = try Data(contentsOf: url)
        guard d.count >= header, d.prefix(4).elementsEqual("RIFF".utf8) else {
            throw EngineError.failed("\(url.lastPathComponent) is not a WAV file Tinywhisper wrote.")
        }
        let n = (d.count - header) / 2
        var pcm = [Int16](repeating: 0, count: n)
        _ = pcm.withUnsafeMutableBytes { d.copyBytes(to: $0, from: header..<(header + n * 2)) }
        return vDSP.divide(vDSP.integerToFloatingPoint(pcm, floatingPointType: Float.self), 32767)
    }
}
