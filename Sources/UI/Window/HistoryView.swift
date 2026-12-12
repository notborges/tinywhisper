import AVFoundation
import SwiftUI

struct HistoryView: View {
    @Environment(WindowState.self) private var state
    @State private var query = ""
    @State private var number = 0
    @State private var page = History.Page()
    @State private var search = History.Search()
    @State private var loaded: Request?
    @State private var player = Player()

    private struct ScrollID: Hashable {
        let number: Int
        let query: String
    }

    private struct Request: Equatable {
        let query: String
        let number: Int
        let revision: Int
    }

    private var request: Request? {
        guard state.page == .history else { return nil }
        return Request(query: query.trimmingCharacters(in: .whitespacesAndNewlines),
                       number: number, revision: state.historyRevision)
    }

    var body: some View {
        let pending = request
        VStack(alignment: .leading, spacing: Space.x5) {
            VStack(alignment: .leading, spacing: Space.x2) {
                Text("History").headline(32).foregroundStyle(Palette.ink)
                Text(subtitle).font(Typo.body).foregroundStyle(Palette.ink2)
            }
            HStack(spacing: Space.x3) {
                SearchField(text: $query, prompt: "Search transcripts")
                    .onChange(of: query) { number = 0 }
                if page.hasMore || page.number > 0 {
                    Button("Newer") { number = page.number - 1 }
                        .button(.secondary, small: true).disabled(page.number == 0 || pending != loaded)
                    Text("Page \(page.number + 1)").font(Typo.caption).foregroundStyle(Palette.ink2).monospacedDigit()
                    Button("Older") { number = page.number + 1 }
                        .button(.secondary, small: true).disabled(!page.hasMore || pending != loaded)
                }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if pending != nil && loaded == nil && page.items.isEmpty {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.top, Space.x8)
                    } else if page.items.isEmpty {
                        EmptyState(symbol: query.isEmpty ? "clock" : "magnifyingglass",
                                   text: query.isEmpty ? "Nothing dictated yet." : "No transcript contains “\(query)”.")
                    } else {
                        let items = page.items
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                            row(item, at: i, in: items)
                        }
                    }
                }
                .padding(.bottom, Space.x12)
            }
            .scrollIndicators(.never)
            .id(ScrollID(number: page.number, query: loaded?.query ?? ""))
            .overlay(alignment: .topTrailing) {
                if let pending, loaded != nil, pending.query != loaded?.query {
                    ProgressView().controlSize(.small)
                }
            }
        }
        .frame(maxWidth: 680, alignment: .leading)
        .padding(.horizontal, Space.x12)
        .padding(.top, Space.x12)
        .frame(maxWidth: .infinity)
        .task(id: pending) {
            guard let pending else { player.stop(); return }
            guard pending != loaded else { return }
            do {
                if !pending.query.isEmpty, pending.query != loaded?.query {
                    try await Task.sleep(for: .milliseconds(150))
                }
                if loaded == nil, pending.query.isEmpty, let preview = try await History.shared.preview(),
                   !Task.isCancelled, pending == request { page = preview }
                let result = try await History.shared.page(pending.number, query: pending.query, search: search)
                try Task.checkCancellation()
                guard pending == request else { return }
                if !result.items.contains(where: { $0.id == player.playing && $0.hasAudio }) { player.stop() }
                page = result
                number = result.number
                loaded = request
            } catch { /* A newer request superseded this one. */ }
        }
        .onDisappear { player.stop() }
    }

    private func row(_ item: History.Item, at i: Int, in items: [History.Item]) -> some View {
        let cal = Calendar.current
        let first = i == 0 || !cal.isDate(item.date, inSameDayAs: items[i - 1].date)
        let last = i + 1 == items.count || !cal.isDate(item.date, inSameDayAs: items[i + 1].date)
        return VStack(alignment: .leading, spacing: 0) {
            if first {
                Eyebrow(text: Self.dayTitle(item.date)).padding(.leading, Space.x1)
                    .padding(.top, i == 0 ? 0 : Space.x8).padding(.bottom, Space.x3)
            }
            EntryRow(entry: item, player: player)
                .overlay(alignment: .bottom) {
                    if !last { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.horizontal, Space.x5) }
                }
                .background(Palette.raised)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: first ? Radius.lg : 0,
                    bottomLeadingRadius: last ? Radius.lg : 0, bottomTrailingRadius: last ? Radius.lg : 0,
                    topTrailingRadius: first ? Radius.lg : 0))
        }
    }

    private var subtitle: String {
        let t = page.totals
        return t.count == 0 ? "Every dictation and transcribed file." : "\(t.count) transcripts, \(t.words.formatted()) words."
    }

    static func dayTitle(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Today" }
        if cal.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}

/// A transcript: app icon, text and time, with copy, play and more on hover.
private struct EntryRow: View {
    let entry: History.Item
    let player: Player
    @EnvironmentObject var store: Store
    @Environment(Toaster.self) private var toaster
    @Environment(\.engine) var engine
    @State private var hover = false
    @State private var busy = false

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
                IconButton(symbol: "doc.on.doc", help: "Copy") { copy() }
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
        Button("Copy") { copy() }
        if entry.hasOriginal { Button("Copy Original Transcript") { copy(original: true) } }
        if entry.hasAudio {
            Button("Play Audio") { play() }
            Button("Transcribe Again with \(store.config.mode.name)") { retranscribe() }
        }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([entry.folder]) }
        Divider()
        Button("Delete", role: .destructive) { History.shared.delete(entry) }
    }

    private var playing: Bool { player.playing == entry.id }

    private func copy(original: Bool = false) {
        Task { await toaster.copy(entry, original: original) }
    }

    private func play() {
        if playing {
            player.stop()
        } else if let error = player.play(entry) {
            toaster.show(error, symbol: "exclamationmark.triangle")
        }
    }

    private func retranscribe() {
        guard let engine, !busy else { return }
        busy = true
        let config = store.config
        Task {
            guard let full = await History.shared.entry(for: entry) else {
                busy = false
                toaster.show("Transcript unavailable", symbol: "exclamationmark.triangle")
                return
            }
            Retranscription.run(full, mode: config.mode, config: config, engine: engine) { error in
                busy = false
                if let error { toaster.show(error, symbol: "exclamationmark.triangle") }
            }
        }
    }

    static func duration(_ s: Double) -> String {
        let t = Int(s.rounded())
        return t < 60 ? "\(t)s" : "\(t / 60)m \(t % 60)s"
    }
}

/// Plays an entry's audio and says when it ends on its own.
@Observable private final class Player: NSObject, AVAudioPlayerDelegate {
    private(set) var playing: String?
    private var player: AVAudioPlayer?

    /// Starts playing, or returns why it could not.
    func play(_ item: History.Item) -> String? {
        stop()
        do {
            let p = try AVAudioPlayer(contentsOf: item.audio)
            p.delegate = self
            guard p.play() else { return "The audio could not be played." }
            player = p
            playing = item.id
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func stop() {
        player?.stop()
        player = nil
        playing = nil
    }

    func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully flag: Bool) { if p === player { stop() } }
}

extension Toaster {
    @MainActor func copy(_ item: History.Item, original: Bool = false) async {
        guard let full = await History.shared.entry(for: item) else {
            show("Transcript unavailable", symbol: "exclamationmark.triangle")
            return
        }
        Paster.copy(original ? full.raw : full.text)
        show("Copied")
    }
}
