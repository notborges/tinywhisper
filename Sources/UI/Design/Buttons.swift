import SwiftUI

/// The button kinds. Primary is the one action a view wants; secondary sits beside it; quiet is for actions that
/// shouldn't draw the eye until hovered.
enum ButtonKind { case primary, secondary, quiet, danger }

struct DSButtonStyle: ButtonStyle {
    var kind: ButtonKind = .secondary
    var small = false

    func makeBody(configuration: Configuration) -> some View {
        DSButton(configuration: configuration, kind: kind, small: small)
    }
}

private struct DSButton: View {
    let configuration: ButtonStyleConfiguration
    let kind: ButtonKind
    let small: Bool
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        configuration.label
            .font(.system(size: small ? 12 : 13, weight: .medium))
            .lineLimit(1)
            .foregroundStyle(foreground)
            .padding(.horizontal, small ? 11 : 16)
            .frame(height: small ? 26 : 32)
            .background(background, in: Capsule())
            .overlay {
                if kind == .secondary { Capsule().strokeBorder(Palette.ink.opacity(hover ? 0.3 : 0.18)) }
            }
            .contentShape(Capsule())
            .opacity(enabled ? 1 : 0.4)
            .clickable(enabled)
            .hovering($hover)
    }

    private var foreground: Color {
        switch kind {
        case .primary: Palette.onInk
        case .secondary, .quiet: Palette.ink
        case .danger: Palette.danger
        }
    }

    private var background: Color {
        let pressed = configuration.isPressed
        switch kind {
        case .primary: return Palette.ink.opacity(pressed ? 0.78 : hover && enabled ? 0.88 : 1)
        case .secondary, .quiet: return pressed ? Palette.press : hover && enabled ? Palette.hover : .clear
        case .danger: return Palette.danger.opacity(pressed ? 0.16 : hover ? 0.1 : 0)
        }
    }
}

extension View {
    func button(_ kind: ButtonKind = .secondary, small: Bool = false) -> some View {
        buttonStyle(DSButtonStyle(kind: kind, small: small))
    }
}

/// A round icon button. Its symbol morphs when it changes, as Play turns into Stop.
struct IconButton: View {
    let symbol: String
    let help: String
    var size: CGFloat = 28
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.43, weight: .medium))
                .contentTransition(.symbolEffect(.replace.downUp))
                .frame(width: size, height: size)
                .background(hover ? Palette.hover : .clear, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(ClickStyle())
        .foregroundStyle(hover ? Palette.ink : Palette.ink2)
        .help(help)
        .hovering($hover)
    }
}

/// A button drawn by its label: it dims while pressed and shows the pointing hand.
struct ClickStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.7 : 1).clickable()
    }
}

/// A text link with an arrow, darker on hover.
struct LinkButton: View {
    let title: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                Image(systemName: "arrow.right").font(.system(size: 10, weight: .semibold))
            }
            .font(Typo.callout.weight(.medium))
            .foregroundStyle(hover ? Palette.ink : Palette.ink2)
        }
        .buttonStyle(ClickStyle())
        .hovering($hover)
    }
}
