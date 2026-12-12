import SwiftUI

struct VocabularyView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        PageView(title: "Vocabulary", subtitle: "Names and terms to spell your way, and words to swap.") {
            VocabularyInput()
            VStack(alignment: .leading, spacing: Space.x3) {
                Eyebrow(text: "Words").padding(.leading, Space.x1)
                Group {
                    if store.config.vocabulary.isEmpty {
                        Text("Add names, products or jargon the model gets wrong.")
                            .font(Typo.body).foregroundStyle(Palette.ink2).padding(Space.x4)
                    } else {
                        Flow(spacing: Space.x2) {
                            ForEach(store.config.vocabulary, id: \.self) { w in
                                Chip(text: w) { withMotion(Motion.smooth) { store.config.vocabulary.removeAll { $0 == w } } }
                                    .transition(.opacity)
                            }
                        }
                        .padding(14)
                    }
                }
                .card()
                Text("The model prefers these when the audio is close, and only ever inserts a whole entry.")
                    .font(Typo.callout).foregroundStyle(Palette.ink2).padding(.horizontal, Space.x1)
            }
            Panel(title: "Replacements", footer: "Applied to every transcript, ignoring case, after rewriting.") {
                if store.config.replacements.isEmpty {
                    Text("Type a word, then a replacement, to always write it differently.")
                        .font(Typo.body).foregroundStyle(Palette.ink2).padding(Space.x4)
                } else {
                    let rules = store.config.replacements
                    LazyVStack(spacing: 0) {
                        ForEach(rules) { r in
                            ReplacementRow(rule: r) {
                                withMotion(Motion.smooth) { store.config.replacements.removeAll { $0.id == r.id } }
                            }
                            .overlay(alignment: .bottom) {
                                if r.id != rules.last?.id {
                                    Rectangle().fill(Palette.hairline).frame(height: 1).padding(.horizontal, Space.x5)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Editing a draft shouldn't invalidate the entire vocabulary and replacement list.
private struct VocabularyInput: View {
    @EnvironmentObject var store: Store
    @State private var word = ""
    @State private var replacement = ""
    @FocusState private var focus: Field?

    private enum Field { case word, replacement }

    private var canAdd: Bool { !word.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        Well(focused: focus != nil, radius: Radius.lg) {
            HStack(spacing: Space.x3) {
                Image(systemName: "plus").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(focus != nil ? Palette.ink : Palette.ink3)
                TextField("New word or phrase", text: $word)
                    .textFieldStyle(.plain).font(Typo.reading)
                    .focused($focus, equals: .word)
                    .onSubmit(add)
                    .frame(minWidth: 170)
                Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(replacement.isEmpty ? Palette.ink3 : Palette.ink)
                TextField("Replace with…", text: $replacement)
                    .textFieldStyle(.plain).font(Typo.reading)
                    .focused($focus, equals: .replacement)
                    .onSubmit(add)
                Button(action: add) {
                    Text(replacement.isEmpty ? "Add word" : "Add replacement").contentTransition(.interpolate)
                }
                .button(.primary)
                .disabled(!canAdd)
            }
            .padding(.leading, Space.x4).padding(.trailing, 6)
            .frame(height: 46)
        }
        .animation(Motion.pick(Motion.snappy), value: replacement.isEmpty)
    }

    private func add() {
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
        let r = replacement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty else { return }
        withMotion(Motion.smooth) {
            if r.isEmpty {
                if !store.config.vocabulary.contains(w) { store.config.vocabulary.append(w) }
            } else {
                store.config.replacements.append(Replacement(from: w, to: r))
            }
        }
        word = ""
        replacement = ""
        focus = .word
    }
}

private struct ReplacementRow: View {
    let rule: Replacement
    let remove: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: Space.x3) {
            Text(rule.from).font(Typo.body).foregroundStyle(Palette.ink2).strikethrough(color: Palette.ink3)
            Image(systemName: "arrow.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.ink2)
            Text(rule.to.isEmpty ? "removed" : rule.to).font(Typo.bodyStrong)
                .foregroundStyle(rule.to.isEmpty ? Palette.ink3 : Palette.ink)
            Spacer()
            IconButton(symbol: "xmark", help: "Remove", action: remove).opacity(hover ? 1 : 0)
        }
        .padding(.horizontal, Space.x4).padding(.vertical, 6)
        .hovering($hover)
    }
}

private struct Chip: View {
    let text: String
    let remove: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 6) {
            Text(text).font(Typo.bodyStrong).foregroundStyle(Palette.ink)
            Button(action: remove) {
                Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold))
                    .frame(width: 16, height: 16)
                    .background(hover ? Palette.press : .clear, in: Circle())
            }
            .buttonStyle(ClickStyle())
            .foregroundStyle(hover ? Palette.ink : Palette.ink3)
        }
        .padding(.leading, 12).padding(.trailing, 6)
        .frame(height: 30)
        .background(Palette.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(hover ? Palette.ink.opacity(0.2) : Palette.hairline))
        .hovering($hover)
    }
}
