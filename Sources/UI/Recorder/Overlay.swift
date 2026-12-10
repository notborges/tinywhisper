import AppKit

/// A borderless panel that floats over everything and never takes focus, so text lands in the app that had it.
func overlayPanel(level: NSWindow.Level) -> NSPanel {
    let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 100, height: 40),
                    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = false
    p.level = level
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    p.isReleasedWhenClosed = false
    p.hidesOnDeactivate = false
    return p
}

/// macOS can drop a hidden all-Spaces panel back onto a single Space, and setting the behavior again doesn't undo
/// it. Such a panel is replaced by a fresh one holding the same view.
func onActiveSpace(_ p: NSPanel) -> NSPanel {
    guard p.windowNumber > 0, !p.isOnActiveSpace else { return p }
    let fresh = overlayPanel(level: p.level)
    fresh.ignoresMouseEvents = p.ignoresMouseEvents
    let view = p.contentView
    p.contentView = nil
    p.close()
    fresh.contentView = view
    return fresh
}

func pointerScreen() -> NSScreen? {
    NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
}
