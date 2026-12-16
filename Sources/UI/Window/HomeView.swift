import AVFoundation
import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: Store
    @Environment(WindowState.self) private var state
    @State private var page = History.Page()
    @State private var loaded: Int?
    private var revision: Int? { state.page == .home ? state.historyRevision : nil }
    @EnvironmentObject var permissions: Permissions
    @Environment(Installer.self) private var installer

    private var model: ModelFile? { ModelFile(rawValue: store.config.mode.model) }
    private var ready: Bool { !permissions.missing && installer.installed(model) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.x10) {
                if let notice = state.notice {
                    Notice(text: notice) { withMotion(Motion.smooth) { state.notice = nil } }
                        .transition(.opacity)
                }
                hero
                if !ready, installer.scanned || permissions.missing {
                    setup.transition(.opacity)
                }
                stats
                recent
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding(Space.x12)
            .frame(maxWidth: .infinity)
            .animation(Motion.pick(Motion.smooth), value: ready)
        }
        .scrollIndicators(.never)
        .task(id: revision) {
            guard let revision, revision != loaded else { return }
            if loaded == nil, let preview = try? await History.shared.preview(size: 4),
               !Task.isCancelled, self.revision == revision { page = preview }
            guard let result = try? await History.shared.page(size: 4),
                  !Task.isCancelled, self.revision == revision else { return }
            if loaded == nil { page = result } else { withMotion(Motion.smooth) { page = result } }
            loaded = revision
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: Space.x4) {
            if let key = heroKey {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(key.verb).headline(42)
                    KeyCap(text: key.label, large: true, down: state.dictation == .recording)
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 12 }
                    Text("to talk.").headline(42)
                }
                .foregroundStyle(Palette.ink)
            }
            Text(instructions)
                .font(Typo.reading).foregroundStyle(Palette.ink2)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 560, alignment: .leading)
        }
    }

    private var heroKey: (verb: String, label: String)? {
        if store.config.trigger != .off { return ("Hold", store.config.trigger.keyLabel) }
        return store.config.toggle.map { ("Press", $0.text) }
    }

    private var instructions: String {
        var s = store.config.trigger != .off
            ? "Let go and the words appear wherever your cursor is. Tap once to keep going hands-free, then tap again to finish."
            : "Press it again and the words appear wherever your cursor is."
        s += " Esc cancels."
        return s
    }

    private var setup: some View {
        Rows {
            Step(n: 1, done: permissions.microphone == .authorized, title: "Allow the microphone",
                 detail: "So Tinywhisper can hear you. Audio never leaves this Mac.") { permissions.allowMicrophone() }
            Step(n: 2, done: permissions.accessibility, title: "Allow Accessibility",
                 detail: "So it can notice the key and type for you. Turn Tinywhisper on in the list that opens.") {
                permissions.allowAccessibility()
            }
            Step(n: 3, done: installer.installed(model), title: "Install a speech model",
                 detail: "\(model?.title ?? "A model") for the \(store.config.mode.name) mode.", button: "Open Models") {
                state.page = .models
            }
        }
        .card()
    }

    private var stats: some View {
        let words = page.totals.dictated
        let minutes = page.totals.seconds / 60
        let wpm = minutes > 0 ? Double(words) / minutes : 0
        let typingWPM = 80
        let saved = max(0, Double(words) / Double(typingWPM) - minutes)
        let apps = page.totals.apps
        return HStack(alignment: .top, spacing: Space.x4) {
            Stat(value: wpm, label: "words a minute") { $0 > 0 ? "\(Int($0))" : "–" }
            Stat(value: Double(words), label: "words dictated")
            Stat(value: Double(apps), label: "apps")
            Stat(value: saved, label: "saved at \(typingWPM) WPM") {
                $0 >= 60 ? String(format: "%.1f h", $0 / 60) : "\(Int($0)) min"
            }
            .help("Estimated typing time at \(typingWPM) words per minute minus total recording time.")
        }
        .padding(.vertical, Space.x6)
        .padding(.horizontal, Space.x6)
        .card()
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Recent").headline(20).foregroundStyle(Palette.ink)
                Spacer()
                if !page.items.isEmpty {
                    LinkButton(title: "All dictations") { withAnimation(.easeOut(duration: 0.12)) { state.page = .history } }
                }
            }
            if page.items.isEmpty {
                EmptyState(symbol: "waveform", text: "What you dictate shows up here.")
            } else {
                VStack(spacing: Space.x3) {
                    ForEach(page.items) { EntryCard(entry: $0).transition(.opacity) }
                }
            }
        }
    }
}

private struct Step: View {
    let n: Int
    let done: Bool
    let title: String
    let detail: String
    var button = "Allow"
    let action: () -> Void

    var body: some View {
        HStack(spacing: Space.x4) {
            ZStack {
                Circle().strokeBorder(Palette.ink.opacity(0.22)).frame(width: 30, height: 30)
                Circle().fill(Palette.ink).frame(width: 30, height: 30).scaleEffect(done ? 1 : 0.2).opacity(done ? 1 : 0)
                if done {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.onInk)
                        .transition(.symbolEffect(.drawOn))
                } else {
                    Text("\(n)").font(Typo.mono(13)).foregroundStyle(Palette.ink).transition(.opacity)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Typo.body).foregroundStyle(done ? Palette.ink2 : Palette.ink)
                    .strikethrough(done, color: Palette.ink3)
                Text(detail).font(Typo.callout).foregroundStyle(Palette.ink2)
            }
            Spacer()
            if !done {
                Button(button, action: action).button(.primary).transition(.opacity)
            }
        }
        .padding(.horizontal, Space.x5)
        .padding(.vertical, 18)
        .animation(Motion.pick(Motion.smooth), value: done)
    }
}

/// A dictation on Home: the text large, as it was written, with where and when below. Clicking copies it.
struct EntryCard: View {
    let entry: History.Item
    @Environment(Toaster.self) private var toaster
    @State private var hover = false

    var body: some View {
        Button {
            Task { await toaster.copy(entry) }
        } label: {
            card
        }
        .buttonStyle(ClickStyle())
        .hovering($hover)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: Space.x3) {
            Text(entry.text)
                .font(Typo.reading).foregroundStyle(Palette.ink)
                .lineSpacing(3).lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                if let icon = appIcon(entry.app) {
                    Image(nsImage: icon).resizable().frame(width: 15, height: 15)
                } else if entry.file != nil {
                    Image(systemName: "doc.text").font(.system(size: 11))
                }
                Text([entry.file ?? entry.appName, entry.date.formatted(.relative(presentation: .named))].compactMap { $0 }.joined(separator: " · "))
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "doc.on.doc").font(.system(size: 10, weight: .medium))
                    Text("Copy")
                }
                .opacity(hover ? 1 : 0)
            }
            .font(Typo.caption).foregroundStyle(Palette.ink2)
        }
        .padding(Space.x5)
        .background(hover ? Palette.surface : Palette.raised, in: .rounded(Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).strokeBorder(hover ? Palette.hairline : .clear))
        .contentShape(Rectangle())
    }
}
