import SwiftUI

// What the closed island shows. A notice covers the others until it expires.
struct CompactContent: Equatable {
    var notice: Notice?
    var timer = false
    var music = false
    var download = false
    var lyrics = false

    // Space on each side of the notch.
    var wing: CGFloat {
        if let notice {
            switch notice.kind {
            case .battery: return 98
            case .level: return 78
            case .device: return notice.parts.isEmpty ? 44 : 60
            case .message: return 44
            case .track, .unlock: return 38
            case .alert: return 58
            }
        }
        if timer { return 60 }
        return music || download ? 38 : 0
    }

    var row: CGSize {
        if let notice { return notice.hasRow ? CGSize(width: 320, height: notice.parts.isEmpty ? 34 : 60) : .zero }
        return lyrics ? CGSize(width: 345, height: 47) : .zero
    }

    // A track notice keeps the cover and bars in place and only opens the row below them.
    var leadingID: String {
        if notice?.kind == .track { return "art" }
        if let notice { return "notice-\(notice.kind)" }
        return music ? "art" : download ? "download" : timer ? "timer" : "none"
    }
    var trailingID: String {
        if notice?.kind == .track { return "bars" }
        if let notice { return "notice-\(notice.kind)" }
        return timer ? "timer" : download ? "download" : music ? "bars" : "none"
    }
}

private struct SoftAppearance: ViewModifier {
    let hidden: Bool
    var scale: CGFloat = 0.6

    func body(content: Content) -> some View {
        content.blur(radius: hidden ? 8 : 0).scaleEffect(hidden ? scale : 1).opacity(hidden ? 0 : 1)
    }
}

extension AnyTransition {
    // Pages blur into each other the way system islands swap their contents.
    // They never scale: a scroll view takes the scaling for movement and stays scrolled by that distance.
    static var islandPage: AnyTransition {
        let soft = AnyTransition.modifier(active: SoftAppearance(hidden: true, scale: 1),
                                          identity: SoftAppearance(hidden: false, scale: 1))
        return .asymmetric(insertion: soft.animation(.spring(response: 0.38, dampingFraction: 0.86).delay(0.06)),
                           removal: soft.animation(.easeOut(duration: 0.12)))
    }

    static var islandItem: AnyTransition {
        let soft = AnyTransition.modifier(active: SoftAppearance(hidden: true), identity: SoftAppearance(hidden: false))
        // The old item leaves first, so two texts never sit on top of each other.
        return .asymmetric(insertion: soft.animation(.spring(response: 0.36, dampingFraction: 0.8).delay(0.08)),
                           removal: soft.animation(.easeOut(duration: 0.1)))
    }
}

struct CompactIsland: View {
    let content: CompactContent
    let notchWidth: CGFloat
    let height: CGFloat
    let art: Namespace.ID
    @ObservedObject var music: MusicControls
    @ObservedObject var timer: FocusTimer
    @ObservedObject var downloads: DownloadMonitor
    let open: (IslandTab?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button {
                if let file = content.notice?.file { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                else { open(content.notice == nil && content.timer ? .timer : nil) }
            } label: {
                HStack(spacing: 0) {
                    ZStack { leading.id(content.leadingID).transition(.islandItem) }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Color.clear.frame(width: notchWidth > 0 ? notchWidth : 24)
                    ZStack { trailing.id(content.trailingID).transition(.islandItem) }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, IslandChrome.compactShoulder)
                .frame(height: height)
                .contentShape(Rectangle())
            }
            .buttonStyle(IslandButtonStyle(bare: true))
            .accessibilityLabel(content.notice.map { [$0.title, $0.detail].joined(separator: " ") } ?? "Flox Island’ı aç")

            if let notice = content.notice, notice.hasRow {
                VStack(spacing: 4) {
                    HStack {
                        Text(notice.title).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 8)
                        if notice.kind != .alert {
                            Text(notice.detail).lineLimit(1).truncationMode(.middle).foregroundStyle(IslandStyle.secondary)
                        }
                    }
                    .frame(height: 24)
                    if !notice.parts.isEmpty {
                        HStack(spacing: 0) {
                            ForEach(notice.parts, id: \.title) { part in
                                HStack(spacing: 6) {
                                    IslandRing(fraction: part.level, color: part.level <= 0.2 ? .red : .green, width: 2.5)
                                        .frame(width: 16, height: 16)
                                    Text(part.title).foregroundStyle(IslandStyle.secondary)
                                    Text(part.level.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit()
                                }
                                .font(.system(size: 12, weight: .semibold))
                                if part != notice.parts.last { Spacer(minLength: 4) }
                            }
                        }
                        .frame(height: 22)
                        .transition(.islandItem)
                    }
                }
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 26)
                .padding(.bottom, 10)
                .id(notice.title)
                .transition(.islandItem)
                .accessibilityHidden(true)
            } else if content.notice == nil, content.lyrics, let track = music.track {
                Button { open(.music) } label: {
                    TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !track.playing)) { _ in
                        SyncedLyricsRows(lines: music.lyrics.lines, time: track.elapsed, compact: true)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .padding(.horizontal, 25)
                    .frame(height: 43)
                    .contentShape(Rectangle())
                }
                .buttonStyle(IslandButtonStyle(bare: true))
                .accessibilityHint("Müzik görünümünü açar")
                .transition(.islandItem)
            }
        }
    }

    @ViewBuilder private var leading: some View {
        if let notice = content.notice, notice.kind != .track {
            switch notice.kind {
            case .battery:
                Text(notice.title).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75)
                    .padding(.leading, 6)
            case .level:
                Image(systemName: notice.icon).font(.system(size: 14, weight: .semibold))
            case .unlock: OpeningLock()
            case .track: EmptyView()
            case .device, .alert, .message:
                BouncingIcon(name: notice.icon, color: notice.tint ?? (notice.kind == .alert ? .orange : .white))
            }
        } else if content.music || content.notice != nil {
            PlayerArtwork(image: music.cover, size: 22, radius: 6, namespace: art)
                .scaleEffect(music.track?.playing == true ? 1 : 0.86)
                .animation(IslandMotion.activity, value: music.track?.playing)
        } else if content.download {
            Image(systemName: "arrow.down").font(.system(size: 13, weight: .bold)).foregroundStyle(.blue)
        } else if content.timer {
            Image(systemName: timer.paused ? "pause.fill" : timer.phase.icon)
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(timerColor)
        } else {
            Color.clear
        }
    }

    @ViewBuilder private var trailing: some View {
        if let notice = content.notice, notice.kind != .track {
            switch notice.kind {
            case .battery:
                HStack(spacing: 5) {
                    Text(notice.detail).font(.system(size: 12, weight: .semibold)).monospacedDigit().fixedSize()
                    BatteryGlyph(level: notice.level ?? 0, charging: notice.icon.hasPrefix("bolt"))
                }
                .foregroundStyle(BatteryGlyph.color(level: notice.level ?? 0, charging: notice.icon.hasPrefix("bolt")))
            case .level: LevelBar(level: notice.level ?? 0).frame(width: 54, height: 5)
            case .unlock: ConnectedRing()
            case .track: EmptyView()
            case .device:
                if let lowest = notice.parts.filter({ $0.title != "Kutu" }).map(\.level).min() {
                    Text(lowest.formatted(.percent.precision(.fractionLength(0))))
                        .font(.system(size: 12, weight: .semibold)).monospacedDigit().fixedSize()
                        .foregroundStyle(lowest <= 0.2 ? .red : .green)
                } else {
                    ConnectedRing()
                }
            case .message:
                if notice.waiting { BouncingIcon(name: "hand.raised.fill", color: .orange) } else { ConnectedRing() }
            case .alert: Text(notice.detail).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(.orange).lineLimit(1).minimumScaleFactor(0.7)
            }
        } else if content.timer, content.notice == nil {
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                Text(MusicView.clock(timer.remaining(at: context.date).rounded(.up)))
                    .font(.system(size: 12, weight: .semibold)).monospacedDigit().fixedSize()
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy(duration: 0.25), value: Int(timer.remaining(at: context.date).rounded(.up)))
                    .foregroundStyle(timerColor)
            }
        } else if content.download, content.notice == nil {
            IslandRing(fraction: max(0.04, downloads.fraction ?? 1), color: .blue, width: 3).frame(width: 19, height: 19)
                .accessibilityLabel("İndirme")
                .accessibilityValue((downloads.fraction ?? 1).formatted(.percent.precision(.fractionLength(0))))
        } else if content.music || content.notice != nil {
            PlayerEqualizer(playing: music.track?.playing == true, tint: music.coverColor)
                .frame(width: 20, height: 15)
        } else if notchWidth == 0 {
            Image(systemName: "chevron.down").font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
        } else {
            Color.clear
        }
    }

    private var timerColor: Color {
        (timer.phase == .rest ? Color.green : .orange).opacity(timer.paused ? 0.5 : 1)
    }
}

private struct OpeningLock: View {
    @ViewState private var open = false

    var body: some View {
        Image(systemName: open ? "lock.open.fill" : "lock.fill")
            .font(.system(size: 15, weight: .semibold))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 24)
            .task {
                try? await Task.sleep(for: .milliseconds(420))
                withAnimation(IslandMotion.activity) { open = true }
            }
    }
}

private struct BouncingIcon: View {
    let name: String
    let color: Color
    @ViewState private var landed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: name).font(.system(size: 15, weight: .semibold)).foregroundStyle(color)
            .scaleEffect(landed || reduceMotion ? 1 : 0.5)
            .onAppear {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.48).delay(0.12)) { landed = true }
            }
    }
}

struct LevelBar: View {
    let level: Double

    var body: some View {
        GeometryReader { geometry in
            Capsule().fill(.white.opacity(0.22))
                .overlay(alignment: .leading) {
                    Capsule().fill(.white).frame(width: geometry.size.width * min(1, max(0, level)))
                }
                .clipShape(Capsule())
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: level)
    }
}

// Fills from empty to the real level when the charger is connected.
struct BatteryGlyph: View {
    let level: Double
    let charging: Bool
    @ViewState private var shown: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func color(level: Double, charging: Bool) -> Color {
        charging ? .green : level <= 0.2 ? .red : .white
    }

    var body: some View {
        HStack(spacing: 1.5) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(.white.opacity(0.42), lineWidth: 1)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(Self.color(level: level, charging: charging))
                        .frame(width: max(2, 21 * min(1, shown)))
                        .padding(2)
                }
                .overlay {
                    if charging {
                        Image(systemName: "bolt.fill").font(.system(size: 8, weight: .black)).foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.7), radius: 1)
                    }
                }
                .frame(width: 25, height: 13)
            Capsule().fill(.white.opacity(0.42)).frame(width: 1.5, height: 4.5)
        }
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(response: 0.9, dampingFraction: 0.86).delay(0.22)) { shown = level }
        }
        .onChange(of: level) { withAnimation { shown = level } }
    }
}

private struct ConnectedRing: View {
    @ViewState private var complete = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.16), lineWidth: 2.5)
            Circle().trim(from: 0, to: complete ? 1 : 0)
                .stroke(.green, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: "checkmark").font(.system(size: 8, weight: .black)).foregroundStyle(.green)
                .scaleEffect(complete ? 1 : 0.2).opacity(complete ? 1 : 0)
        }
        .frame(width: 18, height: 18)
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(response: 0.7, dampingFraction: 0.8).delay(0.25)) { complete = true }
        }
    }
}
