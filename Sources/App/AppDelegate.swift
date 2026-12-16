import AppKit
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = Store()
    private let engine = Engine()
    private let recorder = RecorderPanel()
    private let hotkeys = Hotkeys()
    private lazy var dictation = Dictation(store: store, engine: engine, recorder: recorder)
    private lazy var window = MainWindow(store: store, engine: engine)
    private var status: StatusMenu!
    private var watchers: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ note: Notification) {
        try? FileManager.default.createDirectory(at: Paths.models, withIntermediateDirectories: true)
        MainMenu.install()
        status = StatusMenu(store: store)
        status.onToggle = { [weak self] in self?.dictation.toggle() }
        status.onPasteLast = { [weak self] in self?.pasteLast() }
        status.onOpen = { [weak self] page in self?.window.show(page) }
        recorder.onClick = { [weak self] in self?.dictation.toggle() }

        dictation.onState = { [weak self] state in
            self?.status.setState(state)
            self?.window.setDictation(state)
            self?.hotkeys.captureEscape = state == .recording
        }
        dictation.onError = { [weak self] message in self?.window.show(.home, notice: message) }

        hotkeys.onTriggerDown = { [weak self] in self?.dictation.triggerDown() }
        hotkeys.onTriggerUp = { [weak self] in self?.dictation.triggerUp() }
        hotkeys.onKeyWhileHeld = { [weak self] in self?.dictation.keyWhileHeld() }
        hotkeys.onEscape = { [weak self] in self?.dictation.cancel() }
        hotkeys.onPasteLast = { [weak self] in self?.pasteLast() }
        hotkeys.onToggle = { [weak self] in self?.dictation.toggle() }

        store.$config.map(\.trigger).removeDuplicates().sink { [weak self] in self?.hotkeys.trigger = $0 }.store(in: &watchers)
        store.$config.map(\.toggle).removeDuplicates().sink { [weak self] in self?.register($0, for: .toggle) }.store(in: &watchers)
        store.$config.map(\.pasteLast).removeDuplicates().sink { [weak self] in self?.register($0, for: .pasteLast) }.store(in: &watchers)
        store.$config.map { [$0.historyDays, $0.keepAudio ? 1 : 0] }.removeDuplicates()
            .sink { History.shared.setRetention(days: $0[0], keepAudio: $0[1] == 1) }.store(in: &watchers)
        startHotkeys()

        let c = store.config
        if let problem = store.loadError {
            window.show(.home, notice: problem)
        } else if !Hotkeys.trusted || Microphone.permission != .authorized || !(ModelFile(rawValue: c.mode.model)?.installed ?? false) {
            window.show(.home)
        }
    }

    /// A shortcut macOS refuses is put back to the one still registered, if any, and Home says why. The setting
    /// is put back after the change that set it has been stored.
    private func register(_ shortcut: Shortcut?, for action: Hotkeys.Action) {
        guard !hotkeys.register(shortcut, for: action), let shortcut else { return }
        let previous = hotkeys.shortcuts[action]
        DispatchQueue.main.async { [weak self] in
            switch action {
            case .toggle: self?.store.config.toggle = previous
            case .pasteLast: self?.store.config.pasteLast = previous
            }
        }
        window.show(.home, notice: "macOS refused \(shortcut.text). Choose another shortcut in Settings.")
    }

    private var recovering = false

    private func pasteLast() {
        guard !recovering, dictation.state == .idle,
              let target = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        recovering = true
        Task { @MainActor in
            defer { recovering = false }
            let text = try? await History.shared.lastDictation()
            guard dictation.state == .idle, NSWorkspace.shared.frontmostApplication?.processIdentifier == target,
                  let text, !text.isEmpty else { NSSound.beep(); return }
            if Hotkeys.trusted {
                // An explicit retry also works in apps that expose no editable accessibility element.
                Paster.paste(text, restore: store.config.restoreClipboard) {
                    guard self.dictation.state == .idle else { return }
                    self.recorder.showRecovery(self.store.config.pasteLast)
                }
            } else {
                Paster.copy(text)
            }
        }
    }

    /// The event taps need Accessibility access; macOS posts this notification when any app's access changes.
    private func startHotkeys() {
        guard !hotkeys.start() else { return }
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.hotkeys.start() }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        window.show(.home)
        return false
    }

    /// A recording opened with Tinywhisper from Finder, or dropped on its icon.
    func application(_ application: NSApplication, open urls: [URL]) {
        if let url = urls.first { window.transcribe(url) }
    }

    func applicationWillTerminate(_ note: Notification) {
        store.save()
        History.shared.closeWindow()
        History.shared.flush()
    }
}
