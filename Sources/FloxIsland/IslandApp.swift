import AppKit
import Combine
import QuartzCore
import SwiftUI

enum IslandTab: String, CaseIterable, Identifiable {
    case music, overview, usage, timer, notes, clipboard, shelf, display, settings
    var id: Self { self }

    var title: String {
        switch self {
        case .overview: "Sistem"
        case .music: "Müzik"
        case .notes: "Notlar"
        case .clipboard: "Pano"
        case .display: "Ekran"
        case .usage: "Kullanım"
        case .timer: "Zamanlayıcı"
        case .shelf: "Raf"
        case .settings: "Ayarlar"
        }
    }

    var icon: String {
        switch self {
        case .overview: "cpu"
        case .music: "waveform"
        case .notes: "square.and.pencil"
        case .clipboard: "list.clipboard"
        case .display: "display.2"
        case .usage: "chart.bar.fill"
        case .timer: "timer"
        case .shelf: "tray"
        case .settings: "gearshape"
        }
    }
}

@MainActor
final class IslandState: ObservableObject {
    @Published var expanded = false
    @Published var openness: CGFloat = 0
    @Published var expandedSize = CGSize(width: 375, height: 192)
    @Published var compactSize = CGSize(width: 195, height: 32)
    @Published var tab = IslandTab.music
    @Published var notchWidth: CGFloat = 0
    @Published var notchHeight: CGFloat = 32
    @Published var navigationTopInset: CGFloat = 0
    @Published var stats = StatsSnapshot()
    @Published var miniLyricsVisible = false
    @Published var wings = false
    @Published var stripHeight: CGFloat = 32

    let history: History
    let clipboardPreviewTargets = ClipboardPreviewTargets()
    let music = MusicControls()
    let display = DisplayControls()
    let preferences = IslandPreferences()
    let loginItem = LoginItem()
    let usage = UsageMonitor()
    let timer = FocusTimer()
    let notices = NoticeCenter()
    let shelf: Shelf
    var toggle: (() -> Void)?
    var select: ((IslandTab) -> Void)?
    var openClipboardPreview: ((URL) -> Void)?

    init() {
        #if DEBUG
        let directory = ProcessInfo.processInfo.environment["FLOX_TEST_HISTORY_DIR"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        } ?? History.defaultDirectory
        #else
        let directory = History.defaultDirectory
        #endif
        history = History(directory: directory)
        shelf = Shelf(directory: directory)
    }
}

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class IslandHostingView: NSHostingView<IslandView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class IslandDelegate: NSObject, NSApplicationDelegate {
    private let state = IslandState()
    private let sampler = StatsSampler()
    private let clipboardPreview = ClipboardImagePreview()
    private var panel: IslandPanel!
    private var statusItem: NSStatusItem!
    private var localEvents: Any?
    private var globalEvents: Any?
    private var timers: [Timer] = []
    private var lyricsVisibility: AnyCancellable?
    private var detailHeight: AnyCancellable?
    private var usageDetailHeight: AnyCancellable?
    private var compactSize: AnyCancellable?
    private var subscriptions: Set<AnyCancellable> = []
    private let hotKeys = HotKeys()
    private let mediaKeys = MediaKeys()
    private let audio = AudioOutput()
    private var powerWatcher = PowerWatcher()
    private var usageWatcher = UsageWatcher()
    private var idleDragCount = NSPasteboard(name: .drag).changeCount
    private var pointerDismissal = IslandPointerDismissal()
    private var trackingMenus = 0
    private var edgeMustBeExited = false
    private var displayLink: CADisplayLink?
    private var motion: Motion?
    private var didLayout = false

    private struct Motion {
        let startFrame: CGRect
        let endFrame: CGRect
        let startOpenness: CGFloat
        let endOpenness: CGFloat
        let startedAt: CFTimeInterval
        let duration: TimeInterval
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = IslandPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        // The menu bar and its icons share this level. The closed island stays inside the notch to leave them visible.
        panel.level = .mainMenu
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let root = IslandView(state: state, history: state.history, music: state.music, display: state.display)
        let host = IslandHostingView(rootView: root)
        host.sizingOptions = []
        host.safeAreaRegions = []
        panel.contentView = host

        state.toggle = { [weak self] in self?.setExpanded(!(self?.state.expanded ?? false)) }
        state.select = { [weak self] tab in self?.select(tab) }
        state.openClipboardPreview = { [weak self] url in self?.openClipboardPreview(url) }
        configureMenu()
        NSApp.mainMenu = Self.editingMenu()
        layout()
        panel.orderFrontRegardless()

        localEvents = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) {
            [weak self] event in
            guard let self, state.expanded else { return event }
            if event.type == .keyDown, handleClipboardPreviewKey(event) { return nil }
            if event.type == .keyDown, event.keyCode == 53 {
                setExpanded(false)
                return nil
            }
            if event.type == .keyDown, panel.isKeyWindow,
               let editor = panel.firstResponder as? NoteTextView, editor.handleSelectionShortcut(event) {
                return nil
            }
            if event.type != .keyDown {
                if let preview = clipboardPreview.window {
                    if event.window !== preview { clipboardPreview.dismiss() }
                    return nil
                }
                if event.window !== panel, let window = event.window, !window.isKind(of: NSPanel.self),
                          window.level.rawValue <= NSWindow.Level.normal.rawValue {
                    setExpanded(false)
                }
            }
            return event
        }
        globalEvents = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, state.expanded else { return }
            if clipboardPreview.window != nil {
                clipboardPreview.dismiss(restoreFocus: false)
                return
            }
            guard !isPresentingMenu, !panel.frame.contains(NSEvent.mouseLocation) else { return }
            setExpanded(false)
        }

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(menuBegan(_:)),
                                               name: NSMenu.didBeginTrackingNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(menuEnded(_:)),
                                               name: NSMenu.didEndTrackingNotification, object: nil)
        lyricsVisibility = Publishers.CombineLatest4(state.music.$track, state.music.$lyrics,
                                                      state.music.$lyricsEnabled, state.music.$compactLyrics)
            .map { track, lyrics, enabled, compact in
                track?.playing == true && enabled && compact && !lyrics.lines.isEmpty
            }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] visible in
                guard let self else { return }
                state.miniLyricsVisible = visible
                if !state.expanded { layout() }
            }

        detailHeight = Publishers.CombineLatest4(state.music.$lyricsEnabled, state.music.$lyrics,
                                                 state.music.$track, state.music.$error)
            .map { enabled, lyrics, track, error in
                [enabled && track != nil && (!lyrics.lines.isEmpty || !lyrics.plain.isEmpty), error != nil]
            }
            .removeDuplicates()
            .receive(on: RunLoop.main).sink { [weak self] _ in
                guard let self, state.expanded, state.tab == .music else { return }
                layout()
            }
        compactSize = state.music.$track.map { $0 != nil }.removeDuplicates()
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.layout() }
        usageDetailHeight = state.usage.$values.receive(on: RunLoop.main).sink { [weak self] _ in
            guard let self, state.expanded, state.tab == .usage else { return }
            layout()
        }
        configureLiveFeatures()
        state.music.start()
        sampleStats()
        schedule(every: 2) { [weak self] in self?.sampleStats() }
        schedule(every: 0.65) { [weak self] in self?.state.history.pollClipboard() }
        schedule(every: 1.0 / 30) { [weak self] in self?.trackPointer() }

        if let initialTab = UserDefaults.standard.string(forKey: "islandTab").flatMap(IslandTab.init(rawValue:)) {
            select(initialTab)
        } else if CommandLine.arguments.contains("--show-island") {
            setExpanded(true)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        setExpanded(true)
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        clipboardPreview.dismiss(animated: false, restoreFocus: false)
        displayLink?.invalidate()
        state.music.stop()
        state.display.stop()
        hotKeys.stop()
        mediaKeys.stop()
        timers.forEach { $0.invalidate() }
        if let localEvents { NSEvent.removeMonitor(localEvents) }
        if let globalEvents { NSEvent.removeMonitor(globalEvents) }
        NotificationCenter.default.removeObserver(self)
    }

    private func schedule(every interval: TimeInterval, action: @escaping @MainActor () -> Void) {
        let timer = Timer(timeInterval: interval, repeats: true) { _ in
            MainActor.assumeIsolated { action() }
        }
        timer.tolerance = interval * 0.15
        RunLoop.main.add(timer, forMode: .common)
        timers.append(timer)
    }

    private func sampleStats() {
        Task {
            let stats = await sampler.sample()
            state.stats = stats
            let notice = powerWatcher.update(battery: stats.battery, pluggedIn: stats.pluggedIn)
            if let notice, state.preferences.powerAlerts { state.notices.show(notice) }
        }
        // Installs the key handler as soon as the user grants Accessibility access.
        mediaKeys.setEnabled(state.preferences.replaceSystemHUD)
    }

    private func configureLiveFeatures() {
        let preferences = state.preferences
        for publisher in [state.timer.objectWillChange, state.notices.objectWillChange] {
            publisher.receive(on: RunLoop.main).sink { [weak self] _ in self?.layout() }.store(in: &subscriptions)
        }
        preferences.$sideArtwork.removeDuplicates().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.layout() }.store(in: &subscriptions)

        hotKeys.perform = { [weak self] action in
            guard let self else { return }
            switch action {
            case .panel: setExpanded(!state.expanded)
            case .clipboard:
                if state.expanded, state.tab == .clipboard { setExpanded(false) } else { select(.clipboard) }
            }
        }
        preferences.$panelHotKey.combineLatest(preferences.$clipboardHotKey).sink { [weak self] panel, clipboard in
            guard let self else { return }
            let panelReady = hotKeys.register(.panel, panel)
            let clipboardReady = hotKeys.register(.clipboard, clipboard)
            preferences.hotKeyError = panelReady && clipboardReady ? nil : "Bu kısayolu başka bir uygulama kullanıyor."
        }.store(in: &subscriptions)

        audio.onLevel = { [weak self] level, muted in
            guard let self, state.preferences.volumeHUD else { return }
            showVolume(level, muted: muted)
        }
        audio.onBluetoothDevice = { [weak self] name in
            guard let self, state.preferences.deviceAlerts else { return }
            state.notices.show(Notice(icon: name.contains("AirPods") ? "airpodspro" : "headphones", title: name, detail: "Bağlandı"))
        }
        audio.start()
        mediaKeys.handle = { [weak self] key, fine in self?.handleMediaKey(key, fine: fine) ?? false }

        state.usage.$values.sink { [weak self] values in
            guard let self, let notice = usageWatcher.update(values), state.preferences.usageAlerts else { return }
            state.notices.show(notice, seconds: 6)
        }.store(in: &subscriptions)
        schedule(every: 900) { [weak self] in
            guard let self, state.preferences.usageAlerts else { return }
            Task { await self.state.usage.refresh() }
        }
    }

    private func showVolume(_ level: Double, muted: Bool) {
        let icon = muted || level == 0 ? "speaker.slash.fill" : level < 0.34 ? "speaker.wave.1.fill"
            : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        state.notices.show(Notice(icon: icon, title: "Ses", level: muted ? 0 : level), seconds: 1.4)
    }

    // Returns false when this Mac cannot apply the change, so macOS handles the key.
    private func handleMediaKey(_ key: MediaKeys.Key, fine: Bool) -> Bool {
        let step = fine ? 1.0 / 64 : 1.0 / 16
        switch key {
        case .volumeUp, .volumeDown, .mute:
            guard audio.adjustable, let level = audio.level else { return false }
            if key == .mute { audio.setMuted(!audio.muted) }
            else { audio.setLevel(level + (key == .volumeUp ? step : -step)) }
            showVolume(audio.level ?? level, muted: audio.muted)
        case .brightnessUp, .brightnessDown:
            guard let id = DisplayDevice.connected().first(where: \.builtIn)?.id,
                  let level = PhysicalBrightness.read(on: id) else { return false }
            let target = min(1, max(0, level + (key == .brightnessUp ? step : -step)))
            guard PhysicalBrightness.set(target, on: id) else { return false }
            state.notices.show(Notice(icon: "sun.max.fill", title: "Parlaklık", level: target), seconds: 1.4)
        }
        return true
    }

    private func updateTimer() {
        guard let event = state.timer.tick() else { return }
        let notice = switch event {
        case .countdownDone: Notice(icon: "timer", title: "Süre doldu")
        case .focusDone: Notice(icon: "cup.and.saucer.fill", title: "Mola zamanı", detail: "Odak \(state.timer.completedFocus)")
        case .restDone: Notice(icon: "timer", title: "Odaklanma zamanı", detail: "\(FocusTimer.focusMinutes) dk")
        }
        state.notices.show(notice, seconds: 8)
        NSSound(named: "Glass")?.play()
    }

    private var isDraggingFile: Bool {
        let board = NSPasteboard(name: .drag)
        guard NSEvent.pressedMouseButtons & 1 != 0 else {
            idleDragCount = board.changeCount
            return false
        }
        return board.changeCount != idleDragCount && board.types?.contains(.fileURL) == true
    }

    private func configureMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "capsule.lefthalf.filled", accessibilityDescription: "Flox Island")
        let menu = NSMenu()
        menu.addItem(withTitle: "Flox Island’ı Aç / Kapat", action: #selector(toggle), keyEquivalent: "")
        for tab in IslandTab.allCases {
            let item = NSMenuItem(title: tab.title, action: #selector(openTab(_:)), keyEquivalent: "")
            item.representedObject = tab
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Flox Island’dan Çık", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for item in menu.items where item.action != #selector(NSApplication.terminate(_:)) { item.target = self }
        statusItem.menu = menu
    }

    // The menu bar never shows this accessory app's menu, but AppKit resolves ⌘C, ⌘V, ⌘X and ⌘Z through it.
    static func editingMenu() -> NSMenu {
        let edit = NSMenu(title: "Düzen")
        edit.addItem(withTitle: "Geri Al", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Yinele", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Kes", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Kopyala", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Yapıştır", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Tümünü Seç", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let item = NSMenuItem()
        item.submenu = edit
        let main = NSMenu()
        main.addItem(item)
        return main
    }

    @objc private func toggle() { setExpanded(!state.expanded) }

    @objc private func openTab(_ sender: NSMenuItem) {
        if let tab = sender.representedObject as? IslandTab { select(tab) }
    }

    @objc private func screensChanged() {
        clipboardPreview.dismiss(animated: false)
        layout(immediate: true)
        state.display.reloadDevices()
        if state.expanded, state.tab == .display { Task { await state.display.refresh() } }
    }

    private var targetScreen: NSScreen? {
        NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main
    }

    private func select(_ tab: IslandTab) {
        if state.tab != tab {
            clipboardPreview.dismiss(animated: false, restoreFocus: false)
            if state.expanded && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                withAnimation(.easeInOut(duration: 0.33)) { state.tab = tab }
            } else {
                state.tab = tab
            }
        }
        setExpanded(true)
    }

    private func setExpanded(_ expanded: Bool, byHover: Bool = false) {
        if expanded != state.expanded { pointerDismissal = IslandPointerDismissal() }
        if !expanded {
            edgeMustBeExited = true
            clipboardPreview.dismiss(animated: false, restoreFocus: false)
        }
        state.expanded = expanded
        layout()
        if expanded {
            if byHover {
                _ = pointerDismissal.update(inside: true, interacting: false, now: 0)
                panel.orderFrontRegardless()
            }
            else { panel.makeKeyAndOrderFront(nil) }
        } else {
            // Only ordering the panel out returns keyboard focus to the user's active app.
            if panel.isKeyWindow {
                panel.orderOut(nil)
                panel.orderFrontRegardless()
            }
        }
    }

    @objc private func menuBegan(_ notification: Notification) { trackingMenus += 1 }
    @objc private func menuEnded(_ notification: Notification) { trackingMenus = max(0, trackingMenus - 1) }

    private var isPresentingMenu: Bool {
        trackingMenus > 0 || panel.attachedSheet != nil || NSApp.modalWindow != nil || clipboardPreview.window != nil
    }

    private var isEditingText: Bool { panel.isKeyWindow && panel.firstResponder is NSTextView }

    private func openClipboardPreview(_ url: URL) {
        guard let source = state.clipboardPreviewTargets.screenFrame(for: url, in: panel) else { return }
        clipboardPreview.show(url, from: source, over: panel)
    }

    private func handleClipboardPreviewKey(_ event: NSEvent) -> Bool {
        let space = event.charactersIgnoringModifiers == " " &&
            event.modifierFlags.intersection([.shift, .control, .option, .command]).isEmpty
        if clipboardPreview.window != nil, space || event.keyCode == 53 {
            if !event.isARepeat { clipboardPreview.dismiss() }
            return true
        }
        guard space, !event.isARepeat, state.tab == .clipboard, panel.isKeyWindow, !isPresentingMenu,
              let url = state.clipboardPreviewTargets.file(at: NSEvent.mouseLocation, in: panel) else { return false }
        openClipboardPreview(url)
        return true
    }

    private func trackPointer() {
        updateTimer()
        let draggingFile = isDraggingFile
        guard let screen = targetScreen else { return }
        let point = NSEvent.mouseLocation
        let atEdge = NotchPointer.isAtTop(point, screen: screen.frame, notchWidth: state.notchWidth)
        if !atEdge { edgeMustBeExited = false }
        if !state.expanded {
            guard atEdge, !edgeMustBeExited else { return }
            state.tab = draggingFile ? .shelf : .music
            setExpanded(true, byHover: true)
        } else if pointerDismissal.update(inside: atEdge || panel.frame.insetBy(dx: -3, dy: -3).contains(point),
                                          interacting: isPresentingMenu || isEditingText || NSEvent.pressedMouseButtons != 0,
                                          now: ProcessInfo.processInfo.systemUptime) {
            setExpanded(false)
        }
    }

    private func layout(immediate: Bool = false) {
        guard let screen = targetScreen else { return }
        let left = screen.auxiliaryTopLeftArea?.width ?? 0
        let right = screen.auxiliaryTopRightArea?.width ?? 0
        let hasNotch = screen.safeAreaInsets.top > 0 && left > 0 && right > 0
        let physicalWidth = hasNotch ? max(0, screen.frame.width - left - right) : 0
        let baseHeight = hasNotch ? screen.safeAreaInsets.top : 32
        if state.notchWidth != physicalWidth { state.notchWidth = physicalWidth }
        if state.notchHeight != baseHeight { state.notchHeight = baseHeight }
        let baseWidth = hasNotch ? physicalWidth + 16 : 128
        let top = screen.frame.maxY - (hasNotch ? 0 : 7)
        let menuBarBottom = min(screen.visibleFrame.maxY,
                                screen.frame.maxY - max(screen.safeAreaInsets.top, NSStatusBar.system.thickness))
        let navigationTopInset = max(0, top - menuBarBottom)
        if state.navigationTopInset != navigationTopInset { state.navigationTopInset = navigationTopInset }
        let mediaAvailable = state.music.track != nil
        let wings = hasNotch && mediaAvailable && state.preferences.sideArtwork
        if state.wings != wings { state.wings = wings }
        let drop = IslandLayout.dropSize(notice: state.notices.current != nil, timer: state.timer.active,
                                         lyrics: state.miniLyricsVisible)
        let menuBarHeight = baseHeight + navigationTopInset
        let compact = IslandLayout.compactSize(notchWidth: physicalWidth, baseHeight: baseHeight, menuBarHeight: menuBarHeight,
                                               mediaAvailable: mediaAvailable, wings: wings, drop: drop)
        let stripHeight = compact.height - drop.height
        if state.stripHeight != stripHeight { state.stripHeight = stripHeight }
        func expandedPageSize() -> CGSize {
            let proposed = IslandLayout.size(baseWidth: baseWidth, baseHeight: baseHeight,
                                             hasNotch: hasNotch, tab: state.tab,
                                             expandedLyrics: state.music.showsExpandedLyrics,
                                             usageCreditRows: state.usage.creditDetailRows,
                                             musicError: state.music.error != nil)
            let height = proposed.height + navigationTopInset
            return CGSize(width: min(proposed.width, screen.frame.width - 20),
                          height: min(height, screen.frame.height - 20))
        }

        if compact != state.compactSize { state.compactSize = compact }
        if state.expanded {
            let expanded = expandedPageSize()
            if expanded != state.expandedSize { state.expandedSize = expanded }
        }
        let content = state.expanded ? state.expandedSize : compact
        let frame = CGRect(x: floor(screen.frame.midX - content.width / 2), y: top - content.height,
                           width: content.width, height: content.height)
        let endOpenness: CGFloat = state.expanded ? 1 : 0
        if immediate || !didLayout || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            didLayout = true
            stopMotion()
            panel.setFrame(frame, display: true)
            state.openness = endOpenness
            return
        }
        if motion?.endFrame == frame && motion?.endOpenness == endOpenness { return }
        if panel.frame == frame && state.openness == endOpenness { stopMotion(); return }

        let hasExpansion = state.openness != endOpenness
        motion = Motion(startFrame: panel.frame, endFrame: frame, startOpenness: state.openness,
                        endOpenness: endOpenness, startedAt: CACurrentMediaTime(),
                        duration: hasExpansion ? (state.expanded ? IslandMotion.expansionSeconds : IslandMotion.contractionSeconds)
                            : IslandMotion.pageSeconds)
        if displayLink == nil {
            let link = screen.displayLink(target: self, selector: #selector(animateFrame(_:)))
            displayLink = link
            link.add(to: .main, forMode: .common)
        }
    }

    @objc private func animateFrame(_ link: CADisplayLink) {
        guard let motion else { stopMotion(); return }
        let elapsed = (link.targetTimestamp - motion.startedAt) / motion.duration
        let progress = IslandMotion.eased(elapsed)
        if motion.startOpenness != motion.endOpenness {
            state.openness = IslandMotion.interpolate(motion.startOpenness, motion.endOpenness, at: progress)
        }
        panel.setFrame(IslandMotion.frame(from: motion.startFrame, to: motion.endFrame, at: progress), display: true)
        if elapsed >= 1 { stopMotion() }
    }

    private func stopMotion() {
        displayLink?.invalidate()
        displayLink = nil
        motion = nil
    }
}

@main
struct FloxIslandApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = IslandDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
