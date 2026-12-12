import SwiftUI

/// A small outlined label: a fact about something, not a control.
struct Tag: View {
    let text: String
    var symbol: String?
    var tint: Color = Palette.ink2

    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.system(size: 9.5, weight: .semibold)) }
            Text(text).font(Typo.caption)
        }
        .padding(.horizontal, 9)
        .frame(height: 22)
        .foregroundStyle(tint)
        .overlay(Capsule().strokeBorder(tint.opacity(0.3)))
    }
}

/// A status light. It breathes while something is in progress, a ring animated by Core Animation on its own.
struct StatusDot: View {
    var color: Color
    var breathing = false

    var body: some View {
        Circle().fill(color).frame(width: 7, height: 7)
            .background {
                if breathing { Breath(color: color).frame(width: 7, height: 7) }
            }
    }
}

private struct Breath: NSViewRepresentable {
    let color: Color

    func makeNSView(context: Context) -> BreathView { BreathView() }
    func updateNSView(_ view: BreathView, context: Context) { view.color = color }
}

private final class BreathView: NSView {
    private let ring = CALayer()

    var color: Color = .clear {
        didSet { paint() }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.addSublayer(ring)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.frame = bounds
        ring.cornerRadius = bounds.width / 2
        CATransaction.commit()
        guard ring.animation(forKey: "breath") == nil, !Motion.reduced else { return }
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 1
        grow.toValue = 2.4
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        let breath = CAAnimationGroup()
        breath.animations = [grow, fade]
        breath.duration = 1.4
        breath.timingFunction = CAMediaTimingFunction(name: .easeOut)
        breath.repeatCount = .infinity
        ring.add(breath, forKey: "breath")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    private func paint() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            ring.backgroundColor = NSColor(color).withAlphaComponent(0.35).cgColor
        }
    }
}

/// An empty place, said plainly.
struct EmptyState: View {
    let symbol: String
    let text: String

    var body: some View {
        VStack(spacing: Space.x3) {
            Image(systemName: symbol).font(.system(size: 20, weight: .light)).foregroundStyle(Palette.ink3)
            Text(text).font(Typo.body).foregroundStyle(Palette.ink2)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.x10)
        .overlay {
            RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                .strokeBorder(Palette.hairline, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }
    }
}

/// A figure in mono. Its digits roll when it changes under an animation, as when a dictation lands.
struct Stat: View {
    let value: Double
    let label: String
    var format: (Double) -> String = { Int($0).formatted() }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.x1) {
            Text(format(value))
                .font(Typo.number).foregroundStyle(Palette.ink).monospacedDigit().lineLimit(1)
                .contentTransition(.numericText(value: value))
            Text(label).font(Typo.callout).foregroundStyle(Palette.ink2).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A short confirmation that rises from the bottom of the window and leaves by itself.
@Observable final class Toaster {
    struct Toast: Equatable {
        let id = UUID()
        let symbol: String
        let text: String
    }

    private(set) var current: Toast?

    func show(_ text: String, symbol: String = "checkmark") {
        let toast = Toast(symbol: symbol, text: text)
        withMotion(Motion.smooth) { current = toast }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            guard self?.current == toast else { return }
            withMotion(Motion.smooth) { self?.current = nil }
        }
    }
}

struct ToastView: View {
    let toast: Toaster.Toast

    var body: some View {
        HStack(spacing: Space.x2) {
            Image(systemName: toast.symbol).font(.system(size: 11, weight: .bold))
            Text(toast.text).font(Typo.callout.weight(.medium))
        }
        .foregroundStyle(Palette.onInk)
        .padding(.horizontal, Space.x4)
        .frame(height: 34)
        .background(Palette.ink, in: Capsule())
        .modifier(Elevation.lift(true))
        .transition(.asymmetric(insertion: .offset(y: 8).combined(with: .opacity), removal: .opacity))
        .id(toast.id)
    }
}

struct Notice: View {
    let text: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Space.x3) {
            StatusDot(color: Palette.attention).padding(.top, 6)
            Text(text).font(Typo.body).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
            Spacer()
            IconButton(symbol: "xmark", help: "Dismiss", action: dismiss)
        }
        .padding(Space.x4)
        .background(Palette.attention.opacity(0.07), in: .rounded(Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).strokeBorder(Palette.attention.opacity(0.4)))
    }
}

/// Progress as a thin line that fills from the left.
struct ProgressLine: View {
    let value: Double

    var body: some View {
        GeometryReader { g in
            Capsule().fill(Palette.hairline)
                .overlay(alignment: .leading) {
                    Capsule().fill(Palette.ink).frame(width: max(4, g.size.width * min(max(value, 0), 1)))
                }
        }
        .frame(height: 4)
        .animation(Motion.smooth, value: value)
    }
}
