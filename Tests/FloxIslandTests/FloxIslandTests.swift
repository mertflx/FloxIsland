import AppKit
import Testing
@testable import FloxIsland

@MainActor
struct HistoryTests {
    private func fixture(_ check: @MainActor (History, NSPasteboard, @MainActor () -> History) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let board = NSPasteboard.withUniqueName()
        let suite = "org.floxisland.test.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
            board.releaseGlobally()
        }
        func open() -> History { History(directory: directory, board: board, defaults: defaults) }
        try check(open(), board, open)
    }

    @Test func notesAutosaveAndKeepLastHundred() throws {
        try fixture { history, _, reopen in
            for index in 0...103 {
                history.setDraft("Not \(index)")
                history.newNote()
            }
            history.setDraft("Yarım kalan not")
            let reloaded = reopen()
            #expect(reloaded.draft.text == "Yarım kalan not")
            #expect(reloaded.notes.count == 100)
            #expect(reloaded.notes.first?.text == "Not 103")
            #expect(reloaded.notes.last?.text == "Not 4")
            reloaded.openNote(try #require(reloaded.notes.last))
            #expect(reopen().draft.text == "Not 4")
            #expect(reopen().notes.first?.text == "Yarım kalan not")
            #expect(reopen().notes.count == 100)
        }
    }

    @Test func selectsAndCopiesWholeNotes() throws {
        _ = NSApplication.shared
        let editor = NoteTextView(frame: .zero)
        editor.string = "İlk satır\n🎵 İkinci satır"
        for modifier: NSEvent.ModifierFlags in [.control, .command] {
            editor.setSelectedRange(NSRange(location: 0, length: 0))
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifier,
                timestamp: 0, windowNumber: 0, context: nil, characters: "a", charactersIgnoringModifiers: "a",
                isARepeat: false, keyCode: 0))
            #expect(editor.handleSelectionShortcut(event))
            #expect(editor.selectedRange() == NSRange(location: 0, length: editor.string.utf16.count))
        }
        try fixture { history, board, _ in
            history.setDraft(editor.string)
            history.newNote()
            let archived = try #require(history.notes.first)
            #expect(history.copyNote(archived))
            #expect(board.string(forType: .string) == editor.string)
            #expect(!history.copyNote(history.draft))
        }
    }

    @Test func quickLookTargetsOnlyTheTileUnderThePointerInsideTheGallery() throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(x: 100, y: 100, width: 400, height: 300),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        let root = try #require(window.contentView)
        let viewport = NSView(frame: CGRect(x: 20, y: 20, width: 200, height: 160))
        let first = NSView(frame: CGRect(x: 20, y: 100, width: 80, height: 120))
        let second = NSView(frame: CGRect(x: 120, y: 100, width: 80, height: 120))
        for view in [viewport, first, second] { root.addSubview(view) }
        let targets = ClipboardPreviewTargets()
        targets.viewport = viewport
        let left = URL(fileURLWithPath: "/tmp/left.png")
        let right = URL(fileURLWithPath: "/tmp/right.png")
        targets.register(first, for: left)
        targets.register(second, for: right)
        func file(_ x: CGFloat, _ y: CGFloat) -> URL? {
            targets.file(at: window.convertPoint(toScreen: NSPoint(x: x, y: y)), in: window)
        }
        #expect(file(45, 135) == left)
        #expect(file(145, 135) == right)
        #expect(file(110, 135) == nil)
        #expect(file(45, 205) == nil)
        let clipped = try #require(targets.screenFrame(for: left, in: window))
        #expect(clipped.size == CGSize(width: 80, height: 80))
        second.removeFromSuperview()
        #expect(file(145, 135) == nil)
    }

    @Test func enlargedClipboardImageStaysOnItsScreenAndKeepsItsAspectRatio() throws {
        let screen = CGRect(x: -1200, y: 40, width: 1200, height: 800)
        let thumbnail = CGRect(x: -380, y: 670, width: 180, height: 100)
        let frame = try #require(ClipboardImagePreview.expandedFrame(
            imageSize: CGSize(width: 1600, height: 900), thumbnail: thumbnail, visible: screen
        ))
        #expect(screen.contains(frame))
        #expect(frame.contains(CGPoint(x: thumbnail.midX, y: thumbnail.midY)))
        #expect(frame.width > thumbnail.width)
        #expect(abs(frame.width / frame.height - 1600.0 / 900) < 0.001)
    }

    @Test func clipboardKeepsTextAndImageLimitsAndRestoresBoth() throws {
        try fixture { history, board, reopen in
            @MainActor func clipboardText(_ text: String) {
                board.clearContents()
                board.setString(text, forType: .string)
                history.pollClipboard()
            }
            for index in 0...103 { clipboardText("Metin \(index)") }
            clipboardText("Metin 7")

            let pngType = NSPasteboard.PasteboardType("public.png")
            for index in 0...11 {
                let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
                let width = index + 2
                let context = try #require(CGContext(data: nil, width: width, height: 2,
                    bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.setFillColor(red: 0.5, green: 0.5, blue: 0.75, alpha: 1)
                context.fill(CGRect(x: 0, y: 0, width: width, height: 2))
                let bitmap = NSBitmapImageRep(cgImage: try #require(context.makeImage()))
                board.clearContents()
                let type = index.isMultiple(of: 2) ? NSPasteboard.PasteboardType.tiff : pngType
                let encoded: Data? = type == .tiff ? bitmap.tiffRepresentation : bitmap.representation(using: .png, properties: [:])
                let imageData = try #require(encoded)
                board.setData(imageData, forType: type)
                history.pollClipboard()
            }

            let reloaded = reopen()
            let texts = reloaded.clipboard.filter { $0.kind == .text }
            let images = reloaded.clipboard.filter { $0.kind == .image }
            #expect(texts.count == 100)
            #expect(texts.first?.text == "Metin 7")
            #expect(texts.last?.text == "Metin 4")
            #expect(images.count == 10)
            #expect(reloaded.copy(try #require(texts.first)))
            #expect(board.string(forType: .string) == "Metin 7")
            let newest = try #require(images.first)
            #expect(reloaded.copy(newest))
            #expect(board.data(forType: pngType) == reloaded.imageData(for: newest))
            #expect(board.data(forType: .tiff) != nil)
            reloaded.clearClipboard()
            #expect(reopen().clipboard.isEmpty)
            #expect(reloaded.imageData(for: newest) == nil)
        }
    }

    @Test func copiedFilesAreIgnoredEvenWithTextAndImageRepresentations() throws {
        try fixture { history, board, reopen in
            let image = NSImage(size: CGSize(width: 2, height: 2), flipped: false) { rect in
                NSColor.red.setFill()
                rect.fill()
                return true
            }
            let tiff = try #require(image.tiffRepresentation)
            let file = URL(fileURLWithPath: "/tmp/example.jpg")
            let fileTypes: [NSPasteboard.PasteboardType] = [
                .fileURL, .init("com.apple.pasteboard.promised-file-url")
            ]
            for type in fileTypes {
                let item = NSPasteboardItem()
                #expect(item.setString(file.absoluteString, forType: type))
                item.setString(file.lastPathComponent, forType: .string)
                item.setData(tiff, forType: .tiff)
                board.clearContents()
                #expect(board.writeObjects([item]))
                history.pollClipboard()
                #expect(history.clipboard.isEmpty)
            }
            #expect(reopen().clipboard.isEmpty)
            #expect(board.string(forType: .string) == file.lastPathComponent)
        }
    }

    @Test func copiedTextWinsOverItsRenderedPictureUnlessItDescribesAnImage() throws {
        try fixture { history, board, _ in
            let image = NSImage(size: CGSize(width: 2, height: 2), flipped: false) { rect in
                NSColor.red.setFill()
                rect.fill()
                return true
            }
            let tiff = try #require(image.tiffRepresentation)
            @MainActor func write(url: Bool) {
                let item = NSPasteboardItem()
                item.setString("A1\tB1", forType: .string)
                item.setData(tiff, forType: .tiff)
                if url { item.setString("https://example.com/a.png", forType: .URL) }
                board.clearContents()
                board.writeObjects([item])
                history.pollClipboard()
            }
            write(url: false)
            #expect(history.clipboard.first?.text == "A1\tB1")
            write(url: true)
            #expect(history.clipboard.first?.kind == .image)
        }
    }

    @Test func damagedClipboardHistoryDoesNotLockNotes() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let board = NSPasteboard.withUniqueName()
        defer {
            try? FileManager.default.removeItem(at: directory)
            board.releaseGlobally()
        }
        let file = directory.appending(path: "clipboard.json")
        try Data("bozuk".utf8).write(to: file)
        let history = History(directory: directory, board: board)
        #expect(history.error != nil)
        history.setDraft("Yeni not")
        #expect(History(directory: directory, board: board).draft.text == "Yeni not")
        history.clearClipboard()
        #expect(try Data(contentsOf: file) == Data("bozuk".utf8))
    }

    @Test func pinnedItemsSurviveLimitsAndClearingAndDeletedNotesComeBack() throws {
        try fixture { history, board, reopen in
            @MainActor func copyText(_ text: String) {
                board.clearContents()
                board.setString(text, forType: .string)
                history.pollClipboard()
            }
            copyText("sabit")
            history.togglePin(try #require(history.clipboard.first))
            for index in 0...104 { copyText("Metin \(index)") }
            #expect(history.clipboard.count == 101)
            copyText("sabit")
            #expect(history.clipboard.first?.pinned == true)
            history.delete(try #require(history.clipboard.first { $0.text == "Metin 50" }))
            #expect(!reopen().clipboard.contains { $0.text == "Metin 50" })
            history.clearClipboard()
            #expect(reopen().clipboard.map(\.text) == ["sabit"])

            history.setDraft("Silinecek")
            history.newNote()
            let note = try #require(history.notes.first)
            history.delete(note)
            #expect(reopen().notes.isEmpty)
            history.restoreDeletedNote()
            #expect(reopen().notes.map(\.text) == ["Silinecek"])
        }
    }

    @Test func shelfKeepsReferencesWithoutTouchingFiles() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "rapor.txt")
        try Data("x".utf8).write(to: file)
        let shelf = Shelf(directory: directory)
        shelf.add([file])
        shelf.add([file])
        #expect(shelf.items.count == 1)
        let reopened = Shelf(directory: directory)
        #expect(reopened.items.first?.url.lastPathComponent == "rapor.txt")
        reopened.clear()
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(Shelf(directory: directory).items.isEmpty)
    }

    @Test func listPreviewsSkipBlankLinesAndStayBounded() {
        #expect("\n\n  let x = 1\nprint(x)".listPreview == "let x = 1\nprint(x)")
        #expect(String(repeating: "a", count: 5_000).listPreview.count == 300)
    }

    @Test func standardEditingShortcutsReachTheNoteEditor() throws {
        _ = NSApplication.shared
        let items = try #require(IslandDelegate.editingMenu().items.first?.submenu?.items)
        #expect(items.map(\.keyEquivalent) == ["z", "Z", "x", "c", "v", "a"])
        let editor = NoteTextView(frame: .zero)
        for item in items.dropFirst(2) { #expect(editor.responds(to: try #require(item.action))) }
    }

    @Test func concealedAndPausedClipboardItemsAreIgnored() throws {
        try fixture { history, board, reopen in
            let item = NSPasteboardItem()
            item.setString("concealed", forType: .string)
            item.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
            board.clearContents()
            board.writeObjects([item])
            history.pollClipboard()
            #expect(history.clipboard.isEmpty)

            history.setCapture(false)
            board.clearContents()
            board.setString("paused", forType: .string)
            history.pollClipboard()
            #expect(reopen().clipboard.isEmpty)
            #expect(!reopen().captureEnabled)
        }
    }
}

struct IntegrationTests {
    @Test func readsWordTimingsAndLineFallback() throws {
        let timed = try LyricLine.fromWordSync("""
            version: '1.0'
            lines:
            - text: Hello world
              start_ms: 1500
              end_ms: 3800
              words:
              - text: 'Hello '
                start_ms: 1500
                end_ms: 2050
              - text: world
                start_ms: 2200
            """)
        let line = try #require(timed.first)
        #expect(line.start == 1.5)
        #expect(line.end == 3.8)
        #expect(line.words.map(\.text) == ["Hello ", "world"])
        #expect(line.words.map(\.start) == [1.5, 2.2])
        #expect(line.words.first?.end == 2.05)
        let lrc = LyricLine.fromLRC("[offset:+250]\n[00:04.50][00:08.0] Hello\n[00:11.00] ")
        #expect(lrc.map(\.start) == [4.25, 7.75, 10.75])
        #expect(lrc.map(\.text) == ["Hello", "Hello", ""])
        #expect(LyricLine.fromLRC("[offset:-250]\n[00:04.50] Hello").first?.start == 4.75)
        #expect(line.opacity(at: 1.49, word: 0) == 0.38)
        #expect(line.opacity(at: 1.5, word: 0) == 1)
        #expect(line.opacity(at: 2.05, word: 0) > line.opacity(at: 2.22, word: 0))
        #expect(line.opacity(at: 2.2, word: 1) == 1)
    }

    @Test func readsLiveStatsOnThisMac() async throws {
        let sampler = StatsSampler()
        let first = await sampler.sample()
        try await Task.sleep(for: .milliseconds(250))
        let stats = await sampler.sample()
        #expect(stats.cpu.map { (0...1).contains($0) } == true)
        #expect(stats.usedMemory.map { $0 > 0 && $0 <= stats.totalMemory } == true)
        #expect(first.totalMemory > 0)
    }

    @Test func ranksLiveProcessesByMemoryAndCPU() async {
        for metric in [ProcessMetric.memory, .cpu] {
            let result = await ProcessUsage.top(metric)
            #expect(!result.isEmpty && result.count <= 5)
            #expect(result.allSatisfy { !$0.name.isEmpty && $0.value > 0 })
            #expect(result.map(\.value) == result.map(\.value).sorted(by: >))
        }
    }

    @Test func busyProcessReportsRealCPUShare() async throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sh")
        child.arguments = ["-c", "while :; do :; done"]
        try child.run()
        defer { child.terminate() }
        try await Task.sleep(for: .milliseconds(200))
        let entry = await ProcessUsage.top(.cpu).first { $0.id == child.processIdentifier }
        #expect(try #require(entry).value > 0.3)
    }

    @Test func codexServerThatExitsEarlyThrowsInsteadOfKillingTheApp() async throws {
        let script = FileManager.default.temporaryDirectory.appending(path: "flox-\(UUID().uuidString)")
        try Data("#!/bin/sh\nread line\nexec 0<&-\necho '{\"id\":1}'\nsleep 0.5\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        defer { try? FileManager.default.removeItem(at: script) }
        await #expect(throws: (any Error).self) {
            try await CodexUsage.read(executable: script, environment: [:])
        }
    }

    @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["FLOX_TEST_LIVE_DISPLAY"] == "1"))
    func readsNativeDisplayControls() async {
        _ = NSApplication.shared
        let controls = DisplayControls()
        await controls.refresh()
        #expect(controls.error == nil)
        #expect(controls.modes.first(where: \.current) != nil)
        #expect(controls.levels.contains { $0.id == "brightness" })
        #expect(controls.levels.contains { $0.id == "softwareBrightness" })
        #expect(controls.modes.allSatisfy { !$0.title.isEmpty })
        if let automatic = controls.automaticBrightness {
            await controls.setAutomaticBrightness(automatic)
            #expect(controls.error == nil)
            #expect(controls.automaticBrightness == automatic)
        }
    }

    @MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["FLOX_TEST_VIRTUAL_DISPLAY"] == "1"))
    func createsAndClosesVirtualScreen() async throws {
        _ = NSApplication.shared
        let controls = DisplayControls()
        await controls.createVirtualScreen()
        let id = try #require(controls.virtualIDs.first, "\(controls.error ?? "Sanal ekran bulunamadı.")")
        #expect(DisplayDevice.connected().contains { $0.id == id })
        await controls.closeVirtualScreen(id)
        #expect(controls.virtualIDs.isEmpty)
        for _ in 0..<10 where DisplayDevice.connected().contains(where: { $0.id == id }) {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(!DisplayDevice.connected().contains { $0.id == id })
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["FLOX_TEST_LIVE_LYRICS"] == "1"))
    func looksUpWordSyncUsingLRCLIB() async throws {
        let song = LyricsQuery(title: "Yellow", artist: "Coldplay", album: "Parachutes", duration: 267)
        let result = try await LyricsService().find(song)
        #expect(result.lines.contains { !$0.words.isEmpty })
    }
}

struct NotchDesignTests {
    @Test func pointerActivatesOnlyWithinFourPointsOfNotchEdge() {
        let screen = CGRect(x: 700, y: -80, width: 1470, height: 956)
        #expect(NotchPointer.isAtTop(CGPoint(x: 1435, y: 876), screen: screen, notchWidth: 179))
        #expect(!NotchPointer.isAtTop(CGPoint(x: 1435, y: 864), screen: screen, notchWidth: 179))
        #expect(!NotchPointer.isAtTop(CGPoint(x: 1600, y: 876), screen: screen, notchWidth: 179))
    }

    @Test func mediaUsesDynamicNotchExpansionMeasurements() {
        let expanded = IslandLayout.size(baseWidth: 195, baseHeight: 32, hasNotch: true,
                                         tab: .music, expandedLyrics: false)
        #expect(expanded == CGSize(width: 525, height: 211))
    }

    @Test func closedIslandLeavesMenuBarIconsBesideTheNotchVisible() {
        func size(wings: Bool, drop: CGSize = .zero) -> CGSize {
            IslandLayout.compactSize(notchWidth: 179, baseHeight: 32, menuBarHeight: 33, mediaAvailable: true, wings: wings, drop: drop)
        }
        #expect(size(wings: false) == CGSize(width: 179, height: 32))
        #expect(size(wings: true).width == 265)
        let lyrics = IslandLayout.dropSize(notice: false, timer: true, lyrics: true)
        let frame = CGRect(origin: .zero, size: size(wings: false, drop: lyrics))
        #expect(frame.size == CGSize(width: 345, height: 106))
        let shape = HangingNotchShape(neckWidth: 179, neckHeight: 33).path(in: frame)
        #expect(shape.contains(CGPoint(x: frame.midX, y: 5)))
        #expect(!shape.contains(CGPoint(x: frame.midX - 95, y: 20)))
        #expect(!shape.contains(CGPoint(x: frame.midX + 95, y: 20)))
        #expect(shape.contains(CGPoint(x: frame.midX + 120, y: 70)))
        let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)
        #expect(!NotchPointer.isAtTop(CGPoint(x: 735 + 95, y: 955), screen: screen, notchWidth: 179))
    }

    @Test func mediaMetadataUsesPlaybackTimestampAndTrueSource() throws {
        let json = """
            {"title":"Test track","artist":"Test artist","album":"Test album",
             "bundleIdentifier":"helper","parentApplicationBundleIdentifier":"player","processIdentifier":401,
             "playing":true,"playbackRate":1.5,"durationMicros":200000000,
             "elapsedTimeMicros":12000000,"timestampEpochMicros":1700000000000000,
             "artworkData":"AQI="}
            """
        let raw = try JSONDecoder().decode(NowPlayingPayload.self, from: Data(json.utf8))
        let result = try #require(raw.snapshot(now: Date(timeIntervalSince1970: 1_700_000_002), uptime: 100))
        #expect(result.song.duration == 200)
        #expect(result.sourceBundleID == "player")
        #expect(result.sourcePID == 401)
        #expect(result.position == 15)
        #expect(result.artwork == Data([1, 2]))
    }

    @Test func ignoresIdleMetadataWithoutPlaybackTiming() throws {
        let json = """
            {"title":"sdf","bundleIdentifier":"jacklandrin.OnlySwitch","playing":false,"artworkData":"AQI="}
            """
        let payload = try JSONDecoder().decode(NowPlayingPayload.self, from: Data(json.utf8))
        #expect(payload.snapshot() == nil)
    }

    @Test func acceptsVideoLiveStreamsAndPausedMedia() throws {
        let samples = [
            #"{"title":"YouTube video","playing":true,"durationMicros":90000000}"#,
            #"{"title":"Twitch stream","playing":true}"#,
            #"{"title":"Paused song","playing":false,"durationMicros":120000000}"#,
            #"{"title":"Paused live stream","playing":false,"elapsedTimeMicros":5000000}"#
        ]
        for json in samples {
            let payload = try JSONDecoder().decode(NowPlayingPayload.self, from: Data(json.utf8))
            #expect(payload.snapshot() != nil, "Rejected \(json)")
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["FLOX_TEST_LIVE_MEDIA"] == "1"))
    func readsCurrentSystemMediaWithoutAutomation() async throws {
        let adapter = try #require(MediaRemoteAdapter.locate())
        let result = try await adapter.get()
        let track = try #require(result)
        #expect(!track.song.title.isEmpty)
        #expect(track.sourceBundleID != nil || track.sourcePID != nil)
    }
}

struct LiveFeatureTests {
    @MainActor @Test func timerPausesAndPomodoroAlternates() {
        let timer = FocusTimer()
        let start = Date(timeIntervalSince1970: 1_000)
        timer.start(minutes: 1, now: start)
        timer.togglePause(now: start.addingTimeInterval(20))
        #expect(timer.remaining(at: start.addingTimeInterval(500)) == 40)
        #expect(timer.tick(now: start.addingTimeInterval(500)) == nil)
        timer.togglePause(now: start.addingTimeInterval(500))
        #expect(timer.tick(now: start.addingTimeInterval(539)) == nil)
        #expect(timer.tick(now: start.addingTimeInterval(540)) == .countdownDone)
        #expect(!timer.active)

        var now = start
        timer.startPomodoro(now: now)
        var breaks: [Double] = []
        for _ in 0..<4 {
            now += timer.remaining(at: now)
            #expect(timer.tick(now: now) == .focusDone)
            breaks.append(timer.total / 60)
            now += timer.remaining(at: now)
            #expect(timer.tick(now: now) == .restDone)
        }
        #expect(breaks == [5, 5, 5, 15])
    }

    @Test func powerAlertsFireOncePerChange() {
        var watcher = PowerWatcher()
        #expect(watcher.update(battery: 60, pluggedIn: false) == nil)
        #expect(watcher.update(battery: 60, pluggedIn: true)?.title == "Şarj oluyor")
        #expect(watcher.update(battery: 61, pluggedIn: true) == nil)
        #expect(watcher.update(battery: 61, pluggedIn: false)?.title == "Pilden çalışıyor")
        #expect(watcher.update(battery: 20, pluggedIn: false)?.title == "Pil azaldı")
        #expect(watcher.update(battery: 15, pluggedIn: false) == nil)
        #expect(watcher.update(battery: 10, pluggedIn: false)?.detail == "%10")
        #expect(watcher.update(battery: 9, pluggedIn: false) == nil)
    }

    @Test func usageAlertsRearmAfterReset() {
        var watcher = UsageWatcher()
        func usage(_ percent: Double) -> [UsageProvider: UsageSnapshot] {
            let window = UsageWindow(usedPercent: percent, windowMinutes: 300, resetsAt: nil)
            return [.claude: UsageSnapshot(primary: window, secondary: nil, tertiary: nil)]
        }
        #expect(watcher.update(usage(79)) == nil)
        #expect(watcher.update(usage(81))?.detail == "%81")
        #expect(watcher.update(usage(90)) == nil)
        #expect(watcher.update(usage(2)) == nil)
        #expect(watcher.update(usage(85)) != nil)
    }

    @Test func decodesOnlyMediaKeys() {
        #expect(MediaKeys.decode(0x0000_0A00)?.key == .volumeUp)
        #expect(MediaKeys.decode(0x0007_0B00)?.down == false)
        #expect(MediaKeys.decode(0x0010_0A00) == nil)
    }

    @MainActor @Test func volumeIndicatorDoesNotHideAnAlert() {
        let center = NoticeCenter()
        center.show(Notice(icon: "timer", title: "Süre doldu"))
        center.show(Notice(icon: "speaker", title: "Ses", level: 0.5))
        #expect(center.current?.title == "Süre doldu")
    }
}

struct IslandPolishTests {
    @Test func leavingClosesQuicklyAndWaitsForMenusAndDrags() {
        var dismissal = IslandPointerDismissal()
        let steps: [(inside: Bool, interacting: Bool, time: Double, closes: Bool)] = [
            (false, false, 0, false), (true, false, 1, false), (false, false, 2, false),
            (false, true, 2.2, false), (false, false, 3, false), (false, false, 3.05, false),
            (false, false, 3.15, true)
        ]
        for step in steps {
            let closes = dismissal.update(inside: step.inside, interacting: step.interacting, now: step.time)
            #expect(closes == step.closes)
        }
        #expect(IslandMotion.contractionSeconds < IslandMotion.expansionSeconds)
    }

    @Test func lyricHighlightStartsOnCueAndClockKeepsPlayingThroughMetadataRefreshes() throws {
        let line = try #require(LyricLine.fromLRC("[00:10.00] Merhaba").first)
        #expect(line.opacity(at: 9.99) == 0.38)
        #expect(line.opacity(at: 10) == 1)
        let decoder = JSONDecoder()
        func snapshot(_ micros: String?, at uptime: Double) throws -> NowPlaying {
            let fields = micros.map { ", \"elapsedTimeMicros\": \($0)" } ?? ""
            let json = "{\"title\":\"Track\", \"playing\":true, \"playbackRate\":1\(fields)}"
            return try #require(decoder.decode(NowPlayingPayload.self, from: Data(json.utf8)).snapshot(uptime: uptime))
        }
        let start = try snapshot("10000000", at: 100)
        let missing = try snapshot(nil, at: 102).reconciled(with: start)
        let jitter = try snapshot("12090000", at: 102).reconciled(with: start)
        let seek = try snapshot("45000000", at: 102).reconciled(with: start)
        #expect(missing.elapsed(at: 103) == 13)
        #expect(jitter.position == 12)
        #expect(seek.position == 45)
        #expect(start.moved(to: 30, at: 101).elapsed(at: 103) == 32)
        #expect(MusicView.clock(200) == "03:20")
        #expect(MusicView.clock(4_520) == "1:15:20")
    }

    @Test func morphKeepsNotchAnchoredAndClosesInReverse() {
        let compact = CGRect(x: 602.5, y: 924, width: 265, height: 32)
        let expanded = CGRect(x: 547.5, y: 764, width: 375, height: 192)
        #expect(IslandMotion.eased(-1) == 0)
        #expect(IslandMotion.eased(2) == 1)
        for step in 0...10 {
            let t = Double(step) / 10
            let frame = IslandMotion.frame(from: compact, to: expanded, at: IslandMotion.eased(t))
            let reverse = IslandMotion.frame(from: expanded, to: compact, at: IslandMotion.eased(1 - t))
            #expect(abs(frame.midX - compact.midX) < 0.001)
            #expect(abs(frame.maxY - compact.maxY) < 0.001)
            #expect(abs(frame.height - reverse.height) < 0.001)
        }
        #expect(IslandMotion.pageSeconds > IslandMotion.expansionSeconds)
    }

    @Test func expandedTabsHaveDifferentSizesAndSafeInsets() {
        let sizes = IslandTab.allCases.map { tab in
            IslandLayout.size(baseWidth: 195, baseHeight: 32, hasNotch: true,
                              tab: tab, expandedLyrics: false)
        }
        #expect(Set(sizes.map(\.height)).count == IslandTab.allCases.count)
        #expect(IslandChrome.contentInset(hasNotch: true) - IslandChrome.expandedShoulder == 26)
    }

    @MainActor @Test func noteTypographyDefaultsAndPersists() throws {
        let key = "org.floxisland.test.preferences.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: key))
        defer { defaults.removePersistentDomain(forName: key) }
        let preferences = IslandPreferences(defaults: defaults)
        #expect(preferences.noteSize == 16)
        preferences.noteSize = 20
        preferences.noteFont = .serif
        preferences.noteSpacing = 4
        let restored = IslandPreferences(defaults: defaults)
        #expect(restored.noteSize == 20)
        #expect(restored.noteFont == .serif)
        #expect(restored.noteSpacing == 4)
        restored.resetNotes()
        #expect(IslandPreferences(defaults: defaults).noteSize == 16)
    }

    @Test func nativeUsageReadsQuotaWindowsAndResetCredits() throws {
        let now = Date(timeIntervalSince1970: 1_795_932_000)
        let codex = """
            {"id":2,"result":{"rateLimits":{"primary":{"usedPercent":48.5,"windowDurationMins":300,"resetsAt":1795940000}},
              "rateLimitResetCredits":{"availableCount":2,"credits":[{"id":"test1","expiresAt":1796104801},{"id":"test2","expiresAt":null}]}}}
            """
        let decoded = try CodexUsage.decodeReply(Data(codex.utf8))
        let result = try #require(decoded)
        #expect(result.primary?.fraction == 0.485)
        #expect(result.resetCredits?.availableCount == 2)
        #expect(result.resetCredits?.detailRowCount == 2)
        #expect(result.resetCredits?.missingDetailCount == 0)
        #expect(result.resetCredits?.credits?.first?.daysLeft(at: now) == 3)
        #expect(result.resetCredits?.credits?.first?.daysLeft(at: Date(timeIntervalSince1970: 1_796_104_801)) == 0)
        #expect(result.resetCredits?.credits?.last?.daysLeft(at: now) == nil)

        let claude = try ClaudeUsage.parse("""
            Current session: 21.5% used · resets Nov 29 at 7:40pm (Europe/Istanbul)
            Current week (all models): 80% used · resets Nov 29 at 11pm (Europe/Istanbul)
            Current week (Sonnet only): 34% used · resets Nov 30 at 10am (Europe/Istanbul)
            Last 24h · 825 requests
            """, now: now)
        #expect(claude.windows.map(\.title) == ["5 saat", "7 gün", "7 gün"])
        #expect(claude.secondary?.scope == nil)
        #expect(claude.tertiary?.scope == "Sonnet only")
        #expect(claude.primary?.resetsAt != nil)
        #expect(claude.resetCredits == nil)
        let claudeCredits = try ClaudeUsage.parse("Available reset credits: 3").resetCredits
        #expect(claudeCredits?.availableCount == 3)
        #expect(claudeCredits?.missingDetailCount == 3)
        #expect(claudeCredits?.detailRowCount == 1)
        #expect(UsageResetCredits(availableCount: 0, credits: []).detailRowCount == 0)
        #expect(IslandLayout.usageCreditDetailHeight(rows: 4) == IslandLayout.usageCreditDetailHeight(rows: 3))
    }

    @Test func dockMagnificationFollowsPointerAndLyricsOnlyReserveWhenPresent() {
        let center = IslandDockMotion.buttonWidth / 2 + IslandDockMotion.buttonWidth + IslandDockMotion.spacing
        let nearby = IslandDockMotion.influence(pointer: center + 10, index: 1)
        #expect(IslandDockMotion.influence(pointer: center, index: 1) == 1)
        #expect(nearby > IslandDockMotion.influence(pointer: center + 10, index: 0))
        #expect(IslandDockMotion.influence(pointer: nil, index: 1) == 0)
        let lyrics = IslandLayout.size(baseWidth: 195, baseHeight: 32, hasNotch: true,
                                        tab: .music, expandedLyrics: true)
        let noLyrics = IslandLayout.size(baseWidth: 195, baseHeight: 32, hasNotch: true,
                                          tab: .music, expandedLyrics: false)
        #expect(lyrics.height - noLyrics.height == 62)
        #expect(IslandChrome.noteRadius(hasNotch: true) + IslandChrome.noteBottomInset == IslandChrome.expandedBottomRadius)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["FLOX_TEST_LIVE_USAGE"] == "1"))
    func readsLiveClaudeAndCodexQuota() async throws {
        async let claude = UsageSource.read(.claude)
        async let codex = UsageSource.read(.codex)
        for snapshot in try await [claude, codex] {
            #expect(snapshot.windows.contains { $0.windowMinutes == 300 && $0.resetsAt != nil })
            #expect(snapshot.windows.contains { $0.windowMinutes == 10_080 && $0.resetsAt != nil })
        }
    }
}
