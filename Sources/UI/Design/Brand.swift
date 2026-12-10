import AppKit
import SwiftUI

/// The notch outline: flush with the top edge, flaring into it at the corners, rounded at the bottom.
struct NotchShape: Shape {
    var radius: CGFloat = 0.42
    var ear: CGFloat = 0.16

    func path(in r: CGRect) -> Path {
        Path(Self.outline(r, radius: r.height * radius, ear: r.height * ear))
    }

    /// The outline in a rect whose y grows downward; the ears reach `ear` past each side.
    static func outline(_ r: CGRect, radius: CGFloat, ear: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: r.minX - ear, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY + ear), control: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - radius))
        p.addQuadCurve(to: CGPoint(x: r.minX + radius, y: r.maxY), control: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - radius, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY - radius), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + ear))
        p.addQuadCurve(to: CGPoint(x: r.maxX + ear, y: r.minY), control: CGPoint(x: r.maxX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// The mark: the notch with the recorder in it. While `live` its bars move like a voice, animated by Core Animation
/// on its own rather than redrawn by SwiftUI every frame.
struct NotchMark: View {
    var width: CGFloat
    var live = false
    static let bars: [CGFloat] = [0.35, 0.8, 0.55, 1.0, 0.45]

    var body: some View {
        ZStack {
            NotchShape().fill(Palette.ink)
            MarkBars(width: width, live: live)
        }
        .frame(width: width, height: width * 0.5)
    }
}

private struct MarkBars: NSViewRepresentable {
    let width: CGFloat
    let live: Bool

    func makeNSView(context: Context) -> MarkBarsView { MarkBarsView(width: width) }
    func updateNSView(_ view: MarkBarsView, context: Context) { view.live = live }
}

private final class MarkBarsView: NSView {
    private var bars: [CALayer] = []
    private let width: CGFloat
    private var heights: [CGFloat] { NotchMark.bars.map { width * 0.25 * $0 } }

    var live = false {
        didSet { if live != oldValue { animate() } }
    }

    init(width: CGFloat) {
        self.width = width
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: width * 0.5))
        wantsLayer = true
        for _ in NotchMark.bars {
            let bar = CALayer()
            bar.cornerRadius = width * 0.0275
            layer?.addSublayer(bar)
            bars.append(bar)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let w = width * 0.055, total = w * 9
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: w, height: heights[i])
            bar.position = CGPoint(x: bounds.midX - total / 2 + w / 2 + CGFloat(i) * 2 * w, y: bounds.midY)
        }
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            for bar in bars { bar.backgroundColor = NSColor(Palette.onInk).cgColor }
        }
    }

    /// Each bar loops through its own heights on its own period, so together they never visibly repeat.
    private func animate() {
        for (i, bar) in bars.enumerated() {
            bar.removeAnimation(forKey: "voice")
            guard live, !Motion.reduced else { continue }
            let h = heights[i], low = max(width * 0.06, h * 0.4)
            let voice = CAKeyframeAnimation(keyPath: "bounds.size.height")
            voice.values = [h, low, h * 0.85, low * 1.2, h * 0.6, h].map { max(width * 0.06, $0) }
            voice.duration = 0.9 + Double(i) * 0.17
            voice.repeatCount = .infinity
            voice.calculationMode = .cubic
            voice.beginTime = CACurrentMediaTime() - Double(i) * 0.23
            bar.add(voice, forKey: "voice")
        }
    }
}

/// The recorder pill as drawn in previews.
struct PillPreview: View {
    var bars: [CGFloat] = [0.25, 0.5, 0.85, 0.4, 1, 0.65, 0.35, 0.8, 0.55, 0.3, 0.6, 0.2, 0.4]
    var scale: CGFloat = 1

    var body: some View {
        HStack(spacing: 3 * scale) {
            ForEach(bars.indices, id: \.self) { i in
                Capsule().fill(Color(white: 0.95)).frame(width: 2.5 * scale, height: (4 + bars[i] * 16) * scale)
            }
        }
        .frame(width: 116 * scale, height: 38 * scale)
        .background(Color(white: 0.04), in: Capsule())
    }
}
