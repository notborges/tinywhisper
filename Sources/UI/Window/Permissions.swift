import AVFoundation
import AppKit

/// The two permissions dictation needs, kept current while the window is open: while one is missing it checks
/// once a second, so a switch flipped in System Settings shows up right away, and it stops once both are given.
final class Permissions: ObservableObject {
    @Published private(set) var microphone = Microphone.permission
    @Published private(set) var accessibility = Hotkeys.trusted
    private var timer: Timer?
    private var promptedAccessibility = false

    var missing: Bool { microphone != .authorized || !accessibility }

    func watch() {
        refresh()
        guard timer == nil, missing else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func stopWatching() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        let mic = Microphone.permission, trusted = Hotkeys.trusted
        if mic != microphone || trusted != accessibility {
            withMotion(Motion.smooth) {
                microphone = mic
                accessibility = trusted
            }
        }
        if !missing { stopWatching() }
    }

    /// Asks the first time; once macOS has an answer, only System Settings can change it.
    func allowMicrophone() {
        if microphone == .notDetermined {
            Microphone.requestPermission { [weak self] _ in self?.refresh() }
        } else {
            open("Privacy_Microphone")
        }
        watch()
    }

    /// macOS shows its own prompt once; after that, the Accessibility list opens directly.
    func allowAccessibility() {
        if promptedAccessibility {
            open("Privacy_Accessibility")
        } else {
            promptedAccessibility = true
            Hotkeys.requestTrust()
        }
        watch()
    }

    private func open(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}
