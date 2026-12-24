import Foundation
import Yams

struct LyricWord: Decodable, Equatable {
    let text: String
    private let start_ms: Double
    private let end_ms: Double?
    var start: Double { start_ms / 1_000 }
    var end: Double? { end_ms.map { $0 / 1_000 } }
}

struct LyricLine: Equatable {
    let text: String
    let start: Double
    let end: Double?
    let words: [LyricWord]

    func opacity(at time: Double?, word index: Int? = nil) -> Double {
        guard let time else { return 0.38 }
        guard let index, words.indices.contains(index) else {
            return time >= start ? 1 : 0.38
        }
        let word = words[index]
        guard time >= word.start else { return 0.38 }
        let nextStart = words.indices.contains(index + 1) ? words[index + 1].start : nil
        let limits = [word.end, nextStart, end].compactMap { $0 }.filter { $0.isFinite && $0 > word.start }
        let finish = limits.min() ?? word.start + 0.7
        let fall = Self.ramp(time - finish, duration: 0.17)
        return 1 - 0.23 * fall
    }

    private static func ramp(_ elapsed: Double, duration: Double) -> Double {
        let fraction = min(1, max(0, elapsed / duration))
        return fraction * fraction * (3 - 2 * fraction)
    }

    static func fromWordSync(_ source: String) throws -> [Self] {
        struct Document: Decodable {
            struct Line: Decodable {
                let text: String
                let start_ms: Double?
                let end_ms: Double?
                let words: [LyricWord]?
            }
            let lines: [Line]
        }
        return try YAMLDecoder().decode(Document.self, from: source).lines.compactMap { line in
            guard let start = line.start_ms, start.isFinite else { return nil }
            return Self(text: line.text, start: start / 1_000, end: line.end_ms.map { $0 / 1_000 },
                        words: (line.words ?? []).filter { $0.start.isFinite }.sorted { $0.start < $1.start })
        }.sorted { $0.start < $1.start }
    }

    static func fromLRC(_ source: String) -> [Self] {
        let stamp = #/\[(\d{1,3}):(\d{2}(?:\.\d{1,3})?)\]/#
        let offset = source.firstMatch(of: #/\[offset:([+-]?\d+)\]/#).flatMap { Double($0.1) } ?? 0
        return source.split(whereSeparator: \.isNewline).flatMap { line -> [Self] in
            let matches = line.matches(of: stamp)
            guard let last = matches.last else { return [] }
            let content = line[last.range.upperBound...].trimmingCharacters(in: .whitespaces)
            return matches.compactMap { match in
                guard let minutes = Double(match.1), let seconds = Double(match.2) else { return nil }
                // A positive LRC offset advances the lyrics.
                return Self(text: content, start: minutes * 60 + seconds - offset / 1_000, end: nil, words: [])
            }
        }.sorted { $0.start < $1.start }
    }
}

struct LyricsQuery: Hashable, Sendable {
    let title: String
    let artist: String
    let album: String
    let duration: Int
}

struct LyricsResult {
    var lines: [LyricLine] = []
    var plain: [String] = []
    var instrumental = false
}

actor LyricsService {
    private struct Record: Decodable {
        let trackName: String
        let artistName: String
        let albumName: String?
        let duration: Double?
        let instrumental: Bool?
        let hasWordSync: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
        let lyricsfile: String?

        func lyrics() -> LyricsResult {
            let words = lyricsfile.flatMap { try? LyricLine.fromWordSync($0) } ?? []
            let lines = words.contains { !$0.words.isEmpty } ? words : LyricLine.fromLRC(syncedLyrics ?? "")
            return LyricsResult(lines: lines,
                                plain: plainLyrics?.split(whereSeparator: \.isNewline).map(String.init) ?? [],
                                instrumental: instrumental ?? false)
        }
    }

    private var cache: [LyricsQuery: LyricsResult] = [:]
    private var order: [LyricsQuery] = []
    private var nextRequest = Date.distantPast

    func find(_ song: LyricsQuery) async throws -> LyricsResult {
        if let result = cache[song] { return result }
        let wait = nextRequest.timeIntervalSinceNow
        if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
        try Task.checkCancellation()
        nextRequest = Date().addingTimeInterval(0.5)

        let items = [URLQueryItem(name: "track_name", value: song.title),
                     URLQueryItem(name: "artist_name", value: song.artist),
                     URLQueryItem(name: "album_name", value: song.album)]
        var candidates: [Record] = []
        if song.duration > 0 {
            let exactItems = items + [URLQueryItem(name: "duration", value: String(song.duration))]
            if let exact: Record = try await request(path: "/api/get", items: exactItems) {
                candidates.append(exact)
            }
        }

        if candidates.first?.hasWordSync != true {
            try await Task.sleep(for: .milliseconds(350))
            let fetched: [Record]?
            do {
                fetched = try await request(path: "/api/search", items: Array(items.prefix(2)))
            } catch {
                // The exact match is still usable when the optional word-sync search fails.
                try Task.checkCancellation()
                guard let exact = candidates.first else { throw error }
                return exact.lyrics()
            }
            let normalizedTitle = Self.normalized(song.title)
            let normalizedArtist = Self.normalized(song.artist)
            candidates += (fetched ?? []).filter {
                Self.normalized($0.trackName) == normalizedTitle &&
                Self.normalized($0.artistName) == normalizedArtist &&
                (song.duration <= 0 || $0.duration.map { abs($0 - Double(song.duration)) <= 3 } == true)
            }
        }

        let result = candidates.max { score($0, for: song) < score($1, for: song) }?.lyrics() ?? LyricsResult()
        cache[song] = result
        order.append(song)
        if order.count > 60 { cache.removeValue(forKey: order.removeFirst()) }
        return result
    }

    private func score(_ record: Record, for song: LyricsQuery) -> Double {
        let timing: Double = record.hasWordSync == true ? 24 : record.syncedLyrics == nil ? 0 : 12
        let album: Double = Self.normalized(record.albumName ?? "") == Self.normalized(song.album) ? 8 : 0
        return timing + album - (song.duration > 0 ? abs((record.duration ?? 0) - Double(song.duration)) : 0)
    }

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func request<T: Decodable>(path: String, items: [URLQueryItem]) async throws -> T? {
        try Task.checkCancellation()
        var components = URLComponents()
        components.scheme = "https"
        components.host = "lrclib.net"
        components.path = path
        components.queryItems = items
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("Flox Island/1.0 (macOS; org.floxisland.app)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { return nil }
        if http.statusCode == 404 { return nil }
        if http.statusCode == 429 || http.statusCode == 503 {
            let delay = max(Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 30, 1)
            nextRequest = max(nextRequest, Date().addingTimeInterval(delay + Double.random(in: 0...2)))
        }
        guard (200..<300).contains(http.statusCode) else {
            throw Command.Failure(message: "LRCLIB isteği tamamlanamadı (\(http.statusCode)).")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
