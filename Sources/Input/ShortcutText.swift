import AppKit
import Carbon

extension Shortcut {
    /// Each modifier as AppKit and Carbon know it, with its symbol, in the order macOS writes them.
    private static let modifierTable: [(flag: NSEvent.ModifierFlags, carbon: Int, symbol: String)] = [
        (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘"),
    ]

    /// F1 to F20, the keys that work as a shortcut without a modifier.
    private static let functionKeys: Set<UInt16> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107,
                                                     113, 106, 64, 79, 80, 90]

    init?(event: NSEvent) {
        let flags = event.modifierFlags
        let m = Self.modifierTable.filter { flags.contains($0.flag) }.reduce(0) { $0 | UInt32($1.carbon) }
        guard m != 0 || Self.functionKeys.contains(event.keyCode) else { return nil }
        self.init(keyCode: UInt32(event.keyCode), modifiers: m)
    }

    var modifierFlags: NSEvent.ModifierFlags {
        Self.modifierTable.filter { modifiers & UInt32($0.carbon) != 0 }.reduce(into: []) { $0.insert($1.flag) }
    }

    var text: String {
        Self.modifierTable.filter { modifiers & UInt32($0.carbon) != 0 }.map(\.symbol).joined() + keyName
    }

    /// The key as a menu key equivalent, when it is a printable key.
    var menuKey: String? {
        switch keyCode {
        case 49: " "
        case 36, 48, 51, 53: nil
        default: Self.character(keyCode).map { $0.lowercased() }
        }
    }

    private var keyName: String {
        let named: [UInt32: String] = [
            49: "Space", 36: "↩", 48: "⇥", 51: "⌫", 53: "⎋", 123: "←", 124: "→", 125: "↓", 126: "↑",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9",
            109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18",
            80: "F19", 90: "F20",
        ]
        return named[keyCode] ?? Self.character(keyCode)?.uppercased() ?? "Key \(keyCode)"
    }

    private static func character(_ keyCode: UInt32) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> String? in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            var dead: UInt32 = 0
            var chars = [UniChar](repeating: 0, count: 4)
            var n = 0
            let r = UCKeyTranslate(layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                   OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, chars.count, &n, &chars)
            return r == noErr && n > 0 ? String(utf16CodeUnits: chars, count: n) : nil
        }
    }
}
