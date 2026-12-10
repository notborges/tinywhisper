import AppKit
import SwiftUI

private func dynamic(_ light: UInt32, _ dark: UInt32, alpha: CGFloat = 1) -> Color {
    func c(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255,
                blue: CGFloat(v & 0xFF) / 255, alpha: alpha)
    }
    return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? c(dark) : c(light) })
}

/// Color roles. Monochrome, like hardware: black, graphite, steel and paper. Red means one thing, a recording
/// is live; amber means something needs doing.
enum Palette {
    /// Behind everything: the sidebar and the window edge.
    static let canvas = dynamic(0xECECEA, 0x0A0A0B)
    /// The sheet that holds a page.
    static let surface = dynamic(0xFFFFFF, 0x141415)
    /// Cards and groups on the sheet.
    static let raised = dynamic(0xF4F4F2, 0x1D1D1F)
    /// Wells for typing into.
    static let sunken = dynamic(0xEEEEEC, 0x0F0F10)

    static let ink = dynamic(0x0A0A0B, 0xF2F2F0)
    static let ink2 = dynamic(0x6E6E73, 0x8E8E93)
    static let ink3 = dynamic(0xA1A1A6, 0x5C5C61)
    /// Text and icons on an ink fill.
    static let onInk = dynamic(0xFFFFFF, 0x0A0A0B)

    static let hairline = dynamic(0xE4E4E1, 0x2A2A2D)
    /// The chosen item in a list, like the current page.
    static let selection = dynamic(0xE2E2DF, 0x2A2A2D)
    static let hover = dynamic(0x0A0A0B, 0xF2F2F0, alpha: 0.05)
    static let press = dynamic(0x0A0A0B, 0xF2F2F0, alpha: 0.09)

    /// A recording is running. Nothing else is red.
    static let live = dynamic(0xFF3B30, 0xFF453A)
    /// Setup left to do: a permission, a model.
    static let attention = dynamic(0xC77700, 0xFF9F0A)
    static let positive = dynamic(0x248A3D, 0x30D158)
    static let danger = dynamic(0xD70015, 0xFF6961)
}

/// A 4-point spacing scale.
enum Space {
    static let x1: CGFloat = 4
    static let x2: CGFloat = 8
    static let x3: CGFloat = 12
    static let x4: CGFloat = 16
    static let x5: CGFloat = 20
    static let x6: CGFloat = 24
    static let x8: CGFloat = 32
    static let x10: CGFloat = 40
    static let x12: CGFloat = 48
}

/// Corner radii. A shape nested inside another uses the outer radius minus the gap between them.
enum Radius {
    static let xs: CGFloat = 7
    static let sm: CGFloat = 10
    static let md: CGFloat = 14
    static let lg: CGFloat = 20
    static let xl: CGFloat = 26
}

extension Shape where Self == RoundedRectangle {
    static func rounded(_ radius: CGFloat) -> RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
}

/// Type roles: SF Pro, tight and plain, for everything read; SF Mono for numbers, keys and time, the readout.
/// Large sizes are set with negative tracking through `.headline(_:)`.
enum Typo {
    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold) }
    static func mono(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    static let hero = display(42)
    static let title = display(32)
    static let heading = display(20)
    static let number = mono(28)

    static let body = Font.system(size: 13.5)
    static let bodyStrong = Font.system(size: 13.5, weight: .medium)
    static let reading = Font.system(size: 15)
    static let callout = Font.system(size: 12.5)
    static let caption = Font.system(size: 11.5)
    static let eyebrow = Font.system(size: 10.5, weight: .semibold)
    static let code = Font.system(size: 12.5, design: .monospaced)
}

extension Text {
    /// A display size with the tracking it needs to look set rather than typed.
    func headline(_ size: CGFloat) -> Text { font(Typo.display(size)).tracking(-size * 0.025) }
}

/// Shadows for things that float: lifted cards, the toast, the switch knob.
enum Elevation {
    static func lift(_ on: Bool) -> some ViewModifier { LiftShadow(on: on) }
}

private struct LiftShadow: ViewModifier {
    let on: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .shadow(color: .black.opacity(on ? (scheme == .dark ? 0.35 : 0.07) : 0), radius: on ? 14 : 0, y: on ? 6 : 0)
            .shadow(color: .black.opacity(on ? (scheme == .dark ? 0.2 : 0.04) : 0), radius: 1, y: 1)
    }
}
