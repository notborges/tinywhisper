import SwiftUI
import UniformTypeIdentifiers

struct ModelsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var toaster: Toaster
    @Environment(\.engine) var engine
    @State private var tick = 0

    var body: some View {
        PageView(title: "Models", subtitle: "Model weights load from disk as needed.") {
            Panel(title: "Speech") {
                ForEach(ModelFile.allCases.filter(\.isSpeech)) { m in
                    ModelRow(model: m, users: users(m))
                }
            }
            Panel(title: "Rewriting") {
                ModelRow(model: .cleanup, users: users(.cleanup))
            }
            install
        }
        .id(tick)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in tick += 1 }
    }

    private func users(_ m: ModelFile) -> [String] {
        store.config.modes.filter { m == .cleanup ? $0.cleanup : $0.model == m.rawValue }.map(\.name)
    }

    private var install: some View {
        VStack(alignment: .leading, spacing: Space.x4) {
            VStack(alignment: .leading, spacing: Space.x1) {
                Text("Install models").headline(20).foregroundStyle(Palette.ink)
                Text("Downloads the original weights and converts them, about 3 GB for Cohere and S1-mini.")
                    .font(Typo.callout).foregroundStyle(Palette.ink2)
            }
            HStack(spacing: Space.x2) {
                Text("$").font(Typo.code).foregroundStyle(Palette.ink3)
                Text("make models").font(Typo.code).foregroundStyle(Palette.ink).textSelection(.enabled)
                Text("in the Tinywhisper folder").font(Typo.callout).foregroundStyle(Palette.ink2)
                Spacer()
                IconButton(symbol: "doc.on.doc", help: "Copy", size: 26) {
                    Paster.copy("make models")
                    toaster.show("Copied")
                }
            }
            .padding(.leading, Space.x4).padding(.trailing, 5)
            .frame(height: 38)
            .background(Palette.sunken, in: Capsule())
            HStack(spacing: Space.x2) {
                Button("Add a .fstt file…", action: addFile).button(.secondary)
                Button("Show folder") { NSWorkspace.shared.open(Paths.models) }.button(.quiet)
            }
        }
        .card(padding: Space.x5)
    }

    /// Links each chosen file into the Models folder under the name Tinywhisper looks for. The link is made beside
    /// the old one and then moved over it, so a failure leaves the installed model in place.
    private func addFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "fstt") ?? .data]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        var failed: [String] = []
        for url in panel.urls {
            let name = url.lastPathComponent
            guard let m = ModelFile(rawValue: name) else {
                failed.append(name)
                continue
            }
            if url.resolvingSymlinksInPath() == m.url.resolvingSymlinksInPath() { continue }
            let staged = Paths.models.appendingPathComponent(".\(name).new")
            try? FileManager.default.removeItem(at: staged)
            guard (try? FileManager.default.createSymbolicLink(at: staged, withDestinationURL: url)) != nil,
                  rename(staged.path, m.url.path) == 0
            else {
                try? FileManager.default.removeItem(at: staged)
                failed.append(name)
                continue
            }
        }
        engine?.reload()
        tick += 1
        if !failed.isEmpty {
            toaster.show("Couldn’t add \(failed.joined(separator: ", "))", symbol: "exclamationmark.triangle")
        }
    }
}

private struct ModelRow: View {
    let model: ModelFile
    let users: [String]

    var body: some View {
        HStack(alignment: .top, spacing: Space.x4) {
            Image(systemName: model.symbol)
                .font(.system(size: 16)).foregroundStyle(model.installed ? Palette.ink : Palette.ink3)
                .frame(width: 40, height: 40)
                .background(Palette.surface, in: Circle())
                .overlay(Circle().strokeBorder(Palette.hairline))
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: Space.x2) {
                    Text(model.title).font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                    if !users.isEmpty {
                        Text("Used by \(users.joined(separator: ", "))")
                            .font(Typo.caption).foregroundStyle(Palette.ink2).lineLimit(1)
                    }
                }
                Text(model.summary).font(Typo.callout).foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Tag(text: model.languages, symbol: "globe")
                    if model.installed {
                        Tag(text: size, symbol: "internaldrive")
                        Tag(text: "Installed", symbol: "checkmark", tint: Palette.positive)
                    } else {
                        Tag(text: "Not installed", symbol: "arrow.down", tint: Palette.attention)
                    }
                }
                .padding(.top, 2)
            }
            Spacer()
        }
        .padding(Space.x5)
    }

    private var size: String {
        let bytes = (try? model.url.resolvingSymlinksInPath().resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}
