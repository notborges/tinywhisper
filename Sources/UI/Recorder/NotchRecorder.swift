import AppKit

/// The recorder at the top of the screen. On a screen with a notch it starts as the notch itself and grows
/// sideways: a dot and the elapsed time on the left, the level meter on the right. Live text makes it grow
/// down, never wider. When the text is written it shrinks back into the notch. Without a notch it hangs from the menu bar.
final class NotchRecorder: RecorderSurface {
    private var panel = overlayPanel(level: NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3))
    private let view = NotchView(frame: NSRect(x: 0, y: 0, width: NotchRecorder.size.width, height: NotchRecorder.size.height))
    private var live = true
    private var timer: Timer?
    private var started = Date()
    /// Counts showings, so a hide that finishes after the next show leaves it alone.
    private var shown = 0
    private static let size = NSSize(width: 620, height: 240)

    init() {
        panel.ignoresMouseEvents = true
        panel.contentView = view
    }

    func show(live: Bool, handsFree: Bool) {
        self.live = live
        shown += 1
        guard let screen = pointerScreen() else { return }
        panel = onActiveSpace(panel)
        view.notch = Notch(screen: screen)
        panel.setFrame(NSRect(x: screen.frame.midX - Self.size.width / 2, y: screen.frame.maxY - Self.size.height,
                              width: Self.size.width, height: Self.size.height), display: false)
        view.reset(handsFree: handsFree)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        view.morph(to: .compact, spring: true)
        started = Date()
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    func setLevels(_ levels: [[Float]]) { view.meter.push(levels) }
    func setHandsFree() { view.setHandsFree() }

    func setProcessing() {
        timer?.invalidate()
        view.setProcessing()
    }

    func setText(_ text: String) {
        guard live, !text.isEmpty else { return }
        view.transcript.text = text
        view.morph(to: .expanded, spring: true)
    }

    func hide() {
        timer?.invalidate()
        guard panel.isVisible else { return }
        view.morph(to: .closed, spring: false)
        let hasNotch = view.notch.width > 0, showing = shown
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak self] in
            guard let self, shown == showing else { return }
            if hasNotch {
                close()
            } else {
                NSAnimationContext.runAnimationGroup({ $0.duration = 0.1; self.panel.animator().alphaValue = 0 }) { [weak self] in
                    guard let self, shown == showing else { return }
                    close()
                }
            }
        }
    }

    private func close() {
        panel.orderOut(nil)
        view.meter.stop()
    }

    private func tick() {
        let s = Int(Date().timeIntervalSince(started))
        view.time.stringValue = String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Where the notch is, or the menu bar when there is none.
struct Notch {
    var width: CGFloat = 0
    var height: CGFloat = 24

    init() {}

    init(screen: NSScreen) {
        let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        if screen.safeAreaInsets.top > 0, let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            width = screen.frame.width - l.width - r.width
            height = screen.safeAreaInsets.top
        } else {
            height = max(24, menuBar)
        }
    }
}

private final class NotchView: NSView {
    enum State { case closed, compact, expanded }

    var notch = Notch()
    let meter = LevelMeter(count: 11, height: 20)
    let time = NSTextField(labelWithString: "0:00")
    let transcript = TranscriptView(inset: 18, size: 13.5)
    private let shape = CAShapeLayer()
    private let mask = CAShapeLayer()
    private let content = NSView()
    private let dot = RecordingDot()

    private let wing: CGFloat = 80

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        shape.fillColor = NSColor.black.cgColor
        layer!.addSublayer(shape)
        content.frame = bounds
        content.wantsLayer = true
        content.layer!.mask = mask
        addSubview(content)
        time.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
        time.textColor = NSColor(white: 1, alpha: 0.85)
        content.addSubview(time)
        content.layer!.addSublayer(dot)
        content.addSubview(meter)
        content.addSubview(transcript)
    }

    required init?(coder: NSCoder) { fatalError() }

    func reset(handsFree: Bool) {
        transcript.text = ""
        meter.reset()
        time.textColor = NSColor(white: 1, alpha: 0.85)
        dot.removeAllAnimations()
        dot.opacity = 1
        if handsFree { dot.breathe() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        apply(path(for: .closed))
        content.layer!.opacity = 0
        CATransaction.commit()
    }

    func setHandsFree() {
        dot.pop()
        dot.breathe()
    }

    func setProcessing() {
        dot.removeAllAnimations()
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.25)
        dot.opacity = 0.25
        CATransaction.commit()
        time.textColor = NSColor(white: 1, alpha: 0.45)
        meter.setProcessing()
    }

    /// Animates the shape, and the mask that reveals the contents, to a state.
    func morph(to next: State, spring: Bool) {
        layoutContents()
        let target = path(for: next)
        let from = shape.presentation()?.path ?? shape.path
        let a: CABasicAnimation
        if spring && !Motion.reduced {
            let s = CASpringAnimation(perceptualDuration: next == .expanded ? 0.45 : 0.5, bounce: 0.22)
            a = s
            a.duration = s.settlingDuration
        } else {
            a = CABasicAnimation()
            a.duration = Motion.reduced ? 0.15 : 0.3
            a.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
        }
        a.keyPath = "path"
        a.fromValue = from
        a.toValue = target
        shape.add(a, forKey: "path")
        mask.add(a, forKey: "path")
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = content.layer!.presentation()?.opacity ?? content.layer!.opacity
        fade.toValue = next == .closed ? 0 : 1
        fade.duration = next == .closed ? 0.12 : 0.25
        fade.beginTime = CACurrentMediaTime() + (next == .compact && fade.fromValue as? Float == 0 ? 0.08 : 0)
        fade.fillMode = .backwards
        content.layer!.add(fade, forKey: "fade")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        apply(target)
        content.layer!.opacity = next == .closed ? 0 : 1
        CATransaction.commit()
    }

    private func apply(_ p: CGPath) {
        shape.path = p
        mask.path = p
    }

    private var compactWidth: CGFloat { notch.width + 2 * wing }

    private func size(for s: State) -> (width: CGFloat, height: CGFloat, radius: CGFloat, ear: CGFloat) {
        switch s {
        case .closed:
            return notch.width > 0 ? (notch.width, notch.height, 10, 0) : (compactWidth * 0.6, notch.height * 0.6, 8, 0)
        case .compact:
            return (compactWidth, notch.height, 13, 7)
        case .expanded:
            return (compactWidth, notch.height + transcript.height(width: compactWidth) + 2, 22, 7)
        }
    }

    /// The outline: flush with the top edge, flaring into it at the top corners, rounded at the bottom. Every state
    /// uses the same run of segments so the outline can be animated between them.
    private func path(for s: State) -> CGPath {
        let (w, h, r, e) = size(for: s)
        let top = bounds.height, bottom = top - h
        let x0 = bounds.midX - w / 2, x1 = bounds.midX + w / 2
        let k: CGFloat = 0.45
        let p = CGMutablePath()
        p.move(to: CGPoint(x: x0 - e, y: top))
        p.addQuadCurve(to: CGPoint(x: x0, y: top - e), control: CGPoint(x: x0, y: top))
        p.addLine(to: CGPoint(x: x0, y: bottom + r))
        p.addCurve(to: CGPoint(x: x0 + r, y: bottom), control1: CGPoint(x: x0, y: bottom + r * k),
                   control2: CGPoint(x: x0 + r * k, y: bottom))
        p.addLine(to: CGPoint(x: x1 - r, y: bottom))
        p.addCurve(to: CGPoint(x: x1, y: bottom + r), control1: CGPoint(x: x1 - r * k, y: bottom),
                   control2: CGPoint(x: x1, y: bottom + r * k))
        p.addLine(to: CGPoint(x: x1, y: top - e))
        p.addQuadCurve(to: CGPoint(x: x1 + e, y: top), control: CGPoint(x: x1, y: top))
        p.closeSubpath()
        return p
    }

    /// Places the contents for the compact width: the dot and time in the left wing, the meter in the right one,
    /// the text below the notch.
    private func layoutContents() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let band = bounds.height - notch.height / 2
        let left = bounds.midX - compactWidth / 2, right = bounds.midX + compactWidth / 2
        dot.frame = NSRect(x: left + 20, y: band - 3.5, width: 7, height: 7)
        time.sizeToFit()
        time.frame.origin = NSPoint(x: left + 33, y: band - time.frame.height / 2)
        meter.frame.origin = NSPoint(x: right - 20 - meter.frame.width, y: band - meter.frame.height / 2)
        let (w, h, _, _) = size(for: .expanded)
        transcript.frame = NSRect(x: bounds.midX - w / 2, y: bounds.height - h, width: w, height: h - notch.height)
        CATransaction.commit()
    }
}
