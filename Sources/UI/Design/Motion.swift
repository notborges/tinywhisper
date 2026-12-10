import AppKit
import SwiftUI

/// Motion shows a change of state and nothing else: where you went (the sidebar selection), what changed (a switch,
/// a finished step, an item added or removed, a new number) or what the app is doing (the recorder, the mark while
/// recording). Hover and press change color at once, as native controls do, never size or position, since an
/// animation lays out the window on every frame.
enum Motion {
    /// A control settling into its new state.
    static let snappy = Animation.spring(duration: 0.22, bounce: 0)
    /// Content appearing, leaving or rearranging.
    static let smooth = Animation.spring(duration: 0.32, bounce: 0)
    /// A quick fade: a focus ring, the clear button of a field, a drop target.
    static let hover = Animation.easeOut(duration: 0.12)

    static var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// The animation to use, or a plain fade when Reduce Motion is on.
    static func pick(_ animation: Animation) -> Animation { reduced ? .easeInOut(duration: 0.15) : animation }
}

func withMotion<R>(_ animation: Animation, _ body: () throws -> R) rethrows -> R {
    try withAnimation(Motion.pick(animation), body)
}

extension View {
    func hovering(_ hover: Binding<Bool>) -> some View {
        onHover { hover.wrappedValue = $0 }
    }

    /// The pointing hand over anything that does something when clicked.
    func clickable(_ enabled: Bool = true) -> some View { pointerStyle(enabled ? .link : nil) }
}
