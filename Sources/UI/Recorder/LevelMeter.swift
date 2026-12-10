import AppKit

/// Bars that stand still and move with the voice. Mirrored from the middle, each follows one band of the
/// `Spectrum`: low tones in the middle, high ones at the ends, so a vowel swells the center and an "s" flicks the
/// edges. Each bar is a spring pulled toward its band, so it rises, overshoots a touch and settles instead of jumping.
/// Frames are played back at the pace they were recorded. In silence the bars rest as dots and nothing is redrawn;
/// while the text is being written a wave runs through them.
final class LevelMeter: NSView {
    private var bars: [CALayer] = []
    private var height: [CGFloat], speed: [CGFloat], target: [CGFloat]
    /// Each bar's band, as a position between bands, and how tall it may get: the ends a little shorter.
    private let band: [CGFloat], reach: [CGFloat]
    private var queue: [[Float]] = []
    private var clock: Double = 0
    private var last: CFTimeInterval = 0
    private var link: CADisplayLink?
    private let barWidth: CGFloat = 3, gap: CGFloat = 2

    static let ink = NSColor(srgbRed: 0.95, green: 0.95, blue: 0.94, alpha: 1).cgColor

    /// The width `count` bars need.
    static func width(_ count: Int) -> CGFloat { CGFloat(count) * 5 - 2 }

    init(count: Int, height: CGFloat) {
        let mid = CGFloat(count - 1) / 2
        band = (0..<count).map { abs(CGFloat($0) - mid) / mid * CGFloat(Spectrum.bands - 1) }
        reach = (0..<count).map { 1 - 0.3 * pow(abs(CGFloat($0) - mid) / mid, 2) }
        self.height = Array(repeating: 0, count: count)
        speed = Array(repeating: 0, count: count)
        target = Array(repeating: 0, count: count)
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width(count), height: height))
        wantsLayer = true
        for i in 0..<count {
            let b = CALayer()
            b.backgroundColor = Self.ink
            b.cornerRadius = barWidth / 2
            b.frame = NSRect(x: CGFloat(i) * (barWidth + gap), y: (height - barWidth) / 2, width: barWidth, height: barWidth)
            layer!.addSublayer(b)
            bars.append(b)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func reset() {
        stop()
        queue = []
        clock = 0
        for i in bars.indices { height[i] = 0; speed[i] = 0; target[i] = 0 }
        draw()
    }

    /// New `Spectrum` frames, oldest first.
    func push(_ frames: [[Float]]) {
        guard bars.first?.animation(forKey: "wave") == nil else { return }
        if let link, link.isPaused {
            guard frames.contains(where: { ($0.max() ?? 0) > 0 }) else { return }
            queue = frames
            clock = 0
            last = 0
            link.isPaused = false
            return
        }
        queue += frames
        if queue.count > 8 { queue.removeFirst(queue.count - 8) }
        guard link == nil else { return }
        let l = displayLink(target: self, selector: #selector(tick))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        l.add(to: .main, forMode: .common)
        link = l
        last = 0
    }

    func setProcessing() {
        stop()
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.25)
        for i in bars.indices { height[i] = 0; speed[i] = 0 }
        draw(animated: true)
        CATransaction.commit()
        guard !Motion.reduced else { return }
        let now = CACurrentMediaTime() + 0.2
        for (i, b) in bars.enumerated() {
            let wave = CAKeyframeAnimation(keyPath: "bounds.size.height")
            wave.values = [barWidth, 11, barWidth, barWidth]
            wave.keyTimes = [0, 0.18, 0.4, 1]
            wave.duration = 1.1
            wave.repeatCount = .infinity
            wave.beginTime = now + Double(i) * 0.045
            wave.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeIn),
                                    CAMediaTimingFunction(name: .linear)]
            b.add(wave, forKey: "wave")
        }
    }

    func stop() {
        link?.invalidate()
        link = nil
        bars.forEach { $0.removeAllAnimations() }
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = last == 0 ? 1 / 60 : min(1 / 20, now - last)
        last = now
        clock += dt
        while clock >= Spectrum.duration, !queue.isEmpty {
            aim(at: queue.removeFirst())
            clock -= Spectrum.duration
        }
        if queue.isEmpty { clock = min(clock, Spectrum.duration) }
        let stiffness: CGFloat = 380, damping: CGFloat = Motion.reduced ? 39 : 24
        var moving = false
        for i in bars.indices {
            let force = stiffness * (target[i] - height[i]) - damping * speed[i]
            speed[i] += force * CGFloat(dt)
            height[i] = max(0, height[i] + speed[i] * CGFloat(dt))
            moving = moving || target[i] > 0 || height[i] > 0.001 || abs(speed[i]) > 0.01
        }
        draw()
        if !moving && queue.isEmpty { link.isPaused = true }
    }

    private func aim(at frame: [Float]) {
        for i in bars.indices {
            let lo = Int(band[i]), hi = min(lo + 1, frame.count - 1), t = band[i] - CGFloat(lo)
            let level = CGFloat(frame[lo]) * (1 - t) + CGFloat(frame[hi]) * t
            target[i] = level * reach[i] * 0.9
        }
    }

    private func draw(animated: Bool = false) {
        let room = bounds.height - barWidth
        if !animated {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
        }
        for (b, h) in zip(bars, height) {
            b.bounds.size.height = barWidth + room * min(1, h)
            b.position.y = bounds.height / 2
        }
        if !animated { CATransaction.commit() }
    }
}
