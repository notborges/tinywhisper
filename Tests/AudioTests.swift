import Accelerate
import Foundation
import Testing
@testable import tinywhisper

@Test func wavMatchesOriginalConversionAcrossChunkBoundaries() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).wav")
    defer { try? FileManager.default.removeItem(at: url) }
    let samples = (0..<150_321).map { sin(Float($0) / 80) * 1.1 }
    var expected = [Int16](repeating: 0, count: samples.count)
    vDSP.convertElements(of: vDSP.multiply(32767, vDSP.clip(samples, to: -1...1)), to: &expected, rounding: .towardNearestInteger)
    var recording = WAV.Recording()
    for i in stride(from: 0, to: samples.count, by: 512) {
        samples[i..<min(i + 512, samples.count)].withUnsafeBufferPointer { recording.append($0) }
    }
    try recording.write(to: url)
    let data = try Data(contentsOf: url)
    #expect(data.count == 44 + 2 * samples.count)
    #expect(expected.withUnsafeBytes { data.dropFirst(44).elementsEqual($0) })
    let original = vDSP.divide(vDSP.integerToFloatingPoint(expected, floatingPointType: Float.self), 32767)
    let restored = try WAV.read(url)
    #expect(restored.elementsEqual(original))
    let reader = try await AudioReader.open(url)
    var decoded: [Float] = []
    while try reader.appendNext(to: &decoded) {}
    #expect(decoded.count == samples.count)
    #expect(zip(decoded, restored).allSatisfy { abs($0 - $1) < 0.0001 })
}

@Test func spectrumIndependentOfCallbackSize() {
    let samples = (0..<(512 * 32)).map { i in i < 1024 ? Float(0) : sin(Float(i) / 8) * 0.75 }
    func frames(_ size: Int) -> [[Float]] {
        let spectrum = Spectrum()
        return stride(from: 0, to: samples.count, by: size).flatMap { i in
            samples[i..<min(i + size, samples.count)].withUnsafeBufferPointer { spectrum.add($0) }
        }
    }
    let regular = frames(512)
    #expect(regular.count == 32)
    #expect(regular == frames(179))
    #expect(regular == frames(1290))
    #expect(!regular.prefix(2).contains(where: Spectrum.voiced))
    #expect(regular.dropFirst(2).contains(where: Spectrum.voiced))
}
