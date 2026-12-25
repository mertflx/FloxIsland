import SwiftUI

struct MusicView: View {
    @ObservedObject var music: MusicControls
    let art: Namespace.ID
    @ViewState private var scrub: Double?
    @ViewState private var hoveringProgress = false

    var body: some View {
        let track = music.track
        VStack(spacing: 12) {
            header(track).animation(IslandMotion.page, value: track?.song)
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
                PlayerArtwork(image: music.cover, size: 66, radius: 13, namespace: art)
                    .scaleEffect(track == nil || track?.playing == true ? 1 : 0.88)
                    .animation(IslandMotion.activity, value: track?.playing)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track?.song.title ?? "Çalan parça yok")
                        .font(.system(size: 17, weight: .semibold)).lineLimit(1)
                    Text(track.map { $0.song.artist.nonempty ?? "Bilinmeyen sanatçı" } ?? "Bir parça oynat")
                        .font(.system(size: 14))
                        .foregroundStyle(IslandStyle.secondary).lineLimit(1)
                }
                .id(track?.song)
                .transition(.islandPage)
                Spacer(minLength: 7)
                PlayerEqualizer(playing: track?.playing == true, tint: music.coverColor)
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
                    Capsule().fill(.white.opacity(scrub != nil || hoveringProgress ? 1 : 0.7))
                        .frame(width: width * (total > 0 ? min(1, value / total) : 0))
                }
                .frame(height: scrub != nil || hoveringProgress ? 10 : 6)
                .animation(IslandStyle.press, value: scrub != nil || hoveringProgress)
                .frame(maxHeight: .infinity)
                .onHover { hoveringProgress = $0 }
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
            Text(total > 0 ? "-" + Self.clock(max(0, total - value)) : "--:--")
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
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 42, height: 42).contentShape(Rectangle())
                .accessibilityLabel(label)
        }
        .buttonStyle(PlayerButtonStyle())
    }

    static func clock(_ seconds: Double) -> String {
        let value = Int(max(0, seconds))
        if value >= 3_600 {
            return String(format: "%d:%02d:%02d", value / 3_600, value / 60 % 60, value % 60)
        }
        return String(format: "%d:%02d", value / 60, value % 60)
    }
}

private struct PlayerButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Circle().fill(.white.opacity(configuration.isPressed ? 0.16 : 0)))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.84 : 1)
            .animation(IslandStyle.press, value: configuration.isPressed)
    }
}

struct PlayerArtwork: View {
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat
    // The same artwork travels between the closed island and the open player.
    let namespace: Namespace.ID

    var body: some View {
        ZStack {
            if let image {
                Color.clear.overlay { Image(nsImage: image).resizable().scaledToFill() }
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.43, weight: .medium))
                    .foregroundStyle(.white.opacity(0.48))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white.opacity(0.11))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .matchedGeometryEffect(id: "artwork", in: namespace)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct PlayerEqualizer: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let playing: Bool
    let tint: NSColor?

    var body: some View {
        // Lightened so dark covers still read on black.
        EqualizerBars(moving: playing && !reduceMotion,
                      color: (tint?.blended(withFraction: 0.35, of: .white) ?? .white).withAlphaComponent(playing ? 1 : 0.45))
            .accessibilityHidden(true)
    }
}

// Core Animation runs the bars outside the app, because they move for as long as music plays.
private struct EqualizerBars: NSViewRepresentable {
    let moving: Bool
    let color: NSColor

    func makeNSView(context: Context) -> EqualizerBarsView { EqualizerBarsView() }

    func updateNSView(_ view: EqualizerBarsView, context: Context) {
        view.update(moving: moving, color: color)
    }
}

private final class EqualizerBarsView: NSView {
    private let bars = (0..<5).map { _ in CALayer() }
    private var moving = false

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        bars.forEach { layer?.addSublayer($0) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(moving: Bool, color: NSColor) {
        bars.forEach { $0.backgroundColor = color.cgColor }
        guard moving != self.moving else { return }
        self.moving = moving
        animate()
    }

    override func layout() {
        super.layout()
        let width = min(2.5, bounds.width / 8)
        let gap = (bounds.width - 5 * width) / 6
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in bars.enumerated() {
            bar.cornerRadius = width / 2
            bar.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height * 0.32)
            bar.position = CGPoint(x: gap + width / 2 + Double(index) * (width + gap), y: bounds.midY)
        }
        CATransaction.commit()
        animate()
    }

    // The layer drops its animations whenever it leaves a window.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        animate()
    }

    private func animate() {
        guard moving, window != nil, bounds.height > 0 else {
            bars.forEach { $0.removeAllAnimations() }
            return
        }
        // Both waves complete whole turns in one loop, so it repeats without a jump.
        let steps = 72
        for (index, bar) in bars.enumerated() {
            let phase = Double(index) * 1.08
            let animation = CAKeyframeAnimation(keyPath: "bounds.size.height")
            animation.values = (0...steps).map { step in
                let turn = Double(step) / Double(steps) * 2 * .pi
                return bounds.height * (0.56 + 0.22 * sin(turn * 3 + phase) + 0.13 * sin(turn * 5 - phase))
            }
            animation.duration = 3.55
            animation.repeatCount = .infinity
            bar.add(animation, forKey: "level")
        }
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
