import AppKit

/// A red dot that pops in and can breathe, to say a recording is running on its own.
final class RecordingDot: CALayer {
    override init() {
        super.init()
        backgroundColor = NSColor(srgbRed: 0.94, green: 0.36, blue: 0.3, alpha: 1).cgColor
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }

    override var bounds: CGRect {
        didSet { cornerRadius = bounds.width / 2 }
    }

    func pop() {
        removeAllAnimations()
        guard !Motion.reduced else { return }
        let pop = CASpringAnimation(perceptualDuration: 0.35, bounce: 0.4)
        pop.keyPath = "transform.scale"
        pop.fromValue = 0.2
        pop.toValue = 1
        pop.duration = pop.settlingDuration
        add(pop, forKey: "pop")
    }

    func breathe() {
        let b = CABasicAnimation(keyPath: "opacity")
        b.fromValue = 1
        b.toValue = 0.4
        b.duration = 0.9
        b.autoreverses = true
        b.repeatCount = .infinity
        b.beginTime = CACurrentMediaTime() + 0.3
        b.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        add(b, forKey: "breathe")
    }
}
