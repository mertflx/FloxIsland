import SwiftUI

struct MusicView: View {
    @ObservedObject var music: MusicControls
    @ViewState private var scrub: Double?

    var body: some View {
        let track = music.track
        VStack(spacing: 12) {
            header(track)
            TimelineView(.animation(minimumInterval: 0.05, paused: track?.playing != true)) { _ in
                progress(track)
            }
            controls(track)
            if music.showsExpandedLyrics {
                if !music.lyrics.lines.isEmpty {
                    TimelineView(.animation(minimumInterval: 1.0 / 60, paused: track?.playing != true)) { _ in
                        SyncedLyricsRows(lines: music.lyrics.lines, time: track?.elapsed ?? 0, compact: false)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(Array(music.lyrics.plain.enumerated()), id: \.offset) { _, phrase in
                                Text(phrase).font(.system(size: 13, weight: .medium))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .scrollIndicators(.hidden)
                    .frame(height: 52)
                    .id(track?.song)
                }
            }
            if let error = music.error { IslandMessage(text: error).lineLimit(1) }
        }
        .onChange(of: music.track?.song) {
            scrub = nil
        }
    }

    private func header(_ track: NowPlaying?) -> some View {
        Button(action: music.openSource) {
            HStack(spacing: 15) {
                PlayerArtwork(image: music.cover, size: 66, radius: 12)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track?.song.title ?? "Çalan parça yok")
                        .font(.system(size: 16, weight: .medium)).lineLimit(1)
                    Text(track.map { $0.song.artist.nonempty ?? "Bilinmeyen sanatçı" } ?? "Bir parça oynat")
                        .font(.system(size: 14, weight: .light))
                        .foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                }
                Spacer(minLength: 7)
                PlayerEqualizer(playing: track?.playing == true)
                    .frame(width: 23, height: 19)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(IslandButtonStyle(bare: true))
        .help("Oynatma kaynağını aç")
    }

    private func progress(_ track: NowPlaying?) -> some View {
        let total = Double(track?.song.duration ?? 0)
        let value = scrub ?? track?.elapsed ?? 0
        return HStack(spacing: 8) {
            Text(Self.clock(value))
            GeometryReader { geometry in
                let width = max(1, geometry.size.width)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.16))
                    Capsule().fill(.white.opacity(0.58))
                        .frame(width: width * (total > 0 ? min(1, value / total) : 0))
                }
                .frame(height: 6)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if total > 0 { scrub = total * min(1, max(0, drag.location.x / width)) }
                    }
                    .onEnded { _ in
                        if let scrub { Task { await music.seek(scrub) } }
                        scrub = nil
                    })
                .accessibilityLabel("Oynatma ilerlemesi")
                .accessibilityValue(Self.clock(value))
                .accessibilityAdjustableAction { direction in
                    let step = direction == .increment ? 5.0 : -5.0
                    Task { await music.seek(value + step) }
                }
            }
            .frame(height: 14)
            Text(total > 0 ? Self.clock(total) : "--:--")
        }
        .font(.system(size: 10, weight: .semibold)).monospacedDigit()
        .foregroundStyle(.white.opacity(0.42))
    }

    private func controls(_ track: NowPlaying?) -> some View {
        ZStack {
            HStack(spacing: 25) {
                control(.previous, icon: "backward.fill", size: 22, label: "Önceki parça")
                control(.toggle, icon: track?.playing == true ? "pause.fill" : "play.fill", size: 32,
                        label: track?.playing == true ? "Duraklat" : "Oynat")
                control(.next, icon: "forward.fill", size: 22, label: "Sonraki parça")
            }
            .disabled(track == nil)
            .opacity(track == nil ? 0.42 : 1)

            HStack {
                IslandMenu(icon: "quote.bubble", title: "Şarkı sözü ayarları") {
                    Toggle("LRCLIB ile şarkı sözü ara", isOn: Binding(get: { music.lyricsEnabled }, set: music.setLyrics))
                    Toggle("Çentikte iki satır göster",
                           isOn: Binding(get: { music.compactLyrics }, set: music.setCompactLyrics))
                        .disabled(!music.lyricsEnabled)
                    if let status = music.lyricsStatus {
                        Divider()
                        Text(status)
                    }
                }
                .help("Şarkı sözü araması parça bilgilerini LRCLIB’e gönderir.")

                Spacer()
                Button(action: music.openSource) {
                    Image(systemName: "headphones").font(.system(size: 19))
                        .foregroundStyle(.white.opacity(0.5))
                        .frame(width: 26, height: 32)
                }
                .buttonStyle(IslandButtonStyle(bare: true))
                .accessibilityLabel("Oynatma kaynağını aç")
            }
        }
    }

    private func control(_ action: MusicControls.Action, icon: String, size: CGFloat, label: String) -> some View {
        Button {
            Task { await music.control(action) }
        } label: {
            Image(systemName: icon).font(.system(size: size))
                .frame(width: 42, height: 42).contentShape(Rectangle())
                .accessibilityLabel(label)
        }
        .buttonStyle(IslandButtonStyle(bare: true))
    }

    static func clock(_ seconds: Double) -> String {
        let value = Int(max(0, seconds))
        if value >= 3_600 {
            return String(format: "%d:%02d:%02d", value / 3_600, value / 60 % 60, value % 60)
        }
        return String(format: "%02d:%02d", value / 60, value % 60)
    }
}

struct PlayerArtwork: View {
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.43, weight: .medium))
                    .foregroundStyle(.white.opacity(0.48))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white.opacity(0.11))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .accessibilityHidden(true)
    }
}

struct PlayerEqualizer: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let playing: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !playing || reduceMotion)) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let width = min(2.5, size.width / 8)
                let gap = (size.width - 5 * width) / 6
                var bars = Path()
                for index in 0..<5 {
                    let phase = Double(index) * 1.08
                    let amplitude = playing && !reduceMotion ?
                        0.56 + 0.22 * sin(t * 5.3 + phase) + 0.13 * sin(t * 8.9 - phase) : 0.32
                    let height = size.height * amplitude
                    let rect = CGRect(x: gap + CGFloat(index) * (width + gap),
                                      y: (size.height - height) / 2, width: width, height: height)
                    bars.addRoundedRect(in: rect, cornerSize: CGSize(width: width / 2, height: width / 2))
                }
                context.fill(bars, with: .color(.white.opacity(playing ? 0.78 : 0.35)))
            }
        }
        .accessibilityHidden(true)
    }
}

private extension String {
    var nonempty: String? { isEmpty ? nil : self }
}

struct SyncedLyricsRows: View {
    let lines: [LyricLine]
    let time: Double
    let compact: Bool

    var body: some View {
        let index = lines.lastIndex(where: { $0.start <= time })
        let current = index.map { lines[$0] }
        let next = (index ?? -1) + 1
        VStack(alignment: .leading, spacing: compact ? 2 : 7) {
            lyricRow(current, time: time)
            lyricRow(lines.indices.contains(next) ? lines[next] : nil, time: nil)
        }
    }

    private func lyricRow(_ lyric: LyricLine?, time: Double?) -> some View {
        let rendered: AttributedString
        if let lyric {
            rendered = lyricText(lyric, time: time)
        } else {
            rendered = AttributedString(" ")
        }
        return Text(rendered)
            .font(.system(size: compact ? 12 : 16, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .frame(height: compact ? 19 : 25, alignment: .leading)
            .shadow(color: .white.opacity(lyric.map { max(0, $0.opacity(at: time) - 0.38) * 0.38 } ?? 0), radius: 4)
            .accessibilityHidden(lyric?.text.isEmpty != false)
    }

    private func lyricText(_ lyric: LyricLine, time: Double?) -> AttributedString {
        guard time != nil, !lyric.words.isEmpty else {
            var result = AttributedString(lyric.text)
            result.foregroundColor = .white.opacity(lyric.opacity(at: time))
            return result
        }
        var result = AttributedString()
        for (index, word) in lyric.words.enumerated() {
            var segment = AttributedString(word.text)
            segment.foregroundColor = .white.opacity(lyric.opacity(at: time, word: index))
            result.append(segment)
        }
        return result
    }

}
