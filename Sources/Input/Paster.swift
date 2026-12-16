import AppKit

/// Types text into the focused app by pasting it, then puts back what the clipboard held. Clipboard writes stay on the main thread.
enum Paster {
    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    /// The clipboard from before a paste, until it is put back.
    private static var held: (snapshot: Snapshot, changeCount: Int, restore: DispatchWorkItem)?

    static func copy(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    /// Rich formats can be expensive to materialize. Read them alongside final inference.
    /// Only transfer immutable data across threads, never pasteboard items or their providers.
    struct Snapshot {
        let changeCount: Int
        let items: [[(NSPasteboard.PasteboardType, Data)]]

        func restoredItems() -> [NSPasteboardItem] {
            items.map { representations in
                let item = NSPasteboardItem()
                for (type, data) in representations { item.setData(data, forType: type) }
                return item
            }
        }
    }

    static func prepare(_ pb: NSPasteboard = .general) -> Task<Snapshot?, Never>? {
        let count = pb.changeCount
        guard held?.changeCount != count, let types = pb.types,
              types.contains(where: { $0 != .string }) else { return nil }
        let name = pb.name
        return Task.detached(priority: .userInitiated) {
            let board = NSPasteboard(name: name)
            guard board.changeCount == count else { return nil }
            let result = snapshot(board)
            return board.changeCount == count ? result : nil
        }
    }

    /// Unknown roles include custom editors. Only suppress a paste on a clear negative signal.
    static func nonTextRole(_ role: String) -> Bool {
        switch role {
        case kAXButtonRole, kAXCheckBoxRole, kAXRadioButtonRole, kAXSliderRole, kAXStaticTextRole,
             kAXMenuItemRole, kAXWindowRole, kAXToolbarRole: true
        default: false
        }
    }

    enum Focus { case nonText, missing, unknownOrEditable }

    /// Check only focus and role, without reading the contents of the field.
    static func checkFocus(_ pid: pid_t) -> Task<Focus, Never> {
        Task.detached(priority: .userInitiated) {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.015)
            var focused: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused)
            if status == .noValue { return .missing }
            guard status == .success, let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return .unknownOrEditable }
            let element = focused as! AXUIElement
            AXUIElementSetMessagingTimeout(element, 0.015)
            var role: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role) == .success,
                  let name = role as? String else { return .unknownOrEditable }
            return nonTextRole(name) ? .nonText : .unknownOrEditable
        }
    }

    static func paste(_ text: String, restore: Bool, prepared: Task<Snapshot?, Never>? = nil,
                      focus: Task<Focus, Never>? = nil, onMiss: @escaping () -> Void) {
        guard let target = NSWorkspace.shared.frontmostApplication?.processIdentifier else { onMiss(); return }
        let pb = NSPasteboard.general
        let count = pb.changeCount
        let task = restore ? prepared ?? prepare(pb) : nil
        Task { @MainActor in
            let destination = await focus?.value
            guard destination != .nonText else { onMiss(); return }
            let ready = await task?.value
            guard pb.changeCount == count, NSWorkspace.shared.frontmostApplication?.processIdentifier == target else {
                onMiss()
                return
            }
            // Some editors report no focus even when they accept Command-V.
            if destination == .missing { onMiss() }
            write(text, restore: restore, prepared: ready, onMiss: onMiss)
        }
    }

    /// A rapid second paste must restore the original clipboard, not the first dictation.
    private static func write(_ text: String, restore: Bool, prepared: Snapshot?, onMiss: () -> Void) {
        let pb = NSPasteboard.general
        let carried = held.flatMap { $0.changeCount == pb.changeCount ? $0.snapshot : nil }
        held?.restore.cancel()
        held = nil
        let ready = prepared?.changeCount == pb.changeCount ? prepared : nil
        let saved = restore ? carried ?? ready ?? snapshot(pb) : nil
        guard carried != nil || saved == nil || saved?.changeCount == pb.changeCount else {
            onMiss()
            return
        }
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
            if !saved.items.isEmpty { pb.writeObjects(saved.restoredItems()) }
        }
        held = (saved, ours, item)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
    }

    private static func snapshot(_ pb: NSPasteboard) -> Snapshot {
        let count = pb.changeCount
        let items = (pb.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
        return Snapshot(changeCount: count, items: items)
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
