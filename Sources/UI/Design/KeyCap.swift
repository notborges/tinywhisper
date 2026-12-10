import SwiftUI

/// A physical key on a darker base. With `down` it sits pressed onto the base, as the real key is.
struct KeyCap: View {
    let text: String
    var large = false
    var down = false

    private var travel: CGFloat { large ? 3 : 1.5 }
    private var radius: CGFloat { large ? 11 : 7 }

    var body: some View {
        Text(text)
            .font(Typo.mono(large ? 17 : 11.5))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, large ? 13 : 8)
            .frame(minWidth: large ? 42 : 26, minHeight: large ? 38 : 24)
            .background(Palette.surface, in: .rounded(radius))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Palette.ink.opacity(0.28)))
            .offset(y: down ? travel : 0)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Palette.ink.opacity(0.28)).offset(y: travel)
            )
            .padding(.bottom, travel)
            .animation(down ? .easeOut(duration: 0.06) : Motion.snappy, value: down)
    }
}
