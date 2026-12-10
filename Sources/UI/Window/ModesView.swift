import SwiftUI

struct ModesView: View {
    @EnvironmentObject var store: Store
    @State private var editing: UUID?

    var body: some View {
        PageView(title: "Modes", subtitle: "Tie a mode to apps and it switches by itself.") {
            Grid(horizontalSpacing: Space.x4, verticalSpacing: Space.x4) {
                ForEach(pairs, id: \.first) { pair in
                    GridRow {
                        ForEach(pair, id: \.self) { id in
                            if let mode = store.config.modes.first(where: { $0.id == id }) {
                                ModeCard(mode: mode, active: mode.id == store.config.activeMode) { editing = mode.id }
                                    .transition(.opacity)
                            } else {
                                NewTile(action: add)
                            }
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
            }
            .animation(Motion.pick(Motion.smooth), value: store.config.activeMode)
            .animation(Motion.pick(Motion.smooth), value: store.config.modes.map(\.id))
        }
        .sheet(item: Binding(get: { editing.map(Edit.init) }, set: { editing = $0?.id })) { e in
            if let i = store.config.modes.firstIndex(where: { $0.id == e.id }) {
                ModeEditor(mode: $store.config.modes[i]) { editing = nil }
                    .environmentObject(store)
            }
        }
    }

    private struct Edit: Identifiable { let id: UUID }

    /// The cards two to a row, the new-mode tile last. The tile is the nil-like zero UUID.
    private var pairs: [[UUID]] {
        let ids = store.config.modes.map(\.id) + [Self.newTile]
        return stride(from: 0, to: ids.count, by: 2).map { Array(ids[$0..<min($0 + 2, ids.count)]) }
    }

    private static let newTile = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

    private func add() {
        var mode = store.config.mode
        mode.id = UUID()
        mode.name = "New Mode"
        mode.apps = []
        store.config.modes.append(mode)
        editing = mode.id
    }
}

private struct NewTile: View {
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: Space.x2) {
                Image(systemName: "plus").font(.system(size: 17, weight: .medium))
                Text("New mode").font(Typo.bodyStrong)
            }
            .foregroundStyle(hover ? Palette.ink : Palette.ink2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .frame(minHeight: 164)
            .background(hover ? Palette.hover : .clear, in: .rounded(Radius.lg))
            .overlay(
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundStyle(hover ? Palette.ink.opacity(0.4) : Palette.hairline)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(ClickStyle())
        .hovering($hover)
    }
}

private struct ModeCard: View {
    let mode: Mode
    let active: Bool
    let open: () -> Void
    @EnvironmentObject var store: Store
    @State private var hover = false

    private var model: ModelFile? { ModelFile(rawValue: mode.model) }

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: Space.x4) {
                HStack {
                    Text(mode.name).headline(18).foregroundStyle(Palette.ink)
                    Spacer()
                    if active {
                        Text("Active").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.onInk)
                            .padding(.horizontal, 9).frame(height: 22)
                            .background(Palette.ink, in: Capsule())

                    } else {
                        Button("Make active") { store.config.activeMode = mode.id }
                            .button(.secondary, small: true)
                            .opacity(hover ? 1 : 0)
                    }
                }
                Flow(spacing: 6) {
                    Tag(text: model?.short ?? "No model", symbol: "waveform",
                        tint: model?.installed == true ? Palette.ink2 : Palette.attention)
                    if model?.hasOptions == true {
                        Tag(text: ModelFile.languages.first { $0.code == mode.language }?.name ?? mode.language, symbol: "globe")
                        Tag(text: mode.verbatim ? "Verbatim" : "Clean", symbol: "text.alignleft")
                    }
                    if mode.cleanup { Tag(text: "Rewrite · \(mode.style.title)", symbol: "sparkles") }
                    if mode.liveText { Tag(text: "Live text", symbol: "text.cursor") }
                }
                Spacer(minLength: 0)
                HStack(spacing: -5) {
                    if mode.apps.isEmpty {
                        Text(active ? "Used everywhere else" : "No apps linked")
                            .font(Typo.callout).foregroundStyle(Palette.ink2)
                    }
                    ForEach(mode.apps.prefix(8), id: \.self) { id in
                        if let icon = appIcon(id) {
                            Image(nsImage: icon).resizable().frame(width: 22, height: 22)
                        }
                    }
                }
                .frame(height: 22)
            }
            .padding(Space.x5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .frame(minHeight: 164)
            .background(hover ? Palette.surface : Palette.raised, in: .rounded(Radius.lg))
            .overlay(
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                    .strokeBorder(active ? Palette.ink.opacity(0.45) : hover ? Palette.hairline : .clear, lineWidth: active ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(ClickStyle())
        .hovering($hover)
    }
}

private struct ModeEditor: View {
    @Binding var mode: Mode
    let done: () -> Void
    @EnvironmentObject var store: Store

    private var model: ModelFile? { ModelFile(rawValue: mode.model) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Name", text: $mode.name)
                    .textFieldStyle(.plain).font(Typo.display(24))
                Spacer()
                Button("Done", action: done).button(.primary).keyboardShortcut(.defaultAction)
            }
            .padding(Space.x6)
            Rectangle().fill(Palette.hairline).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: Space.x6) {
                    Panel(title: "Speech") {
                        Row(icon: "waveform", title: "Model", detail: model?.summary) {
                            Select(selection: $mode.model, options: ModelFile.allCases.filter(\.isSpeech).map {
                                ($0.rawValue, $0.installed ? $0.short : "\($0.short) (not installed)")
                            })
                        }
                        if model?.hasOptions == true {
                            Row(icon: "globe", title: "Language") {
                                Select(selection: $mode.language, options: ModelFile.languages.map { ($0.code, $0.name) })
                            }
                            Row(icon: "text.alignleft", title: "Keep fillers and repetitions",
                                detail: "Off drops “um”, false starts and repeated words.") {
                                Switch(isOn: $mode.verbatim)
                            }
                        }
                        Row(icon: "text.cursor", title: "Show the text while speaking") {
                            Switch(isOn: $mode.liveText)
                        }
                    }
                    Panel(title: "Rewrite", footer: ModelFile.cleanup.installed ? nil : "Install S1-mini in Models to rewrite.") {
                        Row(icon: "sparkles", title: "Rewrite with S1-mini",
                            detail: "Punctuation, capitals, numbers and fillers. Best in English.") {
                            Switch(isOn: $mode.cleanup)
                                .disabled(!ModelFile.cleanup.installed && !mode.cleanup)
                        }
                        if mode.cleanup {
                            Row(icon: "theatermasks.fill", title: "Tone") {
                                Segmented(selection: $mode.style, options: CleanupStyle.allCases.map { ($0, $0.title) })
                            }
                            Row(icon: "list.bullet", title: "Turn spoken lists into lists") {
                                Switch(isOn: $mode.lists)
                            }
                        }
                    }
                    Panel(title: "Apps", footer: "Dictating in these apps uses this mode, whichever mode is active.") {
                        ForEach(mode.apps, id: \.self) { id in
                            HStack(spacing: Space.x3) {
                                if let icon = appIcon(id) { Image(nsImage: icon).resizable().frame(width: 22, height: 22) }
                                Text(appName(id)).font(Typo.bodyStrong)
                                Spacer()
                                IconButton(symbol: "minus", help: "Remove") {
                                    withMotion(Motion.smooth) { mode.apps.removeAll { $0 == id } }
                                }
                            }
                            .padding(.horizontal, Space.x4).padding(.vertical, Space.x2)
                            .transition(.opacity)
                        }
                        Button(action: addApp) {
                            Label("Add app", systemImage: "plus").font(Typo.bodyStrong)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Space.x4).padding(.vertical, 11)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ClickStyle()).foregroundStyle(Palette.ink)
                    }
                    if store.config.modes.count > 1 {
                        HStack {
                            if store.config.activeMode != mode.id {
                                Button("Make active") { store.config.activeMode = mode.id }.button(.secondary)
                            }
                            Spacer()
                            Button("Delete mode", role: .destructive) { delete() }.button(.danger)
                        }
                    }
                }
                .padding(Space.x6)
            }
        }
        .frame(width: 580, height: 620)
        .background(Palette.surface)
    }

    private func appName(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    /// An app belongs to one mode at a time, so adding it here takes it from any other.
    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        let ids = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }.filter { !mode.apps.contains($0) }
        mode.apps += ids
        for i in store.config.modes.indices where store.config.modes[i].id != mode.id {
            store.config.modes[i].apps.removeAll { ids.contains($0) }
        }
    }

    private func delete() {
        let id = mode.id
        done()
        DispatchQueue.main.async {
            store.config.modes.removeAll { $0.id == id }
            if store.config.activeMode == id { store.config.activeMode = store.config.modes[0].id }
        }
    }
}
