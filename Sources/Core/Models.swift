import Foundation

/// Model files Tinywhisper knows, looked up in Paths.models.
enum ModelFile: String, CaseIterable, Identifiable {
    case cohere = "cohere-nano.q8.fstt"
    case parakeetV3 = "parakeet-v3.q8.fstt"
    case parakeet110m = "parakeet-110m.q8.fstt"
    case cleanup = "s1-mini.q8.fstt"

    var id: String { rawValue }
    var url: URL { Paths.models.appendingPathComponent(rawValue) }
    var installed: Bool {
        var directory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &directory) && !directory.boolValue
    }
    var isSpeech: Bool { self != .cleanup }

    var title: String {
        switch self {
        case .cohere: "Cohere Transcribe 2 Nano"
        case .parakeetV3: "Parakeet TDT 0.6B v3"
        case .parakeet110m: "Parakeet TDT 110M"
        case .cleanup: "S1-mini"
        }
    }

    var short: String {
        switch self {
        case .cohere: "Cohere Nano"
        case .parakeetV3: "Parakeet v3"
        case .parakeet110m: "Parakeet 110M"
        case .cleanup: "S1-mini"
        }
    }

    var symbol: String { isSpeech ? "waveform" : "text.badge.checkmark" }

    var languages: String {
        switch self {
        case .cohere: "14 languages"
        case .parakeetV3: "25 languages"
        case .parakeet110m: "English"
        case .cleanup: "English"
        }
    }

    var summary: String {
        switch self {
        case .cohere: "14 languages. Clean or verbatim text."
        case .parakeetV3: "25 European languages, detected automatically."
        case .parakeet110m: "English only."
        case .cleanup: "Rewrites transcripts: punctuation, capitals, numbers, fillers."
        }
    }

    /// Cohere is the only model that takes a language and a verbatim switch.
    var hasOptions: Bool { self == .cohere }

    static let languages: [(code: String, name: String)] = [
        ("auto", "Detect"), ("en", "English"), ("pt", "Portuguese"), ("es", "Spanish"), ("fr", "French"),
        ("de", "German"), ("it", "Italian"), ("nl", "Dutch"), ("pl", "Polish"), ("el", "Greek"), ("ar", "Arabic"),
        ("ja", "Japanese"), ("ko", "Korean"), ("zh", "Chinese"), ("vi", "Vietnamese"),
    ]
}
