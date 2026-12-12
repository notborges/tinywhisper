import AppKit
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case home, transcribe, history, modes, vocabulary, models, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Home"
        case .transcribe: "Transcribe"
        case .history: "History"
        case .modes: "Modes"
        case .vocabulary: "Vocabulary"
        case .models: "Models"
        case .settings: "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .transcribe: "waveform.badge.plus"
        case .history: "clock"
        case .modes: "square.stack"
        case .vocabulary: "character.book.closed"
        case .models: "cpu"
        case .settings: "gearshape"
        }
    }
}

@Observable final class WindowState {
    var page = Page.home
    var notice: String?
    var dictation = Dictation.State.idle
    var historyRevision = 0
    var activation = 0
    let toaster = Toaster()
}

/// The main window. Its views exist only while it is open: closing it frees them.
final class MainWindow: NSObject, NSWindowDelegate {
    private let store: Store
    private let engine: Engine
    private let state = WindowState()
    private lazy var files = FileTranscription(engine: engine)
    private lazy var installer = MainActor.assumeIsolated { Installer(engine: engine) }
    private lazy var permissions = Permissions()
    private var window: NSWindow?

    init(store: Store, engine: Engine) {
        self.store = store
        self.engine = engine
    }

    func show(_ page: Page, notice: String? = nil, activate: Bool = true) {
        state.page = page
        state.notice = notice
        if window == nil {
            let inject: (AnyView) -> AnyView = { [store, state, files, installer, permissions, engine] view in
                AnyView(view.environmentObject(store).environment(state).environment(state.toaster)
                    .environmentObject(files).environment(installer).environmentObject(permissions)
                    .environment(\.engine, engine).tint(Palette.ink))
            }
            let root = inject(AnyView(RootView(inject: inject)))
            let host = NSHostingController(rootView: root)
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 660),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Tinywhisper"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isMovableByWindowBackground = true
            w.contentViewController = host
            w.setContentSize(NSSize(width: 940, height: 640))
            w.minSize = NSSize(width: 780, height: 500)
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            w.setFrameAutosaveName("main")
            window = w
        }
        MainActor.assumeIsolated { installer.refreshFiles() }
        permissions.watch()
        if activate {
            NSApp.activate()
            window?.makeKeyAndOrderFront(nil)
        } else {
            window?.orderFrontRegardless()
        }
    }

    /// Opens Transcribe and starts on a file with the active mode.
    func transcribe(_ url: URL) {
        show(.transcribe)
        files.start(url, mode: store.config.mode, config: store.config)
    }

    func setDictation(_ state: Dictation.State) {
        if window == nil {
            self.state.dictation = state
        } else {
            withMotion(Motion.smooth) { self.state.dictation = state }
        }
    }

    func windowWillClose(_ notification: Notification) {
        permissions.stopWatching()
        AppDetails.clear()
        History.shared.closeWindow()
        window?.contentViewController = nil
        window = nil
    }
}

private struct EngineKey: EnvironmentKey {
    static let defaultValue: Engine? = nil
}

extension EnvironmentValues {
    var engine: Engine? {
        get { self[EngineKey.self] }
        set { self[EngineKey.self] = newValue }
    }
}

/// The sidebar and the page. Each page gets its own hosting view, built on its first visit and hidden while another
/// shows: AppKit skips a hidden view in layout and drawing, so a switch neither rebuilds a page nor lays out the
/// others, as one SwiftUI tree of every page would. Closing the window releases them.
struct RootView: View {
    let inject: (AnyView) -> AnyView
    @Environment(WindowState.self) private var state
    @Environment(Toaster.self) private var toaster
    @State private var visited: Set<Page> = []

    var body: some View {
        HStack(spacing: 0) {
            Sidebar().frame(width: 216)
            ZStack {
                ForEach(Page.allCases) { page in
                    if visited.contains(page) || page == state.page {
                        PageHost(shown: page == state.page) { inject(AnyView(view(page))) }
                    }
                }
            }
            .onChange(of: state.page, initial: true) { _, page in
                visited.insert(page)
                NSApp.keyWindow?.makeFirstResponder(nil)
            }
            .clipShape(.rounded(Radius.lg))
            .background {
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Palette.surface)
                    .shadow(color: .black.opacity(0.05), radius: 1, y: 1)
            }
            .overlay(alignment: .bottom) {
                if let toast = toaster.current { ToastView(toast: toast).padding(.bottom, Space.x6) }
            }
            .padding([.top, .trailing, .bottom], 10)
        }
        .onReceive(NotificationCenter.default.publisher(for: History.changed)) { _ in
            state.historyRevision += 1
        }
        .background(Palette.canvas)
        .ignoresSafeArea()
    }
}

/// A page in a hosting view of its own, clipped to the panel's corners.
private struct PageHost: NSViewRepresentable {
    let shown: Bool
    let make: () -> AnyView

    func makeNSView(context: Context) -> NSHostingView<AnyView> {
        let view = NSHostingView(rootView: make())
        view.sizingOptions = []
        view.safeAreaRegions = []
        view.wantsLayer = true
        view.layer?.cornerRadius = Radius.lg
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ view: NSHostingView<AnyView>, context: Context) {
        view.isHidden = !shown
    }
}

@ViewBuilder private func view(_ page: Page) -> some View {
    switch page {
    case .home: HomeView()
    case .transcribe: TranscribeView()
    case .history: HistoryView()
    case .modes: ModesView()
    case .vocabulary: VocabularyView()
    case .models: ModelsView()
    case .settings: SettingsView()
    }
}

private struct Sidebar: View {
    @Environment(WindowState.self) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                NotchMark(width: 30, live: state.dictation == .recording)
                Text("tinywhisper").headline(17).foregroundStyle(Palette.ink)
            }
            .padding(.leading, 12)
            .padding(.top, 58)
            .padding(.bottom, 26)

            VStack(spacing: NavItem.gap) {
                ForEach(Array(Page.allCases.enumerated()), id: \.element) { i, page in
                    NavItem(page: page, selected: state.page == page) {
                        state.page = page
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                }
            }
            .background { NavSelection(index: Page.allCases.firstIndex(of: state.page) ?? 0) }
            Spacer()
            Status()
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 18)
    }
}

/// The capsule behind the selected item, a layer that Core Animation slides by itself. Animated from SwiftUI, every
/// frame of the slide would lay out the whole window.
private struct NavSelection: NSViewRepresentable {
    let index: Int

    func makeNSView(context: Context) -> SelectionView { SelectionView() }
    func updateNSView(_ view: SelectionView, context: Context) { view.move(to: index) }
}

private final class SelectionView: NSView {
    private let capsule = CALayer()
    private var index: Int?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(capsule)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        place(animated: false)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance { capsule.backgroundColor = NSColor(Palette.selection).cgColor }
    }

    func move(to new: Int) {
        guard new != index else { return }
        let animated = index != nil
        index = new
        place(animated: animated)
    }

    private func place(animated: Bool) {
        let from = capsule.presentation()?.position ?? capsule.position
        let h = NavItem.height
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        capsule.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: h)
        capsule.cornerRadius = h / 2
        capsule.position = CGPoint(x: bounds.midX, y: CGFloat(index ?? 0) * (h + NavItem.gap) + h / 2)
        CATransaction.commit()
        guard animated, !Motion.reduced, from != capsule.position else { return }
        let slide = CASpringAnimation(perceptualDuration: 0.32, bounce: 0)
        slide.keyPath = "position"
        slide.fromValue = from
        slide.toValue = capsule.position
        capsule.add(slide, forKey: "slide")
    }
}

private struct NavItem: View {
    static let height: CGFloat = 34
    static let gap: CGFloat = 2
    let page: Page
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: page.symbol).font(.system(size: 13)).frame(width: 18)
                Text(page.title).font(.system(size: 13.5, weight: selected ? .medium : .regular))
                Spacer()
            }
            .foregroundStyle(selected ? Palette.ink : Palette.ink.opacity(hover ? 1 : 0.7))
            .padding(.horizontal, 12)
            .frame(height: Self.height)
            .background {
                if hover && !selected { Capsule().fill(Palette.hover) }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(ClickStyle())
        .hovering($hover)
    }
}

/// Readiness and what a dictation would use, at the bottom of the sidebar. It follows a dictation as it happens,
/// and while setup is unfinished it leads to the steps on Home.
private struct Status: View {
    @EnvironmentObject var store: Store
    @Environment(WindowState.self) private var state
    @EnvironmentObject var permissions: Permissions
    @Environment(Installer.self) private var installer
    @State private var hover = false

    private var ready: Bool {
        !permissions.missing && installer.installed(ModelFile(rawValue: store.config.mode.model))
    }

    var body: some View {
        let mode = store.config.mode
        Button {
            guard !ready else { return }
            withAnimation(.easeOut(duration: 0.12)) { state.page = .home }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    StatusDot(color: dot, breathing: state.dictation != .idle)
                        .id(state.dictation)
                    Text(label).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Palette.ink)
                        .contentTransition(.opacity)
                    if !ready && state.dictation == .idle {
                        Image(systemName: "arrow.right").font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Palette.ink2)
                    }
                }
                Text("\(mode.name) mode, \(ModelFile(rawValue: mode.model)?.short ?? "no model")")
                    .font(Typo.callout).foregroundStyle(Palette.ink2).lineLimit(1)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hover && !ready ? Palette.hover : .clear, in: .rounded(Radius.md))
            .contentShape(Rectangle())
        }
        .buttonStyle(ClickStyle())
        .hovering($hover)
        .help(ready ? "" : "Finish setup")
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            state.activation += 1
            History.shared.checkForExternalChanges()
            permissions.watch()
            installer.refreshFiles()
        }
    }

    private var label: String {
        switch state.dictation {
        case .recording: "Listening"
        case .transcribing: "Writing"
        case .idle: ready ? "Ready" : "Finish setup"
        }
    }

    private var dot: Color {
        switch state.dictation {
        case .recording: Palette.live
        case .transcribing: Palette.ink2
        case .idle: ready ? Palette.positive : Palette.attention
        }
    }
}
