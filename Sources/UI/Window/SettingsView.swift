import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(WindowState.self) private var state
    @State private var devices: [InputDevice] = []
    @State private var login = false
    @EnvironmentObject var permissions: Permissions

    private var threadsNote: String {
        let most = Engine.autoThreads
        let automatic = most > 4 ? "Automatic uses 4 for up to 10 seconds of audio and \(most) for longer." : "Automatic uses \(most)."
        return "More threads finish sooner; fewer use less energy. \(automatic) Live text updates on a single thread."
    }

    var body: some View {
        PageView(title: "Settings") {
            Panel(title: "Keys", footer: keysFooter) {
                Row(icon: "keyboard", title: "Push to talk", detail: "Hold to record. Tap to go hands-free.") {
                    KeyPicker(selection: $store.config.trigger)
                }
                Row(icon: "command", title: "Start and stop", detail: "Records until pressed again.") {
                    ShortcutField(shortcut: $store.config.toggle)
                }
                Row(icon: "doc.on.clipboard", title: "Paste last dictation", detail: "Insert the latest saved dictation at the cursor.") {
                    ShortcutField(shortcut: $store.config.pasteLast)
                }
            }
            VStack(alignment: .leading, spacing: Space.x3) {
                Eyebrow(text: "Recorder").padding(.leading, Space.x1)
                ChoiceTiles(selection: $store.config.recorder, options: RecorderStyle.allCases.map { ($0, $0.title) }) { style in
                    RecorderPicture(style: style)
                }
                Rows {
                    Row(icon: "rectangle.topthird.inset.filled", title: "Position",
                        detail: "At the top it grows out of the notch, on screens that have one.") {
                        Segmented(selection: $store.config.recorderPosition,
                                  options: RecorderPosition.allCases.map { ($0, $0.title) })
                    }
                    Row(icon: "speaker.wave.2", title: "Sounds", detail: "A soft click when recording starts and stops.") {
                        Switch(isOn: $store.config.sounds)
                    }
                }
                .card()
            }
            Panel(title: "Microphone", footer: "Automatic uses the system’s input, but the Mac’s own microphone in place of Bluetooth headphones. Their microphone would switch them to call quality while you talk.") {
                Row(icon: "mic", title: "Record from") {
                    Select(selection: $store.config.microphone,
                           options: [(nil, "Automatic")] + devices.map { (Optional($0.uid), $0.name) },
                           symbol: { uid in uid.flatMap { u in devices.first { $0.uid == u }?.symbol } ?? "wand.and.sparkles" })
                }
            }
            Panel(title: "Text") {
                Row(icon: "arrow.down.doc", title: "Paste into the active app", detail: "Off leaves the text on the clipboard.") {
                    Switch(isOn: $store.config.paste)
                }
                Row(icon: "clipboard", title: "Keep the clipboard as it was") {
                    Switch(isOn: $store.config.restoreClipboard).disabled(!store.config.paste)
                }
            }
            Panel(title: "History") {
                Row(icon: "calendar", title: "Keep dictations") {
                    Select(selection: $store.config.historyDays,
                           options: [(7, "1 week"), (30, "1 month"), (90, "3 months"), (0, "Forever")])
                }
                Row(icon: "waveform", title: "Keep audio", detail: "To play it back or transcribe it again.") {
                    Switch(isOn: $store.config.keepAudio)
                }
            }
            Panel(title: "System", footer: threadsNote) {
                Row(icon: "cpu", title: "Threads") {
                    Select(selection: $store.config.threads,
                           options: [(0, "Automatic")] + [1, 2, 4, 6, 8].map { ($0, "\($0)") })
                }
                Row(icon: "power", title: "Open at login") {
                    Switch(isOn: Binding(get: { login }, set: { on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            login = on
                        } catch {
                            login = SMAppService.mainApp.status == .enabled
                        }
                    }))
                }
                Row(icon: "mic", title: "Microphone", detail: "To hear you. Audio never leaves this Mac.") {
                    Permission(ok: permissions.microphone == .authorized, allow: permissions.allowMicrophone)
                }
                Row(icon: "accessibility", title: "Accessibility", detail: "To notice the dictation key and type the text.") {
                    Permission(ok: permissions.accessibility, allow: permissions.allowAccessibility)
                }
            }
        }
        .task(id: state.page == .settings ? state.activation : nil) {
            guard state.page == .settings else { return }
            login = SMAppService.mainApp.status == .enabled
            let inputs = await Task.detached(priority: .userInitiated) { InputDevice.all() }.value
            if !Task.isCancelled, devices != inputs { devices = inputs }
        }
    }

    private var keysFooter: String? {
        switch store.config.trigger {
        case .fn: "If fn also opens the emoji picker, set “Press 🌐 key to” to “Do Nothing” in System Settings › Keyboard."
        case .off: "Only the shortcut and the menu bar icon start a recording."
        default: nil
        }
    }
}

/// The push-to-talk key as a key cap; clicking it lists the choices.
private struct KeyPicker: View {
    @Binding var selection: TriggerKey
    @State private var open = false
    @State private var hover = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 7) {
                if selection == .off {
                    Text("Off").font(Typo.callout.weight(.medium)).foregroundStyle(Palette.ink2)
                } else {
                    KeyCap(text: selection.keyLabel).allowsHitTesting(false)
                }
                Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .bold)).foregroundStyle(Palette.ink2)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(hover || open ? Palette.hover : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(ClickStyle())
        .hovering($hover)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            OptionList(options: TriggerKey.allCases.map { ($0, $0.title) }, selection: selection) { key in
                selection = key
                open = false
            }
        }
    }
}

/// Allowed, or a button that asks for it.
private struct Permission: View {
    let ok: Bool
    let allow: () -> Void

    var body: some View {
        Group {
            if ok {
                HStack(spacing: 7) {
                    StatusDot(color: Palette.positive)
                    Text("Allowed").font(Typo.callout).foregroundStyle(Palette.ink2)
                }
            } else {
                Button("Allow", action: allow).button(.primary, small: true)
            }
        }
        .transition(.opacity)
    }
}

/// A small drawing of each recorder style.
private struct RecorderPicture: View {
    let style: RecorderStyle

    var body: some View {
        switch style {
        case .text:
            VStack(spacing: 5) {
                VStack(alignment: .leading, spacing: 3) {
                    Capsule().fill(Color(white: 0.92)).frame(width: 70, height: 3)
                    Capsule().fill(Color(white: 0.92)).frame(width: 52, height: 3)
                }
                .padding(7)
                .background(Color(white: 0.04), in: .rounded(8))
                PillPreview(scale: 0.42)
            }
        case .mini:
            PillPreview(scale: 0.5)
        case .hidden:
            Image(systemName: "eye.slash").font(.system(size: 18)).foregroundStyle(Palette.ink3)
        }
    }
}

/// Click, then press the new shortcut. Esc cancels, Delete removes the shortcut.
struct ShortcutField: View {
    @Binding var shortcut: Shortcut?
    @State private var recording = false
    @State private var monitor: Any?
    @Environment(WindowState.self) private var window

    var body: some View {
        Button {
            recording ? stop() : start()
        } label: {
            Group {
                if recording {
                    HStack(spacing: 7) {
                        StatusDot(color: Palette.live, breathing: true)
                        Text("Press keys").font(Typo.callout.weight(.medium)).foregroundStyle(Palette.ink)
                    }
                    .padding(.horizontal, 12).frame(height: 28)
                    .overlay(Capsule().strokeBorder(Palette.ink.opacity(0.5), lineWidth: 1.5))
                } else if let shortcut {
                    KeyCap(text: shortcut.text).allowsHitTesting(false)
                } else {
                    Text("Set shortcut").font(Typo.callout.weight(.medium)).foregroundStyle(Palette.ink)
                        .padding(.horizontal, 12).frame(height: 28)
                        .overlay(Capsule().strokeBorder(Palette.ink.opacity(0.2)))
                }
            }
            .transition(.opacity)
        }
        .buttonStyle(ClickStyle())
        .animation(Motion.pick(Motion.snappy), value: recording)
        .animation(Motion.pick(Motion.snappy), value: shortcut)
        .onDisappear(perform: stop)
        .onChange(of: window.page) { stop() }
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            switch event.keyCode {
            case 53: stop()
            case 51, 117: shortcut = nil; stop()
            default:
                if let s = Shortcut(event: event) {
                    shortcut = s
                    stop()
                }
            }
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
