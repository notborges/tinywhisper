import AppKit

enum Sound: String {
    case start = "Tink", stop = "Pop", cancel = "Funk"

    private static var cache: [Sound: NSSound] = [:]

    func play() {
        guard let s = Sound.cache[self] ?? NSSound(named: rawValue) else { return }
        Sound.cache[self] = s
        s.stop()
        s.volume = 0.3
        s.play()
    }
}
