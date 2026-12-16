import AppKit

/// The menu bar icon and its menu, built only when opened.
final class StatusMenu: NSObject, NSMenuDelegate {
    var onToggle: () -> Void = {}
    var onPasteLast: () -> Void = {}
    var onOpen: (Page) -> Void = { _ in }

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let store: Store
    private var state = Dictation.State.idle

    init(store: Store) {
        self.store = store
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        item.autosaveName = "tinywhisper"
        setState(.idle)
    }

    func setState(_ state: Dictation.State) {
        self.state = state
        item.button?.image = Self.icon(state)
    }

    /// The mark as a template image: the notch with bars cut out when idle, a dot while recording, three small
    /// dots while writing.
    static func icon(_ state: Dictation.State) -> NSImage {
        let size = NSSize(width: 24, height: 12)
        let image = NSImage(size: size, flipped: true) { r in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            let body = r.insetBy(dx: 1.5, dy: 0)
            cg.addPath(NotchShape.outline(body, radius: body.height * 0.42, ear: 1.6))
            cg.setFillColor(NSColor.black.cgColor)
            cg.fillPath()
            cg.setBlendMode(.clear)
            let mid = CGPoint(x: r.midX, y: r.midY)
            switch state {
            case .idle:
                for (i, h) in NotchMark.bars.enumerated() {
                    let bar = CGRect(x: mid.x - 7 + CGFloat(i) * 3.25, y: mid.y - h * 3.2, width: 1.5, height: h * 6.4)
                    cg.addPath(CGPath(roundedRect: bar, cornerWidth: 0.75, cornerHeight: 0.75, transform: nil))
                }
            case .recording:
                cg.addEllipse(in: CGRect(x: mid.x - 3, y: mid.y - 3, width: 6, height: 6))
            case .transcribing:
                for i in -1...1 { cg.addEllipse(in: CGRect(x: mid.x + CGFloat(i) * 4.5 - 1.25, y: mid.y - 1.25, width: 2.5, height: 2.5)) }
            }
            cg.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Tinywhisper"
        return image
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let config = store.config
        let start = NSMenuItem(title: state == .idle ? "Start Dictation" : "Stop Dictation",
                               action: state == .transcribing ? nil : #selector(toggle), keyEquivalent: "")
        start.target = self
        if let t = config.toggle, let key = t.menuKey {
            start.keyEquivalent = key
            start.keyEquivalentModifierMask = t.modifierFlags
        }
        menu.addItem(start)
        let paste = NSMenuItem(title: "Paste Last Dictation", action: state == .idle ? #selector(pasteLast) : nil, keyEquivalent: "")
        paste.target = self
        if let shortcut = config.pasteLast, let key = shortcut.menuKey {
            paste.keyEquivalent = key
            paste.keyEquivalentModifierMask = shortcut.modifierFlags
        }
        menu.addItem(paste)
        menu.addItem(.separator())
        menu.addItem(microphoneItem(config))
        menu.addItem(modeItem(config))
        menu.addItem(.separator())
        for (title, page) in [("Transcribe a File…", Page.transcribe), ("History", Page.history), ("Settings…", Page.settings)] {
            let m = NSMenuItem(title: title, action: #selector(open(_:)), keyEquivalent: page == .settings ? "," : "")
            m.target = self
            m.representedObject = page.rawValue
            menu.addItem(m)
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Tinywhisper", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @objc private func pasteLast() { onPasteLast() }

    /// The microphone in use, with the kind of device as its icon, and the choices in a submenu.
    private func microphoneItem(_ config: Config) -> NSMenuItem {
        let devices = InputDevice.all()
        let current = InputDevice.resolve(config.microphone, among: devices)
        let item = NSMenuItem(title: current?.name ?? "No Microphone", action: nil, keyEquivalent: "")
        item.image = Self.symbol(current?.symbol ?? "mic.slash")
        let menu = NSMenu()
        let auto = NSMenuItem(title: "Automatic", action: #selector(selectMicrophone(_:)), keyEquivalent: "")
        auto.subtitle = "The system’s input, but the Mac’s own microphone in place of Bluetooth headphones"
        auto.image = Self.symbol("wand.and.sparkles")
        auto.state = config.microphone == nil ? .on : .off
        auto.target = self
        menu.addItem(auto)
        menu.addItem(.separator())
        for d in devices {
            let m = NSMenuItem(title: d.name, action: #selector(selectMicrophone(_:)), keyEquivalent: "")
            m.image = Self.symbol(d.symbol)
            m.representedObject = d.uid
            m.state = d.uid == config.microphone ? .on : .off
            if config.microphone == nil, d == current { m.subtitle = "In use" }
            m.target = self
            menu.addItem(m)
        }
        item.submenu = menu
        return item
    }

    /// The active mode, with the others in a submenu.
    private func modeItem(_ config: Config) -> NSMenuItem {
        let item = NSMenuItem(title: config.mode.name, action: nil, keyEquivalent: "")
        item.image = Self.symbol("text.bubble")
        let menu = NSMenu()
        for mode in config.modes {
            let m = NSMenuItem(title: mode.name, action: #selector(selectMode(_:)), keyEquivalent: "")
            m.target = self
            m.representedObject = mode.id
            m.state = mode.id == config.activeMode ? .on : .off
            menu.addItem(m)
        }
        item.submenu = menu
        return item
    }

    private static func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    @objc private func toggle() { onToggle() }

    @objc private func selectMode(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { store.config.activeMode = id }
    }

    @objc private func selectMicrophone(_ sender: NSMenuItem) {
        store.config.microphone = sender.representedObject as? String
    }

    @objc private func open(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let page = Page(rawValue: raw) { onOpen(page) }
    }
}
