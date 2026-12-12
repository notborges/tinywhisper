import SwiftUI
import UniformTypeIdentifiers

struct ModelsView: View {
    @EnvironmentObject var store: Store
    @Environment(Toaster.self) private var toaster
    @Environment(Installer.self) private var installer
    @Environment(\.engine) var engine

    var body: some View {
        PageView(title: "Models", subtitle: "Downloaded from Hugging Face and converted on this Mac. Weights load from disk as needed.") {
            Panel(title: "Speech") {
                ForEach(ModelFile.allCases.filter(\.isSpeech)) { m in
                    ModelRow(model: m, users: users(m))
                }
            }
            Panel(title: "Rewriting") {
                ModelRow(model: .cleanup, users: users(.cleanup))
            }
            files
        }
    }

    private func users(_ m: ModelFile) -> [String] {
        store.config.modes.filter { m == .cleanup ? $0.cleanup : $0.model == m.rawValue }.map(\.name)
    }

    private var files: some View {
        HStack(spacing: Space.x4) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Have a .fstt file already?").font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                Text("Converted with fstt, for example with make models in the Tinywhisper folder.")
                    .font(Typo.callout).foregroundStyle(Palette.ink2)
            }
            Spacer()
            Button("Add a file…", action: addFile).button(.secondary, small: true)
            Button("Show folder") { NSWorkspace.shared.open(Paths.models) }.button(.quiet, small: true)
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
            try? Installer.removeFile(at: staged)
            guard (try? FileManager.default.createSymbolicLink(at: staged, withDestinationURL: url)) != nil,
                  rename(staged.path, m.url.path) == 0
            else {
                try? Installer.removeFile(at: staged)
                failed.append(name)
                continue
            }
        }
        engine?.reload()
        installer.refreshFiles()
        if !failed.isEmpty {
            toaster.show("Couldn’t add \(failed.joined(separator: ", "))", symbol: "exclamationmark.triangle")
        }
    }
}

private struct ModelRow: View {
    let model: ModelFile
    let users: [String]
    @Environment(Installer.self) private var installer
    @Environment(Toaster.self) private var toaster
    @State private var hover = false
    @State private var confirming = false

    private var phase: Installer.Phase? { installer.phase(model) }
    private var linked: Bool { installer.files[model]?.linked == true }
    private var installed: Bool { installer.installed(model) }

    var body: some View {
        HStack(alignment: .top, spacing: Space.x4) {
            Image(systemName: model.symbol)
                .font(.system(size: 16)).foregroundStyle(installed ? Palette.ink : Palette.ink3)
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
                    if installed {
                        Tag(text: installer.files[model]?.size ?? "", symbol: "internaldrive")
                        Tag(text: "Installed", symbol: "checkmark", tint: Palette.positive)
                    } else {
                        Tag(text: "\(download) download", symbol: "arrow.down")
                    }
                }
                .padding(.top, 2)
                if case .failed(let message) = phase {
                    Text(message).font(Typo.callout).foregroundStyle(Palette.attention)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
            }
            Spacer(minLength: Space.x4)
            actions.frame(minHeight: 40)
        }
        .padding(Space.x5)
        .hovering($hover)
        .animation(Motion.smooth, value: phase)
        .confirmationDialog(linked ? "Remove \(model.title)?" : "Delete \(model.title)?", isPresented: $confirming) {
            Button(linked ? "Remove" : "Delete", role: .destructive, action: delete)
        } message: {
            Text(confirmText)
        }
    }

    @ViewBuilder private var actions: some View {
        switch phase {
        case .downloading(let fraction):
            HStack(spacing: Space.x3) {
                VStack(alignment: .trailing, spacing: 6) {
                    Text("Downloading · \(Int(fraction * 100))%").font(Typo.caption).foregroundStyle(Palette.ink2)
                        .monospacedDigit().contentTransition(.numericText(value: fraction))
                    ProgressLine(value: fraction).frame(width: 140)
                }
                IconButton(symbol: "xmark", help: "Cancel") { installer.cancel(model) }
            }
            .transition(.opacity)
        case .converting:
            HStack(spacing: Space.x2) {
                StatusDot(color: Palette.ink2, breathing: true)
                Text("Converting").font(Typo.caption).foregroundStyle(Palette.ink2)
            }
            .transition(.opacity)
        case .failed, nil:
            if installed {
                Button(linked ? "Remove" : "Delete") { confirming = true }
                    .button(.danger, small: true)
                    .opacity(hover ? 1 : 0)
            } else {
                Button(phase.isFailure ? "Try again" : "Download") { installer.install(model) }
                    .button(.secondary, small: true)
                    .disabled(!installer.scanned)
            }
        }
    }

    private var confirmText: String {
        let again = linked ? "The file it points to stays where it is." : "It can be downloaded again."
        guard !users.isEmpty else { return again }
        return "\(users.joined(separator: ", ")) \(users.count == 1 ? "uses" : "use") it. \(again)"
    }

    private func delete() {
        do {
            try installer.delete(model)
        } catch {
            toaster.show("Couldn’t delete \(model.short)", symbol: "exclamationmark.triangle")
        }
    }

    private var download: String { ByteCountFormatter.string(fromByteCount: model.source.size, countStyle: .file) }
}

private extension Optional where Wrapped == Installer.Phase {
    var isFailure: Bool { if case .failed = self { true } else { false } }
}
