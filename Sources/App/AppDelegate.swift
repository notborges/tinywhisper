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
        hotkeys.onToggle = { [weak self] in self?.dictation.toggle() }

        store.$config.map(\.trigger).removeDuplicates().sink { [weak self] in self?.hotkeys.trigger = $0 }.store(in: &watchers)
        store.$config.map(\.toggle).removeDuplicates().sink { [weak self] in self?.registerToggle($0) }.store(in: &watchers)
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
    private func registerToggle(_ shortcut: Shortcut?) {
        guard !hotkeys.setToggle(shortcut), let shortcut else { return }
        if let previous = hotkeys.toggle {
            DispatchQueue.main.async { [weak self] in self?.store.config.toggle = previous }
        }
        window.show(.home, notice: "macOS refused \(shortcut.text) as the start and stop shortcut. Choose another in Settings.")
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
