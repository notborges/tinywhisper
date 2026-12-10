import AVFoundation
import SwiftUI

struct HistoryView: View {
    @State private var entries: [Entry] = []
    @State private var query = ""

    private var days: [(day: Date, entries: [Entry])] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let shown = q.isEmpty ? entries : entries.filter { $0.text.localizedCaseInsensitiveContains(q) }
        let cal = Calendar.current
        let groups = Dictionary(grouping: shown) { cal.startOfDay(for: $0.date) }
        return groups.keys.sorted(by: >).map { ($0, groups[$0]!) }
    }

    var body: some View {
        PageView(title: "History", subtitle: subtitle) {
            SearchField(text: $query, prompt: "Search transcripts")
            VStack(alignment: .leading, spacing: Space.x8) {
                if entries.isEmpty {
                    EmptyState(symbol: "clock", text: "Nothing dictated yet.")
                } else if days.isEmpty {
                    EmptyState(symbol: "magnifyingglass", text: "No transcript contains “\(query)”.")
                }
                ForEach(days, id: \.day) { day, items in
                    VStack(alignment: .leading, spacing: Space.x3) {
                        Eyebrow(text: Self.dayTitle(day)).padding(.leading, Space.x1)
                        Rows {
                            ForEach(items) { EntryRow(entry: $0) }
                        }
                        .card()
                    }
                    .transition(.opacity)
                }
            }
            .animation(Motion.pick(Motion.smooth), value: days.map(\.entries.count))
        }
        .onAppear { History.load { entries = $0 } }
        .onReceive(NotificationCenter.default.publisher(for: History.changed)) { _ in History.load { entries = $0 } }
    }

    private var subtitle: String {
        let words = entries.reduce(0) { $0 + $1.words }
        return entries.isEmpty ? "Every dictation and transcribed file." : "\(entries.count) transcripts, \(words.formatted()) words."
    }

    static func dayTitle(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Today" }
        if cal.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}

/// A transcript: app icon, text and time, with copy, play and more on hover.
struct EntryRow: View {
    let entry: Entry
    @EnvironmentObject var store: Store
    @EnvironmentObject var toaster: Toaster
    @Environment(\.engine) var engine
    @State private var hover = false
    @State private var busy = false
    @StateObject private var player = Player()

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if let icon = appIcon(entry.app) {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: entry.file == nil ? "text.bubble" : "doc.text").font(.system(size: 13)).foregroundStyle(Palette.ink2)
                }
            }
            .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.text)
                    .font(Typo.body).foregroundStyle(Palette.ink)
                    .lineSpacing(2.5)
                    .lineLimit(8)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text([entry.date.formatted(date: .omitted, time: .shortened), entry.file ?? entry.appName, Self.duration(entry.seconds), entry.mode]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(Typo.caption).foregroundStyle(Palette.ink2)
            }
            HStack(spacing: 2) {
                if busy { ProgressView().controlSize(.small).frame(width: 28) }
                IconButton(symbol: "doc.on.doc", help: "Copy") { copy(entry.text) }
                if entry.hasAudio {
                    IconButton(symbol: playing ? "stop.fill" : "play.fill", help: playing ? "Stop" : "Play") { play() }
                }
                Menu {
                    menuItems
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 12, weight: .medium)).frame(width: 28, height: 28)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().foregroundStyle(Palette.ink2)
                .clickable()
            }
            .opacity(hover || busy || playing ? 1 : 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(hover ? Palette.hover : .clear)
        .contentShape(Rectangle())
        .hovering($hover)
        .contextMenu { menuItems }
    }

    @ViewBuilder private var menuItems: some View {
        Button("Copy") { copy(entry.text) }
        if entry.raw != entry.text { Button("Copy Original Transcript") { copy(entry.raw) } }
        if entry.hasAudio {
            Button("Play Audio") { play() }
            Button("Transcribe Again with \(store.config.mode.name)") { retranscribe() }
        }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([entry.folder]) }
        Divider()
        Button("Delete", role: .destructive) { History.delete(entry) }
    }

    private var playing: Bool { player.playing }

    private func copy(_ text: String) {
        Paster.copy(text)
        toaster.show("Copied")
    }

    private func play() {
        if playing {
            player.stop()
        } else if let error = player.play(entry.audio) {
            toaster.show(error, symbol: "exclamationmark.triangle")
        }
    }

    private func retranscribe() {
        guard let engine, !busy else { return }
        busy = true
        Retranscription.run(entry, mode: store.config.mode, config: store.config, engine: engine) { error in
            busy = false
            if let error { toaster.show(error, symbol: "exclamationmark.triangle") }
        }
    }

    static func duration(_ s: Double) -> String {
        let t = Int(s.rounded())
        return t < 60 ? "\(t)s" : "\(t / 60)m \(t % 60)s"
    }
}

/// Plays an entry's audio and says when it ends on its own.
private final class Player: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var playing = false
    private var player: AVAudioPlayer?

    /// Starts playing, or returns why it could not.
    func play(_ url: URL) -> String? {
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            p.delegate = self
            guard p.play() else { return "The audio could not be played." }
            player = p
            playing = true
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func stop() {
        player?.stop()
        player = nil
        playing = false
    }

    func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully flag: Bool) { stop() }
}
