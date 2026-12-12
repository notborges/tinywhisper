import SwiftUI
import UniformTypeIdentifiers

struct TranscribeView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var files: FileTranscription
    @Environment(Toaster.self) private var toaster
    @State private var modeID: UUID?

    private var mode: Mode {
        store.config.modes.first { $0.id == modeID } ?? store.config.mode
    }

    var body: some View {
        PageView(title: "Transcribe", subtitle: "An audio or video file as text. Nothing leaves this Mac.") {
            switch files.phase {
            case .idle, .failed:
                if case .failed(let message) = files.phase {
                    Notice(text: message) { files.reset() }
                }
                DropZone(choose: choose, drop: start)
                if store.config.modes.count > 1 {
                    Panel {
                        Row(icon: "square.stack", title: "Mode", detail: "Its model, language, rewriting and vocabulary.") {
                            Select(selection: Binding(get: { mode.id }, set: { modeID = $0 }),
                                   options: store.config.modes.map { ($0.id, $0.name) })
                        }
                    }
                }
            case let .running(file, done, total, pieces):
                Progress(file: file, done: done, total: total, pieces: pieces) { files.cancel() }
            case let .finished(file, seconds, text, words, note):
                if let note { Notice(text: note) { files.dismissNote() } }
                Result(file: file, seconds: seconds, text: text, words: words) { files.reset() }
            }
        }
        .animation(Motion.pick(Motion.smooth), value: phaseKey)
    }

    private var phaseKey: Int {
        switch files.phase {
        case .idle: 0
        case .running: 1
        case .finished: 2
        case .failed: 3
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .movie, .audiovisualContent]
        panel.message = "Choose a recording to transcribe"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        start(url)
    }

    private func start(_ url: URL) {
        files.start(url, mode: mode, config: store.config)
    }
}

/// The empty state: a place to drop a file. It answers a file dragged over it before the drop.
private struct DropZone: View {
    let choose: () -> Void
    let drop: (URL) -> Void
    @State private var targeted = false

    var body: some View {
        VStack(spacing: Space.x4) {
            Image(systemName: "waveform.badge.plus")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(targeted ? Palette.ink : Palette.ink2)
            VStack(spacing: Space.x1) {
                Text(targeted ? "Drop to transcribe" : "Drop a recording here").headline(18).foregroundStyle(Palette.ink)
                    .contentTransition(.opacity)
                Text("m4a, mp3, wav, aiff, mov, mp4 and more.")
                    .font(Typo.callout).foregroundStyle(Palette.ink2)
            }
            Button("Choose file…", action: choose).button(.primary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 52)
        .background(targeted ? Palette.raised : .clear, in: .rounded(Radius.xl))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.xl, style: .continuous)
                .strokeBorder(targeted ? Palette.ink.opacity(0.5) : Palette.hairline,
                              style: StrokeStyle(lineWidth: 1.5, dash: targeted ? [] : [6, 5]))
        }
        .animation(Motion.hover, value: targeted)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            drop(url)
            return true
        } isTargeted: { targeted = $0 }
    }
}

/// A file being transcribed: how far along, and the text so far, newest at the bottom.
private struct Progress: View {
    let file: String
    let done: Double
    let total: Double
    let pieces: [String]
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.x5) {
            HStack(spacing: Space.x3) {
                Image(systemName: "doc.text").font(.system(size: 15)).foregroundStyle(Palette.ink2)
                Text(file).font(Typo.bodyStrong).foregroundStyle(Palette.ink).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(total > 0 ? "\(clock(done)) / \(clock(total))" : clock(done)).font(Typo.mono(12)).foregroundStyle(Palette.ink2)
                    .contentTransition(.numericText())
                Button("Cancel", action: cancel).button(.secondary, small: true)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.sunken)
                    Capsule().fill(Palette.ink)
                        .frame(width: max(6, g.size.width * (total > 0 ? done / total : 0)))
                        .animation(Motion.smooth, value: done)
                }
            }
            .frame(height: 6)
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Space.x2) {
                        if pieces.isEmpty {
                            Text("Listening to the first part…").foregroundStyle(Palette.ink3)
                        }
                        ForEach(pieces.indices, id: \.self) { i in
                            Text(pieces[i]).foregroundStyle(Palette.ink)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .font(Typo.reading)
                    .lineSpacing(4)
                }
                .frame(height: 260)
                .scrollIndicators(.never)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12)],
                                     startPoint: .top, endPoint: .bottom))
                .onChange(of: pieces.count) { withAnimation(Motion.smooth) { scroll.scrollTo("end", anchor: .bottom) } }
            }
        }
        .card(padding: Space.x6)
        .transition(.opacity)
    }
}

/// The finished text, with ways to take it elsewhere.
private struct Result: View {
    let file: String
    let seconds: Double
    let text: String
    let words: Int
    let again: () -> Void
    @Environment(Toaster.self) private var toaster

    var body: some View {
        VStack(alignment: .leading, spacing: Space.x5) {
            HStack(alignment: .firstTextBaseline, spacing: Space.x3) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(file).font(Typo.bodyStrong).foregroundStyle(Palette.ink).lineLimit(1).truncationMode(.middle)
                    Text("\(clock(seconds)) · \(words.formatted()) words").font(Typo.mono(12)).foregroundStyle(Palette.ink2)
                }
                Spacer()
                Button("New file", action: again).button(.quiet, small: true)
                Button("Save as text…", action: save).button(.secondary, small: true)
                Button("Copy") {
                    Paster.copy(text)
                    toaster.show("Copied")
                }
                .button(.primary, small: true)
            }
            Rectangle().fill(Palette.hairline).frame(height: 1)
            ScrollView {
                Text(text.isEmpty ? "No speech in this file." : text)
                    .font(Typo.reading).foregroundStyle(text.isEmpty ? Palette.ink3 : Palette.ink)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 380)
            .scrollIndicators(.automatic)
        }
        .card(padding: Space.x6)
        .transition(.opacity)
    }

    private func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = (file as NSString).deletingPathExtension + ".txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { [text] in
                    try text.write(to: url, atomically: true, encoding: .utf8)
                }.value
                toaster.show("Saved")
            } catch {
                toaster.show("Couldn’t save", symbol: "exclamationmark.triangle")
            }
        }
    }
}

/// 75 seconds as "1:15", an hour and more as "1:02:03".
func clock(_ seconds: Double) -> String {
    let s = seconds.isFinite ? Int(seconds.rounded()) : 0
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}
