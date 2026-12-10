import SwiftUI

/// A page: a title over content at a readable width.
struct PageView<Content: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.x8) {
                VStack(alignment: .leading, spacing: Space.x2) {
                    Text(title).headline(32).foregroundStyle(Palette.ink)
                    if let subtitle {
                        Text(subtitle).font(Typo.body).foregroundStyle(Palette.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                content
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding(.horizontal, Space.x12)
            .padding(.vertical, Space.x12)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.never)
    }
}

struct Eyebrow: View {
    let text: String

    var body: some View {
        Text(text.uppercased()).font(Typo.eyebrow).tracking(1.3).foregroundStyle(Palette.ink2)
    }
}

/// A titled group of rows on a raised card, with an optional note below.
struct Panel<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.x3) {
            if let title { Eyebrow(text: title).padding(.leading, Space.x1) }
            Rows { content }.card()
            if let footer {
                Text(footer).font(Typo.callout).foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Space.x1)
            }
        }
    }
}

/// Stacks its children with a hairline between each pair.
struct Rows<Content: View>: View {
    var inset: CGFloat = Space.x5
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    row
                    if row.id != rows.last?.id {
                        Rectangle().fill(Palette.hairline).frame(height: 1).padding(.horizontal, inset)
                    }
                }
            }
        }
    }
}

extension View {
    func card(padding: CGFloat = 0, radius: CGFloat = Radius.lg, fill: Color = Palette.raised) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: .rounded(radius))
    }
}

/// A row: a quiet icon, a title with a detail line below, a control on the right.
struct Row<Trailing: View>: View {
    var icon: String?
    let title: String
    var detail: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: Space.x4) {
            if let icon {
                Image(systemName: icon).font(.system(size: 13.5)).foregroundStyle(Palette.ink2).frame(width: 20)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Typo.body).foregroundStyle(Palette.ink)
                if let detail {
                    Text(detail).font(Typo.callout).foregroundStyle(Palette.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: Space.x4)
            trailing.accessibilityLabel(title)
        }
        .padding(.horizontal, Space.x5)
        .padding(.vertical, 15)
    }
}

/// A choice shown as a picture, the chosen one ringed.
struct ChoiceTiles<Value: Hashable, Picture: View>: View {
    @Binding var selection: Value
    let options: [(Value, String)]
    @ViewBuilder var picture: (Value) -> Picture

    var body: some View {
        HStack(spacing: Space.x3) {
            ForEach(options, id: \.0) { value, title in
                ChoiceTile(title: title, selected: value == selection) {
                    withMotion(Motion.snappy) { selection = value }
                } picture: { picture(value) }
            }
        }
    }
}

private struct ChoiceTile<Picture: View>: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    @ViewBuilder var picture: Picture
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: Space.x3) {
                picture
                    .frame(maxWidth: .infinity)
                    .frame(height: 88)
                    .background(Palette.surface, in: .rounded(Radius.md))
                    .overlay {
                        RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                            .strokeBorder(Palette.ink, lineWidth: 1.5)
                            .opacity(selected ? 1 : 0)
                    }
                Text(title).font(Typo.callout.weight(.medium))
                    .foregroundStyle(selected ? Palette.ink : Palette.ink2)
            }
            .padding(Space.x2)
            .padding(.bottom, Space.x1)
            .background(hover ? Palette.press : Palette.raised, in: .rounded(Radius.lg))
            .contentShape(Rectangle())
        }
        .buttonStyle(ClickStyle())
        .hovering($hover)
    }
}
