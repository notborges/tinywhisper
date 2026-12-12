import AppKit

/// The live transcript. It grows to a few lines and then stays that tall: new lines push the text up and the
/// oldest fade out at the top edge.
final class TranscriptView: NSView {
    private let label = NSTextField(wrappingLabelWithString: "")
    private let inset: CGFloat
    private let lines = 3
    private let fade = CAGradientLayer()

    private var measured: (width: CGFloat, height: CGFloat)?
    var text: String {
        get { label.stringValue }
        set {
            let shown = tail(newValue)
            guard shown != label.stringValue else { return }
            let fresh = label.stringValue.isEmpty
            measured = nil
            let before = label.frame.height
            label.stringValue = shown
            placeLabel()
            scroll(by: label.frame.height - before, fresh: fresh)
        }
    }

    init(inset: CGFloat, size: CGFloat = 14.5) {
        self.inset = inset
        super.init(frame: .zero)
        wantsLayer = true
        layer!.masksToBounds = true
        label.font = .systemFont(ofSize: size)
        label.textColor = NSColor(cgColor: LevelMeter.ink)
        label.lineBreakMode = .byWordWrapping
        label.wantsLayer = true
        addSubview(label)
        fade.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor]
        layer!.mask = fade
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The height to show the text in at this width: all of it, up to the line limit.
    func height(width: CGFloat) -> CGFloat {
        min(textHeight(width: width - 2 * inset), limit) + 2 * inset - 4
    }

    override func layout() {
        super.layout()
        placeLabel()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = bounds
        let edge = min(0.45, (inset + 6) / max(bounds.height, 1))
        fade.locations = [0, NSNumber(value: edge), 1]
        fade.startPoint = CGPoint(x: 0.5, y: 1)
        fade.endPoint = CGPoint(x: 0.5, y: 0)
        CATransaction.commit()
    }

    /// Pins the text's last line to the bottom; whatever doesn't fit runs off the top.
    private func placeLabel() {
        let width = bounds.width - 2 * inset
        guard width > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        label.frame = NSRect(x: inset, y: inset - 2, width: width, height: textHeight(width: width))
        CATransaction.commit()
    }

    /// New lines slide the text up from where it was; a rewrite of the same length crossfades.
    private func scroll(by delta: CGFloat, fresh: Bool) {
        guard let layer = label.layer, !fresh else { return }
        if delta > 0.5 && !Motion.reduced {
            let move = CASpringAnimation(perceptualDuration: 0.4, bounce: 0)
            move.keyPath = "transform.translation.y"
            move.fromValue = -delta
            move.toValue = 0
            move.isAdditive = true
            move.duration = move.settlingDuration
            layer.add(move, forKey: "scroll")
        } else {
            let crossfade = CATransition()
            crossfade.type = .fade
            crossfade.duration = 0.18
            layer.add(crossfade, forKey: "text")
        }
    }

    private lazy var limit: CGFloat = {
        let font = label.font ?? .systemFont(ofSize: 14.5)
        return ceil(NSLayoutManager().defaultLineHeight(for: font)) * CGFloat(lines)
    }()

    private func textHeight(width: CGFloat) -> CGFloat {
        if let measured, measured.width == width { return measured.height }
        let height = ceil(label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 10_000)).height)
        measured = (width, height)
        return height
    }

    /// The end of the text, cut at a word. Far more than fits, so the cut never shows.
    private func tail(_ s: String) -> String {
        let limit = 1200
        let cut = s.suffix(limit)
        guard cut.startIndex != s.startIndex else { return s }
        let start = cut.firstIndex(of: " ").map { cut.index(after: $0) } ?? cut.startIndex
        return String(cut[start...])
    }
}
