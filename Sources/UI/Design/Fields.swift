import SwiftUI

/// A text well. The ring fades in with focus so the field you're typing into is never in doubt.
struct Well<Content: View>: View {
    var focused: Bool
    var radius: CGFloat = 999
    @ViewBuilder var content: Content
    @State private var hover = false

    var body: some View {
        content
            .background(Palette.sunken, in: .rounded(radius))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(focused ? Palette.ink.opacity(0.4) : hover ? Palette.ink.opacity(0.14) : Palette.hairline,
                                  lineWidth: focused ? 1.5 : 1)
            }
            .animation(Motion.hover, value: focused)
            .hovering($hover)
    }
}

struct SearchField: View {
    @Binding var text: String
    var prompt = "Search"
    @FocusState private var focused: Bool

    var body: some View {
        Well(focused: focused) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium))
                    .foregroundStyle(focused ? Palette.ink : Palette.ink3)
                TextField(prompt, text: $text).textFieldStyle(.plain).font(Typo.body).focused($focused)
                if !text.isEmpty {
                    Button { text = "" } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 13)).foregroundStyle(Palette.ink3)
                    }
                    .buttonStyle(ClickStyle())
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
        }
        .animation(Motion.hover, value: text.isEmpty)
    }
}
