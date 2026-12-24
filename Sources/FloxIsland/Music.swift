import AppKit
import ImageIO

@MainActor
final class MusicControls: ObservableObject {
    enum Action: String { case toggle = "2", next = "4", previous = "5" }

    @Published private(set) var track: NowPlaying?
    @Published private(set) var cover: NSImage?
    @Published private(set) var coverColor: NSColor?
    @Published private(set) var lyrics = LyricsResult()
    @Published private(set) var loadingLyrics = false
    @Published private(set) var lyricsError: String?
    @Published private(set) var error: String?
    @Published private(set) var lyricsEnabled: Bool
    @Published private(set) var compactLyrics: Bool

    private let monitor = NowPlayingMonitor()
    private let service = LyricsService()
    private var request: Task<Void, Never>?

    init() {
        lyricsEnabled = UserDefaults.standard.bool(forKey: "lyricsEnabled")
        compactLyrics = UserDefaults.standard.object(forKey: "compactLyrics") == nil ||
            UserDefaults.standard.bool(forKey: "compactLyrics")
        monitor.onChange = { [weak self] in self?.receive($0) }
        monitor.onError = { [weak self] in self?.error = $0 }
    }

    var showsExpandedLyrics: Bool {
        lyricsEnabled && track != nil && (!lyrics.lines.isEmpty || !lyrics.plain.isEmpty)
    }

    var lyricsStatus: String? {
        guard lyricsEnabled, track != nil, !showsExpandedLyrics else { return nil }
        if loadingLyrics { return "Şarkı sözleri aranıyor…" }
        if let lyricsError { return lyricsError }
        return lyrics.instrumental ? "Enstrümantal parça" : "Şarkı sözü bulunamadı"
    }

    func start() { monitor.start() }
    func stop() { monitor.stop() }

    func receive(_ update: NowPlaying?) {
        let playing = update?.reconciled(with: track)
        let changed = track?.song != playing?.song
        if changed || track?.artwork != playing?.artwork {
            cover = playing?.artwork.flatMap(NSImage.init(data:))
            coverColor = playing?.artwork.flatMap(Self.artworkColor)
        }
        track = playing
        if changed { refreshLyrics(for: playing?.song) }
    }

    private static func artworkColor(_ data: Data) -> NSColor? {
        let side = 24
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: side
              ] as CFDictionary),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        var totals = SIMD3<Double>.zero
        var weightSum = 0.0
        for i in stride(from: 0, to: side * side * 4, by: 4) {
            let opacity = Double(pixels[i + 3]) / 255
            guard opacity > 0 else { continue }
            let rgb = SIMD3(Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2])) / (255 * opacity)
            let chroma = max(rgb.x, rgb.y, rgb.z) - min(rgb.x, rgb.y, rgb.z)
            // A bright neutral background should not drown out the artwork's colored details.
            let weight = opacity * (0.035 + chroma * chroma * 4)
            totals += rgb * weight
            weightSum += weight
        }
        guard weightSum > 0 else { return nil }
        let rgb = totals / weightSum
        let color = NSColor(srgbRed: rgb.x, green: rgb.y, blue: rgb.z, alpha: 1)
        return NSColor(hue: color.hueComponent, saturation: min(1, color.saturationComponent * 1.28),
                       brightness: min(0.88, max(0.32, color.brightnessComponent)), alpha: 1)
    }

    func setLyrics(_ enabled: Bool) {
        lyricsEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "lyricsEnabled")
        refreshLyrics(for: track?.song)
    }

    func setCompactLyrics(_ enabled: Bool) {
        compactLyrics = enabled
        UserDefaults.standard.set(enabled, forKey: "compactLyrics")
    }

    func control(_ action: Action) async { _ = await send(["send", action.rawValue]) }

    func seek(_ value: Double) async {
        guard let track, track.song.duration > 0, value.isFinite else { return }
        let position = min(max(0, value), Double(track.song.duration))
        // Move the playhead now so it does not jump back while the player catches up.
        self.track = track.moved(to: position, at: ProcessInfo.processInfo.systemUptime)
        let sent = await send(["seek", String(Int64((position * 1_000_000).rounded()))])
        if !sent, self.track?.song == track.song { self.track = track }
    }

    func openSource() {
        if let pid = track?.sourcePID, let running = NSRunningApplication(processIdentifier: pid),
           running.activationPolicy != .prohibited {
            open(running)
        } else if let bundleID = track?.sourceBundleID,
                  let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            open(running)
        }
    }

    // The island never becomes the active app, so macOS may ignore a plain activate() request.
    private func open(_ app: NSRunningApplication) {
        guard let url = app.bundleURL else { app.activate(); return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private func send(_ args: [String]) async -> Bool {
        guard track != nil, let adapter = MediaRemoteAdapter.locate() else { return false }
        do {
            try await adapter.send(args)
            error = nil
            return true
        } catch {
            self.error = "Oynatma komutu tamamlanamadı."
            return false
        }
    }

    private func refreshLyrics(for song: LyricsQuery?) {
        request?.cancel()
        lyrics = LyricsResult()
        lyricsError = nil
        loadingLyrics = false
        guard lyricsEnabled, let song, !song.artist.isEmpty else { return }
        loadingLyrics = true
        request = Task {
            do {
                let result = try await service.find(song)
                guard !Task.isCancelled else { return }
                lyrics = result
                loadingLyrics = false
            } catch {
                guard !Task.isCancelled else { return }
                lyricsError = error.localizedDescription
                loadingLyrics = false
            }
        }
    }
}
