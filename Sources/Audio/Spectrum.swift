import Accelerate

/// How loud the voice is in a few frequency bands, frame by frame, scaled to what this microphone and this room
/// sound like. It follows the noise floor and the recent loudest moments and maps the span between them onto 0...1,
/// so a quiet mic and a loud one both fill the meter, and room noise stays at the bottom. The floor starts at the
/// first frame, so even the first second reads the room right.
final class Spectrum {
    static let frame = 512
    static let duration = Double(frame) / 16000
    static let bands = 6

    private let setup = vDSP_create_fftsetup(9, FFTRadix(kFFTRadix2))!
    private let window: [Float] = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: frame, isHalfWindow: false)
    /// The FFT bins of each band, log-spaced from 125 Hz to 6 kHz.
    private let edges: [Int] = (0...bands).map { i in
        Int(125 * pow(48, Double(i) / Double(bands)) / (16000 / Double(frame)))
    }
    /// Whether a frame holds more than room noise: some band a few dB above the floor. Set low, so a soft word
    /// ending still counts.
    static func voiced(_ frame: [Float]) -> Bool { (frame.max() ?? 0) > 0.12 }

    private var pending: [Float] = []
    private var x = [Float](repeating: 0, count: frame)
    private var real = [Float](repeating: 0, count: frame / 2)
    private var imag = [Float](repeating: 0, count: frame / 2)
    private var power = [Float](repeating: 0, count: frame / 2)
    private var noise: Float?
    private var peak: Float = -50

    deinit { vDSP_destroy_fftsetup(setup) }

    func add(_ samples: UnsafeBufferPointer<Float>) -> [[Float]] {
        if samples.count == Self.frame, pending.isEmpty { return [scale(decibels(samples))] }
        pending.append(contentsOf: samples)
        var out: [[Float]] = []
        while pending.count >= Self.frame {
            let db = pending.withUnsafeBufferPointer { decibels(UnsafeBufferPointer(rebasing: $0.prefix(Self.frame))) }
            out.append(scale(db))
            pending.removeFirst(Self.frame)
        }
        return out
    }

    /// The level of each band in dB, tilted up 4 dB a band so the quieter high end of a voice still shows.
    private func decibels(_ frame: UnsafeBufferPointer<Float>) -> [Float] {
        let n = Self.frame
        vDSP_vmul(frame.baseAddress!, 1, window, 1, &x, 1, vDSP_Length(n))
        real.withUnsafeMutableBufferPointer { r in
            imag.withUnsafeMutableBufferPointer { i in
                var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                x.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(n / 2)) }
                vDSP_fft_zrip(setup, &split, 1, 9, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &power, 1, vDSP_Length(n / 2))
            }
        }
        return (0..<Self.bands).map { b in
            let lo = edges[b], hi = max(edges[b + 1], lo + 1)
            let mean = power[lo..<hi].reduce(0, +) / Float(hi - lo) / Float(n * n)
            return 10 * log10(mean + 1e-12) + Float(b) * 4
        }
    }

    /// Maps each band between the noise floor and the recent peak. The floor sinks at once and rises slowly; the
    /// peak rises at once and sinks a few dB a second, so a voice that gets quieter is soon shown full again.
    private func scale(_ db: [Float]) -> [Float] {
        let loudest = db.max() ?? -120
        let dt = Float(Self.duration)
        let floor = max(-100, min(loudest, (noise ?? loudest) + 2 * dt))
        noise = floor
        peak = max(loudest > peak ? loudest : peak - 4 * dt, floor + 24)
        let low = floor + 6
        return db.map { min(1, max(0, ($0 - low) / (peak - low))) }
    }
}
