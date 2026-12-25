import AppKit
import ImageIO
import PDFKit
import Testing
@testable import FloxIsland

@MainActor struct ExtrasTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "flox-extras-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func headphoneLevelsComeFromTheConnectedDeviceOnly() {
        let json = """
        {"SPBluetoothDataType":[{"device_connected":[{"Kulaklık":{"device_minorType":"Headphones","device_batteryLevelLeft":"85%",
        "device_batteryLevelRight":"90%","device_batteryLevelCase":"15%"}},{"Fare":{"device_minorType":"Mouse","device_batteryLevelMain":"40%"}}],
        "device_not_connected":[{"Eski":{"device_minorType":"Headphones","device_batteryLevelLeft":"10%"}}]}]}
        """
        let parts = HeadphoneBattery.parse(Data(json.utf8), name: "Kulaklık")
        #expect(parts == [BatteryPart(title: "Sol", level: 0.85), BatteryPart(title: "Sağ", level: 0.9), BatteryPart(title: "Kutu", level: 0.15)])
        #expect(HeadphoneBattery.parse(Data(json.utf8), name: "Başka yazım") == parts)
        #expect(HeadphoneBattery.parse(Data("bozuk".utf8), name: "Kulaklık").isEmpty)
    }

    @Test func usageShowsTimeLeftUntilTheReset() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        func left(_ seconds: Double) -> String? { UsageView.timeLeft(until: now.addingTimeInterval(seconds), now: now) }
        #expect(left(59) == "1 dk")
        #expect(left(3 * 3_600 + 12 * 60) == "3 sa 12 dk")
        #expect(left(2 * 86_400 + 5 * 3_600) == "2 gün 5 sa")
        #expect(left(-1) == nil)
    }

    @Test func paceWarnsOnlyWhenTheLimitFillsBeforeItsReset() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        func window(_ used: Double, hoursLeft: Double) -> UsageWindow {
            UsageWindow(usedPercent: used, windowMinutes: 300, resetsAt: now.addingTimeInterval(hoursLeft * 3_600))
        }
        // 60% in two hours leaves 40%, which lasts 80 minutes.
        #expect(abs((window(60, hoursLeft: 3).fillsIn(at: now) ?? 0) - 4_800) < 1)
        #expect(window(30, hoursLeft: 2).fillsIn(at: now) == nil)
        #expect(window(20, hoursLeft: 4.8).fillsIn(at: now) == nil)
        #expect(window(70, hoursLeft: -1).fillsIn(at: now) == nil)

        var watcher = UsageWatcher()
        func update(_ used: Double, _ hoursLeft: Double) -> Notice? {
            watcher.update([.claude: UsageSnapshot(primary: window(used, hoursLeft: hoursLeft), secondary: nil, tertiary: nil)], now: now)
        }
        #expect(update(60, 3)?.detail == "1 sa 20 dk")
        #expect(update(65, 2.9) == nil)
        #expect(update(81, 2.5)?.detail == "%81")
        #expect(update(3, 4.9) == nil)
        #expect(update(62, 3) != nil)
    }

    @Test func songsAreAnnouncedOnceAndNotAtLaunch() {
        var announcer = TrackAnnouncer()
        func play(_ title: String, _ playing: Bool = true) -> Notice? { announcer.update(.init(title: title, artist: "Sanatçı", playing: playing)) }
        #expect(play("Bir") == nil)
        #expect(play("Bir", false) == nil)
        #expect(play("Bir") == nil)
        #expect(play("İki")?.title == "İki")
        #expect(play("İki") == nil)
        #expect(play("Üç", false) == nil)
        #expect(play("Üç")?.detail == "Sanatçı")
        let center = NoticeCenter()
        center.show(Notice(icon: "timer", title: "Süre doldu"))
        center.show(Notice(kind: .track, icon: "music.note", title: "Dört"))
        #expect(center.current?.title == "Süre doldu")
    }

    @Test func swipeStepsOncePerGestureAndIgnoresVerticalScrolling() {
        var swipe = SwipeTracker()
        #expect(swipe.move(x: -20, y: 2) == nil)
        #expect(swipe.move(x: -20, y: 2) == .next)
        #expect(swipe.move(x: -200, y: 0) == nil)
        swipe.begin()
        #expect(swipe.move(x: 40, y: 0) == .previous)
        swipe.begin()
        #expect(swipe.move(x: 30, y: 60) == nil && !swipe.horizontal)
        #expect(IslandTab.music.neighbor(.previous) == nil)
        #expect(IslandTab.timer.neighbor(.next) == .notes)
        #expect(IslandTab.settings.neighbor(.next) == nil)
    }

    @Test func downloadsReportProgressAndOnlyFinishedFiles() {
        let monitor = DownloadMonitor()
        var finished: [URL?] = []
        monitor.onFinish = { finished.append($0) }
        func progress(_ kind: Progress.FileOperationKind) -> Progress {
            let value = Progress(parent: nil, userInfo: [.fileOperationKindKey: kind, .fileURLKey: URL(fileURLWithPath: "/tmp/a.zip.crdownload")])
            value.totalUnitCount = 100
            return value
        }
        let first = progress(.downloading), second = progress(.downloading), copy = progress(.copying)
        monitor.add(copy)
        #expect(monitor.fraction == nil)
        monitor.add(first)
        first.completedUnitCount = 50
        monitor.refresh()
        #expect(monitor.fraction == 0.5)
        first.completedUnitCount = 100
        monitor.remove(first)
        monitor.add(second)
        second.cancel()
        monitor.remove(second)
        copy.completedUnitCount = 100
        monitor.remove(copy)
        #expect(monitor.fraction == nil)
        #expect(finished == [URL(fileURLWithPath: "/tmp/a.zip")])
    }

    @Test func claudeHooksKeepOtherSettingsAndCanBeRemoved() throws {
        let directory = try folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let real = directory.appending(path: "dotfiles.json"), file = directory.appending(path: "settings.json")
        try Data(#"{"theme":"dark","hooks":{"Stop":[{"hooks":[{"type":"command","command":"say bitti"}]}]}}"#.utf8).write(to: real)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: real)
        let app = "/Applications/Flox'un Adası.app/Contents/MacOS/FloxIsland"
        try ClaudeHooks.setInstalled(true, executable: app, file: file)
        try ClaudeHooks.setInstalled(true, executable: app, file: file)
        #expect(ClaudeHooks.isInstalled(in: file))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.path) == real.path)
        func load() throws -> [String: Any] { try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]) }
        let hooks = try #require(try load()["hooks"] as? [String: [[String: Any]]])
        #expect(hooks["Stop"]?.count == 2 && hooks["Notification"]?.count == 1)
        try ClaudeHooks.setInstalled(false, executable: app, file: file)
        let restored = try load()
        #expect(restored["theme"] as? String == "dark")
        #expect((restored["hooks"] as? [String: [[String: Any]]])?.mapValues(\.count) == ["Stop": 1])
        try Data("{ bozuk".utf8).write(to: real)
        #expect(throws: (any Error).self) { try ClaudeHooks.setInstalled(true, executable: app, file: file) }
        #expect(try String(contentsOf: real, encoding: .utf8) == "{ bozuk")
    }

    @Test func claudeHookCommandIsQuietAndSafeWhenTheAppIsGone() async throws {
        let output = try await Command.run(URL(fileURLWithPath: "/bin/sh"), ["-c", ClaudeHooks.command(executable: "/yok/Flox'un Adası")])
        #expect(output.isEmpty)
    }

    @Test func claudeMessagesCarryOnlyTheEventAndFolder() {
        let stop = #"{"hook_event_name":"Stop","cwd":"/Users/ornek/Projeler/Site","last_assistant_message":"gizli","background_tasks":[]}"#
        let message = ClaudeHooks.message(from: Data(stop.utf8))
        #expect(message == ["event": "done", "folder": "Site"])
        #expect(ClaudeHooks.notice(from: message)?.waiting == false)
        #expect(ClaudeHooks.message(from: Data(#"{"hook_event_name":"Stop","background_tasks":[{"id":"1"}]}"#.utf8)) == nil)
        let asking = ClaudeHooks.message(from: Data(#"{"hook_event_name":"Notification","cwd":"/a/b"}"#.utf8))
        #expect(ClaudeHooks.notice(from: asking)?.waiting == true)
    }

    @Test func shelfActionsWriteNewFilesBesideTheOriginals() async throws {
        let directory = try folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let image = directory.appending(path: "resim.png"), text = directory.appending(path: "not.txt")
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 200, pixelsHigh: 100, bitsPerSample: 8, samplesPerPixel: 4,
                                      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let original = bitmap.representation(using: .png, properties: [:])!
        try original.write(to: image)
        try Data("merhaba".utf8).write(to: text)
        #expect(!FileAction.jpeg.accepts([image, text]) && FileAction.zip.accepts([image, text]))

        let small = try #require(try await FileAction.shrink.run([image]).first)
        #expect(small.lastPathComponent == "resim küçük.png")
        #expect(NSBitmapImageRep(data: try Data(contentsOf: small))?.pixelsWide == 100)

        let jpeg = try #require(try await FileAction.jpeg.run([image]).first)
        let color = NSBitmapImageRep(data: try Data(contentsOf: jpeg))?.colorAt(x: 5, y: 5)
        #expect((color?.redComponent ?? 0) > 0.95)

        let pdf = try #require(try await FileAction.pdf.run([image, jpeg]).first)
        #expect(PDFDocument(url: pdf)?.pageCount == 2)

        let zip = try #require(try await FileAction.zip.run([image, text]).first)
        let listing = try await Command.run(URL(fileURLWithPath: "/usr/bin/unzip"), ["-Z1", zip.path])
        #expect(Set(listing.split(separator: "\n").map(String.init)).isSuperset(of: ["resim.png", "not.txt"]))
        #expect(try await FileAction.zip.run([image, text]).first?.lastPathComponent == "Arşiv 2.zip")
        #expect(try Data(contentsOf: image) == original)
    }
}
