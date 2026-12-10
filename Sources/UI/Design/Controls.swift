import SwiftUI

/// An ink switch. The knob slides across when it changes.
struct InkToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { InkSwitch(configuration: configuration) }
}

private struct InkSwitch: View {
    let configuration: ToggleStyleConfiguration
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled

    private let width: CGFloat = 36, height: CGFloat = 21, inset: CGFloat = 2.5

    var body: some View {
        let on = configuration.isOn
        let knob = height - inset * 2
        ZStack(alignment: on ? .trailing : .leading) {
            Capsule().fill(on ? Palette.ink : Palette.ink.opacity(hover ? 0.2 : 0.14))
            Capsule()
                .fill(on ? Palette.onInk : .white)
                .frame(width: knob, height: knob)
                .shadow(color: .black.opacity(on ? 0 : 0.18), radius: 1.5, y: 1)
                .padding(inset)
        }
        .frame(width: width, height: height)
        .opacity(enabled ? 1 : 0.4)
        .animation(Motion.pick(Motion.snappy), value: on)
        .contentShape(Capsule())
        .hovering($hover)
        .onTapGesture { if enabled { configuration.isOn.toggle() } }
        .clickable(enabled)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

extension ToggleStyle where Self == InkToggleStyle {
    static var ink: InkToggleStyle { InkToggleStyle() }
}

/// A switch with no visible label, for the trailing side of a row, which names it for accessibility.
struct Switch: View {
    @Binding var isOn: Bool

    var body: some View { Toggle("", isOn: $isOn).labelsHidden().toggleStyle(.ink) }
}

/// A segmented control whose thumb slides to the chosen segment.
struct Segmented<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(Value, String)]
    @Namespace private var thumb

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, title in
                let on = value == selection
                Button {
                    withMotion(Motion.snappy) { selection = value }
                } label: {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(on ? Palette.onInk : Palette.ink2)
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .background {
                            if on { Capsule().fill(Palette.ink).matchedGeometryEffect(id: "thumb", in: thumb) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(ClickStyle())
            }
        }
        .padding(3)
        .background(Palette.sunken, in: Capsule())
    }
}

/// A value that opens a short list to choose from. Styled like the rest of the app, unlike a stock pop-up button.
struct Select<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(Value, String)]
    /// An SF Symbol for each option, shown before its title, when the options are things with a kind (devices).
    var symbol: ((Value) -> String)? = nil
    @State private var open = false
    @State private var hover = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 7) {
                if let symbol { Image(systemName: symbol(selection)).font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.ink2) }
                Text(options.first { $0.0 == selection }?.1 ?? "–").font(Typo.callout.weight(.medium)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(Palette.ink2)
            }
            .foregroundStyle(Palette.ink)
            .padding(.leading, 12).padding(.trailing, 10)
            .frame(height: 28)
            .background(hover || open ? Palette.press : Palette.hover, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(ClickStyle())
        .hovering($hover)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            OptionList(options: options, selection: selection, symbol: symbol) { value in
                selection = value
                open = false
            }
        }
    }
}

/// The list inside a Select or any other popover menu.
struct OptionList<Value: Hashable>: View {
    let options: [(Value, String)]
    let selection: Value
    var symbol: ((Value) -> String)? = nil
    let choose: (Value) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(options, id: \.0) { value, title in
                OptionRow(title: title, symbol: symbol?(value), selected: value == selection) { choose(value) }
            }
        }
        .padding(5)
        .frame(minWidth: 180)
    }
}

private struct OptionRow: View {
    let title: String
    let symbol: String?
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.ink2).frame(width: 18)
                }
                Text(title).font(Typo.body)
                Spacer(minLength: 20)
                Image(systemName: "checkmark").font(.system(size: 10.5, weight: .bold)).opacity(selected ? 1 : 0)
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(hover ? Palette.hover : .clear, in: .rounded(Radius.xs))
            .contentShape(Rectangle())
        }
        .buttonStyle(ClickStyle())
        .hovering($hover)
    }
}
