import Foundation

enum Paths {
    static let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Tinywhisper", isDirectory: true)
    static let models = support.appendingPathComponent("Models", isDirectory: true)
    static let history = support.appendingPathComponent("History", isDirectory: true)
    static let config = support.appendingPathComponent("config.json")
    /// Original weights while a model is downloaded and converted.
    static let downloads = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("io.github.notborges.tinywhisper/Downloads", isDirectory: true)
}

struct Mode: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var model = ModelFile.cohere.rawValue
    var language = "auto"
    var verbatim = false
    var cleanup = false
    var style = CleanupStyle.semiFormal
    var lists = false
    var email = false

    var cleanupControl: String {
        "[Styling: \(style.rawValue)] [Structure: \(lists ? "lists" : "prose")] [Context: \(email ? "email" : "general")]"
    }

    var liveText = true
    var apps: [String] = []

    static let standard = Mode(name: "Default")
}

enum CleanupStyle: String, Codable, CaseIterable, Identifiable {
    case casual, semiCasual = "semi-casual", semiFormal = "semi-formal", formal
    var id: String { rawValue }
    var title: String {
        switch self {
        case .casual: "Casual"
        case .semiCasual: "Relaxed"
        case .semiFormal: "Neutral"
        case .formal: "Formal"
        }
    }
}

struct Replacement: Codable, Hashable, Identifiable {
    var id = UUID()
    var from: String
    var to: String
}

/// The key held for push to talk. A short tap starts a hands-free recording instead, ended by another tap.
enum TriggerKey: String, Codable, CaseIterable, Identifiable {
    case fn, rightOption, rightCommand, rightControl, off
    var id: String { rawValue }
    var title: String {
        switch self {
        case .fn: "Fn (Globe)"
        case .rightOption: "Right Option"
        case .rightCommand: "Right Command"
        case .rightControl: "Right Control"
        case .off: "Off"
        }
    }
}

extension TriggerKey {
    var keyLabel: String {
        switch self {
        case .fn: "fn"
        case .rightOption: "right ⌥"
        case .rightCommand: "right ⌘"
        case .rightControl: "right ⌃"
        case .off: "–"
        }
    }
}

enum RecorderStyle: String, Codable, CaseIterable, Identifiable {
    case text, mini, hidden
    var id: String { rawValue }
    var title: String {
        switch self {
        case .text: "With text"
        case .mini: "Mini"
        case .hidden: "Hidden"
        }
    }
}

enum RecorderPosition: String, Codable, CaseIterable, Identifiable {
    case top, bottom
    var id: String { rawValue }

    var title: String {
        switch self {
        case .top: "Top"
        case .bottom: "Bottom"
        }
    }
}

struct Shortcut: Codable, Hashable {
    var keyCode: UInt32
    var modifiers: UInt32 /* Carbon modifier flags */
    static let optionSpace = Shortcut(keyCode: 49, modifiers: 0x0800)
}

struct Config: Codable {
    var modes = [Mode.standard]
    var activeMode = Mode.standard.id
    var vocabulary: [String] = []
    var replacements: [Replacement] = []
    var trigger = TriggerKey.fn
    var toggle: Shortcut? = .optionSpace
    var pasteLast: Shortcut?
    var recorder = RecorderStyle.text
    var recorderPosition = RecorderPosition.top
    var sounds = true
    /// The picked microphone's Core Audio UID; nil picks automatically.
    var microphone: String?
    var paste = true
    var restoreClipboard = true
    var keepAudio = true
    var historyDays = 30
    var threads = 0

    init() {}

    /// Threads for audio this long. Automatic uses at most 4 up to 10 s, where more save only a few milliseconds for
    /// twice the CPU, and every performance core, at most 8, above that.
    func threads(for seconds: Double) -> Int {
        if threads > 0 { return threads }
        return seconds > 10 ? Engine.autoThreads : min(Engine.autoThreads, 4)
    }

    /// Threads for the cleanup model. It writes one token after another, where more threads help at any length.
    var cleanupThreads: Int { threads > 0 ? threads : Engine.autoThreads }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        modes = try c.decodeIfPresent([Mode].self, forKey: .modes) ?? d.modes
        if modes.isEmpty { modes = d.modes }
        activeMode = try c.decodeIfPresent(UUID.self, forKey: .activeMode) ?? modes[0].id
        vocabulary = try c.decodeIfPresent([String].self, forKey: .vocabulary) ?? d.vocabulary
        replacements = try c.decodeIfPresent([Replacement].self, forKey: .replacements) ?? d.replacements
        trigger = (try? c.decodeIfPresent(TriggerKey.self, forKey: .trigger)) ?? d.trigger
        toggle = try c.decodeIfPresent(Shortcut.self, forKey: .toggle)
        pasteLast = try c.decodeIfPresent(Shortcut.self, forKey: .pasteLast)
        recorder = (try? c.decodeIfPresent(RecorderStyle.self, forKey: .recorder)) ?? d.recorder
        recorderPosition = (try? c.decodeIfPresent(RecorderPosition.self, forKey: .recorderPosition)) ?? d.recorderPosition
        sounds = try c.decodeIfPresent(Bool.self, forKey: .sounds) ?? d.sounds
        microphone = try c.decodeIfPresent(String.self, forKey: .microphone)
        paste = try c.decodeIfPresent(Bool.self, forKey: .paste) ?? d.paste
        restoreClipboard = try c.decodeIfPresent(Bool.self, forKey: .restoreClipboard) ?? d.restoreClipboard
        keepAudio = try c.decodeIfPresent(Bool.self, forKey: .keepAudio) ?? d.keepAudio
        historyDays = try c.decodeIfPresent(Int.self, forKey: .historyDays) ?? d.historyDays
        threads = min(max(try c.decodeIfPresent(Int.self, forKey: .threads) ?? d.threads, 0), 64)
    }

    var mode: Mode { modes.first { $0.id == activeMode } ?? modes[0] }

    /// The mode linked to the app with this bundle identifier, else the active one.
    func mode(forApp bundleID: String?) -> Mode {
        guard let bundleID else { return mode }
        return modes.first { $0.apps.contains(bundleID) } ?? mode
    }
}

extension Mode {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var m = Mode(name: try c.decodeIfPresent(String.self, forKey: .name) ?? "Mode")
        m.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        m.model = try c.decodeIfPresent(String.self, forKey: .model) ?? m.model
        m.language = try c.decodeIfPresent(String.self, forKey: .language) ?? m.language
        m.verbatim = try c.decodeIfPresent(Bool.self, forKey: .verbatim) ?? m.verbatim
        m.cleanup = try c.decodeIfPresent(Bool.self, forKey: .cleanup) ?? m.cleanup
        m.style = (try? c.decodeIfPresent(CleanupStyle.self, forKey: .style)) ?? m.style
        m.lists = try c.decodeIfPresent(Bool.self, forKey: .lists) ?? m.lists
        m.email = try c.decodeIfPresent(Bool.self, forKey: .email) ?? false
        m.liveText = try c.decodeIfPresent(Bool.self, forKey: .liveText) ?? m.liveText
        m.apps = try c.decodeIfPresent([String].self, forKey: .apps) ?? m.apps
        self = m
    }
}

/// Settings, saved to Paths.config shortly after each change. A file that cannot be read is moved aside rather
/// than overwritten, and `loadError` says where it went.
final class Store: ObservableObject {
    @Published var config: Config {
        didSet { scheduleSave() }
    }
    private(set) var loadError: String?
    private var pending: DispatchWorkItem?
    private let writes = DispatchQueue(label: "tinywhisper.config", qos: .utility)

    init() {
        guard FileManager.default.fileExists(atPath: Paths.config.path) else {
            config = Config()
            return
        }
        do {
            config = try JSONDecoder().decode(Config.self, from: Data(contentsOf: Paths.config))
        } catch {
            config = Config()
            let aside = Paths.support.appendingPathComponent("config-unreadable.json")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: Paths.config, to: aside)
            loadError = "The settings could not be read, so Tinywhisper started with the defaults. The old file is config-unreadable.json in its Application Support folder."
        }
    }

    private func scheduleSave() {
        pending?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let snapshot = config
            writes.async { Self.write(snapshot) }
            pending = nil
        }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: item)
    }

    func save() {
        pending?.cancel()
        pending = nil
        let snapshot = config
        writes.sync { Self.write(snapshot) }
    }

    private static func write(_ config: Config) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(config) else { return }
        try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
        try? data.write(to: Paths.config, options: .atomic)
    }
}
