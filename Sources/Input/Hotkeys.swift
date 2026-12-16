import AppKit
import Carbon

/// Global keys: the push-to-talk modifier, read from a tap on modifier changes, the toggle shortcut, registered
/// with Carbon, and Escape, which a second tap swallows only while a recording runs. Both taps are active taps,
/// which Accessibility covers: a listen-only tap would fall under Input Monitoring, and without that permission
/// macOS only shows it keys pressed while Tinywhisper is the frontmost app.
final class Hotkeys {
    var onTriggerDown: () -> Void = {}
    var onTriggerUp: () -> Void = {}
    /// A key typed while the trigger is held, as in Fn+arrow: the press was a shortcut, not a dictation.
    var onKeyWhileHeld: () -> Void = {}
    var onPasteLast: () -> Void = {}
    var onToggle: () -> Void = {}
    var onEscape: () -> Void = {}

    /// Changing the key while it is held ends that press.
    var trigger = TriggerKey.fn {
        didSet { if triggerDown { setTrigger(false) } }
    }
    /// Swallow Escape and report it through onEscape.
    var captureEscape = false {
        didSet { updateKeyTap() }
    }

    private var flagsTap: CFMachPort?
    private var keyTap: CFMachPort?
    private var triggerDown = false
    enum Action: UInt32 { case toggle = 1, pasteLast }
    private var hotKeys: [Action: EventHotKeyRef] = [:]
    private(set) var shortcuts: [Action: Shortcut] = [:]
    private var hotKeyHandler: EventHandlerRef?

    static var trusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
    }

    /// Creates the taps; returns false without Accessibility access. Trying without it would make macOS ask for
    /// Input Monitoring instead, a second permission the app doesn't need.
    @discardableResult
    func start() -> Bool {
        guard Self.trusted else { return false }
        if flagsTap == nil {
            flagsTap = makeTap(mask: 1 << CGEventType.flagsChanged.rawValue) { me, event in
                me.flagsChanged(event)
                return Unmanaged.passUnretained(event)
            }
        }
        if keyTap == nil {
            keyTap = makeTap(mask: 1 << CGEventType.keyDown.rawValue) { me, event in
                me.keyDown(event)
            }
            updateKeyTap()
        }
        return flagsTap != nil && keyTap != nil
    }

    private typealias Handler = (Hotkeys, CGEvent) -> Unmanaged<CGEvent>?

    /// The box holding the handler lives as long as the app, like the one Hotkeys that makes the taps.
    private func makeTap(mask: CGEventMask, handler: @escaping Handler) -> CFMachPort? {
        let box = Unmanaged.passRetained(TapBox(owner: self, handler: handler)).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, ctx in
                let box = Unmanaged<TapBox>.fromOpaque(ctx!).takeUnretainedValue()
                guard let owner = box.owner else { return Unmanaged.passUnretained(event) }
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    owner.reenable()
                    return Unmanaged.passUnretained(event)
                }
                return box.handler(owner, event)
            }, userInfo: box)
        else {
            Unmanaged<TapBox>.fromOpaque(box).release()
            return nil
        }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        return tap
    }

    /// macOS turns a tap off when it is slow; the release of the trigger may have been missed meanwhile. A press
    /// that was missed is left alone, since the key may be held for a shortcut.
    private func reenable() {
        if let flagsTap { CGEvent.tapEnable(tap: flagsTap, enable: true) }
        if triggerDown && !isHeld(CGEventSource.flagsState(.combinedSessionState)) { setTrigger(false) }
        updateKeyTap()
    }

    /// The key tap sees every keystroke, so it runs only while the trigger is held or a recording can be cancelled.
    private func updateKeyTap() {
        if let keyTap { CGEvent.tapEnable(tap: keyTap, enable: captureEscape || triggerDown) }
    }

    private func flagsChanged(_ event: CGEvent) {
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        guard trigger != .off, code == trigger.keyCode else { return }
        let down = isHeld(event.flags)
        if down != triggerDown { setTrigger(down) }
    }

    /// Right-side keys are read from the per-side bits, so the left key of the same kind doesn't count.
    private func isHeld(_ flags: CGEventFlags) -> Bool {
        let raw = flags.rawValue
        switch trigger {
        case .fn: return flags.contains(.maskSecondaryFn)
        case .rightOption: return raw & UInt64(NX_DEVICERALTKEYMASK) != 0
        case .rightCommand: return raw & UInt64(NX_DEVICERCMDKEYMASK) != 0
        case .rightControl: return raw & UInt64(NX_DEVICERCTLKEYMASK) != 0
        case .off: return false
        }
    }

    private func setTrigger(_ down: Bool) {
        triggerDown = down
        updateKeyTap()
        down ? onTriggerDown() : onTriggerUp()
    }

    private func keyDown(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        if captureEscape && event.getIntegerValueField(.keyboardEventKeycode) == 53 {
            onEscape()
            return nil
        }
        if triggerDown { onKeyWhileHeld() }
        return Unmanaged.passUnretained(event)
    }

    /// Keep the previous binding if macOS refuses the replacement.
    func register(_ shortcut: Shortcut?, for action: Action) -> Bool {
        guard shortcut != shortcuts[action] else { return true }
        guard let shortcut else {
            if let old = hotKeys.removeValue(forKey: action) { UnregisterEventHotKey(old) }
            shortcuts[action] = nil
            return true
        }
        guard !shortcuts.values.contains(shortcut) else { return false }
        if hotKeyHandler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, ctx in
                var id = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                      id.signature == 0x6664_7463, let action = Action(rawValue: id.id) else {
                    return OSStatus(eventNotHandledErr)
                }
                let me = Unmanaged<Hotkeys>.fromOpaque(ctx!).takeUnretainedValue()
                DispatchQueue.main.async {
                    switch action {
                    case .toggle: me.onToggle()
                    case .pasteLast: me.onPasteLast()
                    }
                }
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &hotKeyHandler)
            guard status == noErr else { return false }
        }
        var registered: EventHotKeyRef?
        guard RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, EventHotKeyID(signature: 0x6664_7463, id: action.rawValue),
                                  GetApplicationEventTarget(), 0, &registered) == noErr
        else { return false }
        if let old = hotKeys[action] { UnregisterEventHotKey(old) }
        hotKeys[action] = registered
        shortcuts[action] = shortcut
        return true
    }
}

private extension TriggerKey {
    var keyCode: Int64 {
        switch self {
        case .fn: 63
        case .rightOption: 61
        case .rightCommand: 54
        case .rightControl: 62
        case .off: -1
        }
    }
}

private final class TapBox {
    weak var owner: Hotkeys?
    let handler: (Hotkeys, CGEvent) -> Unmanaged<CGEvent>?

    init(owner: Hotkeys, handler: @escaping (Hotkeys, CGEvent) -> Unmanaged<CGEvent>?) {
        self.owner = owner
        self.handler = handler
    }
}
