import AppKit

/// Types text into the focused app by pasting it, then puts back what the clipboard held. Main thread only.
enum Paster {
    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    /// The clipboard from before a paste, until it is put back.
    private static var held: (items: [NSPasteboardItem], changeCount: Int, restore: DispatchWorkItem)?

    static func copy(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    /// A paste that comes while the previous one still holds the clipboard keeps that one's original, so the
    /// clipboard ends as it was before the first.
    static func paste(_ text: String, restore: Bool) {
        let pb = NSPasteboard.general
        let carried = held.flatMap { $0.changeCount == pb.changeCount ? $0.items : nil }
        held?.restore.cancel()
        held = nil
        let saved = restore ? carried ?? snapshot(pb) : nil
        pb.clearContents()
        pb.setString(text, forType: .string)
        if restore { pb.setString("", forType: transient) }
        let ours = pb.changeCount
        pressCommandV()
        guard let saved else { return }
        let item = DispatchWorkItem {
            held = nil
            guard pb.changeCount == ours else { return }
            pb.clearContents()
            if !saved.isEmpty { pb.writeObjects(saved) }
        }
        held = (saved, ours, item)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
    }

    private static func snapshot(_ pb: NSPasteboard) -> [NSPasteboardItem] {
        (pb.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
    }

    private static func pressCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let v: CGKeyCode = 9
        let down = CGEvent(keyboardEventSource: source, virtualKey: v, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: v, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}
