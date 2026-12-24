import Foundation

struct NowPlaying: Sendable {
    let song: LyricsQuery
    let artwork: Data?
    let sourceBundleID: String?
    let sourcePID: Int32?
    let playing: Bool
    let rate: Double
    let position: Double
    let sampledAt: TimeInterval
    let positionKnown: Bool

    var elapsed: Double {
        elapsed(at: ProcessInfo.processInfo.systemUptime)
    }

    func elapsed(at uptime: TimeInterval) -> Double {
        let time = max(0, position + (playing ? max(0, uptime - sampledAt) * rate : 0))
        return song.duration > 0 ? min(time, Double(song.duration)) : time
    }

    func reconciled(with previous: Self?) -> Self {
        guard let previous, song == previous.song, sourceBundleID == previous.sourceBundleID,
              sourcePID == previous.sourcePID else { return self }
        let projected = previous.elapsed(at: sampledAt)
        // Ignore duplicate metadata updates with no playhead and small clock jitter.
        // Larger changes, including seeks and pause/resume, use the player's new position.
        let jitter = playing == previous.playing && rate == previous.rate && abs(position - projected) < 0.2
        return moved(to: !positionKnown || jitter ? projected : position, at: sampledAt,
                     artwork: artwork ?? previous.artwork)
    }

    func moved(to position: Double, at uptime: TimeInterval) -> Self {
        moved(to: position, at: uptime, artwork: artwork)
    }

    private func moved(to position: Double, at uptime: TimeInterval, artwork: Data?) -> Self {
        Self(song: song, artwork: artwork, sourceBundleID: sourceBundleID, sourcePID: sourcePID,
             playing: playing, rate: rate, position: position, sampledAt: uptime, positionKnown: positionKnown)
    }
}

struct NowPlayingPayload: Decodable {
    let title: String?
    let artist: String?
    let album: String?
    let artworkData: String?
    let bundleIdentifier: String?
    let parentApplicationBundleIdentifier: String?
    let processIdentifier: Int32?
    let playing: Bool?
    let playbackRate: Double?
    let durationMicros: Int64?
    let elapsedTimeMicros: Int64?
    let elapsedTimeNowMicros: Int64?
    let timestampEpochMicros: Int64?

    func snapshot(now: Date = Date(), uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> NowPlaying? {
        guard let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
        let rate = playbackRate ?? (playing == true ? 1 : 0)
        guard rate.isFinite else { return nil }
        let isPlaying = playing ?? (rate > 0)
        // Some apps publish a title and artwork while idle. Paused media needs
        // timing evidence, while an active live stream may report neither value.
        guard isPlaying || (durationMicros ?? 0) > 0 || (elapsedTimeMicros ?? 0) > 0 ||
                (elapsedTimeNowMicros ?? 0) > 0 else { return nil }
        let seconds = Double(durationMicros ?? 0) / 1_000_000
        let duration = Int(max(0, min(seconds, Double(Int32.max))).rounded())
        let timestamp = timestampEpochMicros.map { Double($0) / 1_000_000 } ?? now.timeIntervalSince1970
        let age = isPlaying ? max(0, now.timeIntervalSince1970 - timestamp) : 0
        let position = elapsedTimeMicros.map { Double($0) / 1_000_000 + age * rate }
            ?? (Double(elapsedTimeNowMicros ?? 0) / 1_000_000)
        let artwork = artworkData.flatMap { $0.utf8.count <= 12_000_000 ? Data(base64Encoded: $0) : nil }
        return NowPlaying(song: LyricsQuery(title: title, artist: artist ?? "", album: album ?? "", duration: duration),
                          artwork: artwork, sourceBundleID: parentApplicationBundleIdentifier ?? bundleIdentifier,
                          sourcePID: processIdentifier, playing: isPlaying, rate: rate > 0 ? rate : 1,
                          position: position, sampledAt: uptime,
                          positionKnown: elapsedTimeMicros != nil || elapsedTimeNowMicros != nil)
    }
}

struct MediaRemoteAdapter: Sendable {
    let directory: URL
    let framework: URL
    static let perl = URL(fileURLWithPath: "/usr/bin/perl")

    static func locate() -> Self? {
        let built = Bundle.main.resourceURL.map { Self(directory: $0,
            framework: Bundle.main.bundleURL.appending(path: "Contents/Frameworks/MediaRemoteAdapter.framework")) }
        #if DEBUG
        // Only debug builds fall back to the checkout. #filePath would put the builder's home folder in a release.
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appending(path: "Vendor/MediaRemoteAdapter")
        let candidates = [built, Self(directory: checkout, framework: checkout.appending(path: "MediaRemoteAdapter.framework"))]
        #else
        let candidates = [built]
        #endif
        return candidates.compactMap { $0 }.first {
            FileManager.default.fileExists(atPath: $0.directory.appending(path: "mediaremote-adapter.pl").path) &&
            FileManager.default.fileExists(atPath: $0.framework.appending(path: "MediaRemoteAdapter").path)
        }
    }

    func arguments(_ command: [String]) -> [String] {
        [directory.appending(path: "mediaremote-adapter.pl").path, framework.path] + command
    }

    func get() async throws -> NowPlaying? {
        let result = try await Command.run(Self.perl, arguments(["get", "--now", "--micros"]), timeout: 5)
        guard !result.isEmpty, result != "null" else { return nil }
        return try JSONDecoder().decode(NowPlayingPayload.self, from: Data(result.utf8)).snapshot()
    }

    func send(_ command: [String]) async throws {
        _ = try await Command.run(Self.perl, arguments(command), timeout: 5)
    }
}

@MainActor
final class NowPlayingMonitor {
    private struct StreamMessage: Decodable {
        let type: String
        let payload: NowPlayingPayload?
    }

    private final class StreamDecoder: @unchecked Sendable {
        private let lock = NSLock()
        private var buffer = Data()

        func decode(_ data: Data) -> [StreamMessage] {
            lock.withLock {
                buffer.append(data)
                var messages: [StreamMessage] = []
                let decoder = JSONDecoder()
                while let end = buffer.firstIndex(of: 10) {
                    let line = Data(buffer[..<end])
                    buffer.removeSubrange(...end)
                    if let message = try? decoder.decode(StreamMessage.self, from: line), message.type == "data" {
                        messages.append(message)
                    }
                }
                if buffer.count > 16_000_000 { buffer.removeAll() }
                return messages
            }
        }
    }

    var onChange: ((NowPlaying?) -> Void)?
    var onError: ((String?) -> Void)?
    private let adapter = MediaRemoteAdapter.locate()
    private var process: Process?
    private var output: Pipe?
    private var generation = 0
    private var sawInitialFrame = false
    private var sawLiveUpdate = false
    private var running = false
    private var restart: Task<Void, Never>?
    private var retryDelay = 1

    func start() {
        guard !running else { return }
        running = true
        launch()
    }

    func stop() {
        running = false
        restart?.cancel()
        restart = nil
        output?.fileHandleForReading.readabilityHandler = nil
        process?.terminationHandler = nil
        if let process, process.isRunning { process.terminate() }
        process = nil
        output = nil
    }

    private func launch() {
        guard running, let adapter else {
            if running { onError?("Yerel medya adaptörü bulunamadı.") }
            return
        }
        generation += 1
        let currentGeneration = generation
        sawInitialFrame = false
        sawLiveUpdate = false
        let child = Process()
        let pipe = Pipe()
        child.executableURL = MediaRemoteAdapter.perl
        child.arguments = adapter.arguments(["stream", "--no-diff", "--debounce=35", "--micros"])
        child.standardOutput = pipe
        child.standardError = FileHandle.nullDevice

        child.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                self?.terminated(generation: currentGeneration)
            }
        }
        let decoder = StreamDecoder()
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            let snapshots = decoder.decode(data).map { $0.payload?.snapshot() }
            guard !snapshots.isEmpty else { return }
            DispatchQueue.main.async {
                self?.consume(snapshots, generation: currentGeneration)
            }
        }
        do {
            try child.run()
            process = child
            output = pipe
            onError?(nil)
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            terminated(generation: currentGeneration)
            return
        }

        // The stream starts with an empty frame on some macOS builds. Read the
        // existing session once so opening Flox Island also picks up in-flight media.
        Task { [weak self] in
            guard let snapshot = try? await adapter.get(),
                  let self, running, process != nil, generation == currentGeneration, !sawLiveUpdate else { return }
            onChange?(snapshot)
        }
    }

    private func consume(_ snapshots: [NowPlaying?], generation: Int) {
        guard running, process != nil, generation == self.generation else { return }
        for track in snapshots {
            retryDelay = 1
            if track != nil || sawInitialFrame {
                sawLiveUpdate = true
                onChange?(track)
            }
            sawInitialFrame = true
        }
    }

    private func terminated(generation: Int) {
        guard running, generation == self.generation else { return }
        output?.fileHandleForReading.readabilityHandler = nil
        process = nil
        output = nil
        onChange?(nil)
        onError?("Sistem oynatıcısına yeniden bağlanılıyor…")
        let delay = retryDelay
        retryDelay = min(30, delay * 2)
        restart?.cancel()
        restart = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            if !Task.isCancelled { self?.launch() }
        }
    }
}
