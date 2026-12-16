import AppKit

/// One way of showing a recording on screen.
protocol RecorderSurface: AnyObject {
    func show(live: Bool, handsFree: Bool)
    func setLevels(_ levels: [[Float]])
    func setHandsFree()
    func setProcessing()
    func setText(_ text: String)
    func hide()
}

/// The recorder: a pill at the bottom of the screen or a shape that grows out of the notch at the top. Each is
/// built the first time it is used.
final class RecorderPanel {
    var onClick: () -> Void = {}

    private var bottom: BottomRecorder?
    private var top: NotchRecorder?
    private var current: RecorderSurface?
    private var recovery: NSPanel?

    func showRecovery(_ shortcut: Shortcut?) {
        guard let screen = pointerScreen() else { return }
        recovery?.close()
        let panel = overlayPanel(level: .statusBar)
        panel.ignoresMouseEvents = true
        let message = shortcut.map { "Click a text field and press \($0.text) to paste." }
            ?? "Click a text field, then choose Paste Last Dictation from the Tinywhisper menu."
        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .white
        label.sizeToFit()
        let frame = screen.visibleFrame
        let width = min(frame.width - 40, label.frame.width + 36)
        label.maximumNumberOfLines = 0
        label.preferredMaxLayoutWidth = width - 36
        label.lineBreakMode = .byWordWrapping
        label.alignment = .center
        let height = label.fittingSize.height + 24
        panel.setFrame(NSRect(x: frame.midX - width / 2, y: frame.minY + 36, width: width, height: height), display: false)
        let view = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.9).cgColor
        view.layer?.cornerRadius = 16
        label.frame = view.bounds.insetBy(dx: 18, dy: 12)
        view.addSubview(label)
        panel.contentView = view
        recovery = panel
        panel.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self, weak panel] in
            guard let self, let panel, self.recovery === panel else { return }
            panel.close()
            self.recovery = nil
        }
    }

    func show(style: RecorderStyle, position: RecorderPosition, live: Bool, handsFree: Bool) {
        recovery?.close()
        recovery = nil
        current?.hide()
        current = nil
        guard style != .hidden else { return }
        let surface: RecorderSurface
        switch position {
        case .top: surface = top ?? { let t = NotchRecorder(); top = t; return t }()
        case .bottom:
            surface = bottom ?? {
                let b = BottomRecorder()
                b.onClick = { [weak self] in self?.onClick() }
                bottom = b
                return b
            }()
        }
        surface.show(live: style == .text && live, handsFree: handsFree)
        current = surface
    }

    func setLevels(_ levels: [[Float]]) { current?.setLevels(levels) }
    func setHandsFree() { current?.setHandsFree() }
    func setProcessing() { current?.setProcessing() }
    func setText(_ text: String) { current?.setText(text) }

    func hide() {
        current?.hide()
        current = nil
    }
}

/// A pill at the bottom of the screen with the live text in a card above it.
private final class BottomRecorder: RecorderSurface {
    var onClick: () -> Void = {}

    private var panel = overlayPanel(level: .statusBar)
    private let pill = PillView(frame: NSRect(origin: .zero, size: BottomRecorder.pillSize))
    private let card = TranscriptView(inset: 18)
    private let pillInk = InkView()
    private let cardInk = InkView()
    private var live = true
    /// Counts showings, so a hide that finishes after the next show leaves it alone.
    private var shown = 0
    private static let width: CGFloat = 480
    private static let pillSize = NSSize(width: 124, height: 40)

    init() {
        let root = NSView()
        root.wantsLayer = true
        pill.onClick = { [weak self] in self?.onClick() }
        pillInk.cornerRadius = Self.pillSize.height / 2
        pillInk.contentView = pill
        cardInk.cornerRadius = 22
        cardInk.contentView = card
        root.addSubview(cardInk)
        root.addSubview(pillInk)
        panel.contentView = root
    }

    func show(live: Bool, handsFree: Bool) {
        self.live = live
        shown += 1
        panel = onActiveSpace(panel)
        pill.reset(handsFree: handsFree)
        cardInk.isHidden = true
        card.text = ""
        layout()
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 1 }
        scale(from: 0.8, to: 1, spring: true)
    }

    func setLevels(_ levels: [[Float]]) { pill.meter.push(levels) }
    func setHandsFree() { pill.setHandsFree() }
    func setProcessing() { pill.setProcessing() }

    func setText(_ text: String) {
        guard live, !text.isEmpty else { return }
        card.text = text
        if cardInk.isHidden {
            cardInk.isHidden = false
            rise(cardInk)
        }
        layout()
    }

    func hide() {
        guard panel.isVisible else { return }
        scale(from: 1, to: 0.9, spring: false)
        let showing = shown
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.16; panel.animator().alphaValue = 0 }) { [weak self] in
            guard let self, shown == showing else { return }
            panel.orderOut(nil)
            pill.meter.stop()
        }
    }

    private func layout() {
        let gap: CGFloat = 10
        let shown = !cardInk.isHidden
        let cardHeight = shown ? card.height(width: Self.width) : 0
        let height = Self.pillSize.height + (shown ? gap + cardHeight : 0)
        pillInk.frame = NSRect(origin: NSPoint(x: (Self.width - Self.pillSize.width) / 2, y: 0), size: Self.pillSize)
        cardInk.frame = NSRect(x: 0, y: Self.pillSize.height + gap, width: Self.width, height: cardHeight)
        let area = pointerScreen()?.visibleFrame ?? .zero
        panel.setFrame(NSRect(x: area.midX - Self.width / 2, y: area.minY + 20, width: Self.width, height: height),
                       display: true)
    }

    /// Scales everything in the panel about the bottom center, where the pill sits.
    private func scale(from: CGFloat, to: CGFloat, spring: Bool) {
        guard !Motion.reduced, let layer = panel.contentView?.layer else { return }
        let cx = Self.width / 2
        func t(_ k: CGFloat) -> CATransform3D {
            CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(-cx, 0, 0), CATransform3DMakeScale(k, k, 1)),
                                CATransform3DMakeTranslation(cx, 0, 0))
        }
        let a: CABasicAnimation
        if spring {
            let s = CASpringAnimation(perceptualDuration: 0.42, bounce: 0.28)
            a = s
            a.duration = s.settlingDuration
        } else {
            a = CABasicAnimation()
            a.duration = 0.16
            a.timingFunction = CAMediaTimingFunction(name: .easeIn)
        }
        a.keyPath = "sublayerTransform"
        a.fromValue = t(from)
        a.toValue = t(to)
        a.fillMode = .forwards
        a.isRemovedOnCompletion = spring
        layer.add(a, forKey: "scale")
    }

    /// Fades a view in while it rises a few points.
    private func rise(_ view: NSView) {
        guard let layer = view.layer else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.2
        let move = CASpringAnimation(perceptualDuration: 0.4, bounce: 0.15)
        move.keyPath = "transform.translation.y"
        move.fromValue = Motion.reduced ? 0 : -8
        move.toValue = 0
        let group = CAAnimationGroup()
        group.animations = [fade, move]
        group.duration = move.settlingDuration
        layer.add(group, forKey: "rise")
    }
}

/// A rounded ink surface holding one view.
private final class InkView: NSView {
    var cornerRadius: CGFloat = 0 {
        didSet { layer?.cornerRadius = cornerRadius }
    }
    var contentView: NSView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let contentView { addSubview(contentView) }
            needsLayout = true
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer!.backgroundColor = NSColor(srgbRed: 0.04, green: 0.04, blue: 0.043, alpha: 0.97).cgColor
        layer!.borderColor = NSColor(white: 1, alpha: 0.14).cgColor
        layer!.borderWidth = 1
        layer!.cornerCurve = .continuous
    }

    convenience init() { self.init(frame: .zero) }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        contentView?.frame = bounds
    }
}

/// The pill's contents: the hands-free dot and the level meter.
private final class PillView: NSView {
    var onClick: () -> Void = {}
    let meter = LevelMeter(count: 17, height: 24)
    private let dot = RecordingDot()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        dot.frame = NSRect(x: 15, y: frame.height / 2 - 3, width: 6, height: 6)
        layer!.addSublayer(dot)
        meter.frame.origin = NSPoint(x: (frame.width - meter.frame.width) / 2 + 5, y: (frame.height - meter.frame.height) / 2)
        addSubview(meter)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) { onClick() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    func reset(handsFree: Bool) {
        meter.reset()
        dot.removeAllAnimations()
        dot.isHidden = !handsFree
    }

    func setHandsFree() {
        guard dot.isHidden else { return }
        dot.isHidden = false
        dot.pop()
        dot.breathe()
    }

    func setProcessing() {
        dot.removeAllAnimations()
        dot.isHidden = true
        meter.setProcessing()
    }
}
