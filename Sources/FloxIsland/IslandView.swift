import SwiftUI

// Command Line Tools can use the SwiftUI property wrapper without the Xcode macro.
typealias ViewState<Value> = SwiftUI.State<Value>

struct IslandView: View {
    @ObservedObject var state: IslandState
    @ObservedObject var history: History
    @ObservedObject var music: MusicControls
    @ObservedObject var display: DisplayControls
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                if state.openness < 1 {
                    compactContent
                        .frame(width: state.compactSize.width, height: state.compactSize.height, alignment: .top)
                        .opacity(Double(max(0, 1 - state.openness * 2)))
                        .allowsHitTesting(!state.expanded && state.openness < 0.12)
                        .accessibilityHidden(state.expanded)
                }
                if state.expanded || state.openness > 0 {
                    VStack(spacing: 0) {
                        navigation.padding(.top, state.navigationTopInset)
                        ZStack(alignment: .top) {
                            content.id(state.tab).transition(.opacity)
                        }
                        .overlay(alignment: .bottom) { ExpandedNotice(notices: state.notices) }
                    }
                    .frame(width: state.expandedSize.width, height: state.expandedSize.height, alignment: .top)
                    .opacity(Double(min(1, state.openness * 1.65)))
                    .allowsHitTesting(state.expanded && state.openness > 0.45)
                    .accessibilityHidden(!state.expanded)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
            .background {
                ZStack {
                    Color.black
                    if state.tab == .music, let tint = music.coverColor, state.openness > 0 {
                        RadialGradient(colors: [Color(nsColor: tint).opacity(0.32), .clear],
                                       center: UnitPoint(x: 0.2, y: 0.24), startRadius: 10,
                                       endRadius: max(1, geometry.size.width * 0.55))
                            .opacity(Double(state.openness))
                    }
                }
            }
            .mask { outline }
            .overlay {
                if !hangs { outline.stroke(.white.opacity(0.16), lineWidth: 1).mask { outline }.allowsHitTesting(false) }
            }
            .contentShape(outline)
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                guard state.expanded, state.shelf.accept(providers) else { return false }
                state.select?(.shelf)
                return true
            }
        }
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .tint(.white)
        .task(id: state.expanded && state.tab == .display) {
            if state.expanded && state.tab == .display { await display.refresh() }
        }
    }

    private var hangs: Bool { state.openness == 0 && state.notchWidth > 0 && !state.wings }

    private var outline: AnyShape {
        let openness = state.openness
        if hangs { return AnyShape(HangingNotchShape(neckWidth: state.notchWidth, neckHeight: state.stripHeight)) }
        if state.notchWidth > 0 {
            return AnyShape(NotchShape(
                topCornerRadius: IslandMotion.interpolate(8, IslandChrome.expandedShoulder, at: openness),
                bottomCornerRadius: IslandMotion.interpolate(11, IslandChrome.expandedBottomRadius, at: openness)
            ))
        }
        return AnyShape(DynamicIslandShape(cornerRadius: IslandMotion.interpolate(16, IslandChrome.floatingRadius, at: openness)))
    }

    private var compactContent: some View {
        VStack(spacing: 0) {
            if state.notchWidth > 0 && !state.wings {
                Color.clear.frame(height: state.stripHeight)
            } else {
                compact.frame(height: state.stripHeight, alignment: .top)
            }
            CompactRows(notices: state.notices, timer: state.timer, openTimer: { state.select?(.timer) }) { lyricsRow }
        }
    }

    @ViewBuilder private var lyricsRow: some View {
        if state.miniLyricsVisible, let track = music.track {
            Button {
                state.select?(.music)
            } label: {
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
        }
    }

    private var compact: some View {
        Button { state.toggle?() } label: {
            HStack(spacing: 0) {
                if music.track != nil {
                    PlayerArtwork(image: music.cover, size: 21, radius: 5)
                        .frame(maxWidth: .infinity)
                } else {
                    Color.clear
                }
                if state.notchWidth > 0 { Color.clear.frame(width: state.notchWidth) }
                if let track = music.track {
                    PlayerEqualizer(playing: track.playing)
                        .frame(width: 21, height: 14)
                        .frame(maxWidth: .infinity)
                } else if state.notchWidth == 0 {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .padding(.trailing, 10)
                } else {
                    Color.clear
                }
            }
            .padding(.horizontal, state.notchWidth > 0 ? 12 : 9)
            .frame(height: state.notchHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(IslandButtonStyle(bare: true))
        .accessibilityLabel("Flox Island’ı aç")
    }

    private var navigation: some View {
        HStack(spacing: 0) {
            IslandDock(tabs: [.music, .overview, .usage, .timer], selection: state.tab, select: { state.select?($0) })
                .frame(maxWidth: .infinity, alignment: state.notchWidth > 0 ? .trailing : .center)

            if state.notchWidth > 0 {
                Button { state.toggle?() } label: {
                    Color.clear.frame(width: state.notchWidth, height: state.notchHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(IslandButtonStyle(bare: true))
                .accessibilityLabel("Flox Island’ı kapat")
            }

            IslandDock(tabs: [.notes, .clipboard, .shelf, .display], selection: state.tab, select: { state.select?($0) })
                .frame(maxWidth: .infinity, alignment: state.notchWidth > 0 ? .leading : .center)
        }
        .frame(height: state.notchHeight + 8)
        .padding(.horizontal, state.notchWidth > 0 ? 48 : 30)
    }

    @ViewBuilder private var content: some View {
        if state.tab == .music {
            MusicView(music: music)
                .padding(.horizontal, state.notchWidth > 0 ? 54 : 25)
                .padding(.top, 4)
                .padding(.bottom, 17)
        } else {
            VStack(alignment: .leading, spacing: 11) {
                if state.tab != .notes && state.tab != .usage {
                    HStack {
                        Text(state.tab.title)
                            .font(.system(size: 18, weight: .semibold))
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        if state.tab == .settings {
                            Button { state.select?(.notes) } label: {
                                Image(systemName: "chevron.left").accessibilityLabel("Notlara dön")
                            }
                            .buttonStyle(IslandButtonStyle())
                        }
                    }
                }
                switch state.tab {
                case .overview: OverviewView(stats: state.stats)
                case .notes:
                    NotesView(history: history, preferences: state.preferences,
                              cornerRadius: IslandChrome.noteRadius(hasNotch: state.notchWidth > 0),
                              openSettings: { state.select?(.settings) })
                case .clipboard:
                    ClipboardView(history: history, previewTargets: state.clipboardPreviewTargets) {
                        state.openClipboardPreview?($0)
                    }
                case .timer: FocusTimerView(timer: state.timer)
                case .shelf: ShelfView(shelf: state.shelf)
                case .display: DisplayView(display: display)
                case .settings:
                    ScrollView {
                        IslandSettingsView(preferences: state.preferences, loginItem: state.loginItem)
                    }.scrollIndicators(.hidden)
                case .usage: UsageView(usage: state.usage)
                case .music: EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, IslandChrome.contentInset(hasNotch: state.notchWidth > 0))
            .padding(.top, 14)
            .padding(.bottom, state.tab == .notes ? IslandChrome.noteBottomInset : 32)
        }
    }
}

private struct CompactRows<Lyrics: View>: View {
    @ObservedObject var notices: NoticeCenter
    @ObservedObject var timer: FocusTimer
    let openTimer: () -> Void
    @ViewBuilder let lyrics: () -> Lyrics

    var body: some View {
        if let notice = notices.current {
            NoticeRow(notice: notice).frame(height: IslandLayout.noticeSize.height)
        } else {
            if timer.active {
                Button(action: openTimer) {
                    TimelineView(.periodic(from: .now, by: 0.5)) { context in
                        HStack(spacing: 6) {
                            Image(systemName: timer.paused ? "pause.fill" : timer.phase.icon)
                            Text(MusicView.clock(timer.remaining(at: context.date).rounded(.up))).monospacedDigit()
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(timer.paused ? 0.5 : 0.9))
                        .frame(maxWidth: .infinity)
                    }
                    .frame(height: IslandLayout.timerRowHeight)
                }
                .buttonStyle(IslandButtonStyle(bare: true))
                .accessibilityHint("Zamanlayıcıyı açar")
            }
            lyrics()
        }
    }
}

private struct ExpandedNotice: View {
    @ObservedObject var notices: NoticeCenter

    var body: some View {
        if let notice = notices.current {
            NoticeRow(notice: notice).frame(width: 300, height: 34)
                .background(Color(white: 0.2), in: Capsule())
                .padding(.bottom, 8)
                .allowsHitTesting(false)
        }
    }
}

private struct IslandDock: View {
    let tabs: [IslandTab]
    let selection: IslandTab
    let select: (IslandTab) -> Void

    @ViewState private var pointer: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: IslandDockMotion.spacing) {
            ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                let influence = IslandDockMotion.influence(pointer: reduceMotion ? nil : pointer, index: index)
                Button { select(tab) } label: {
                    Image(systemName: tab.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(tab == selection ? 1 : 0.54 + influence * 0.36))
                        .frame(width: 25, height: 25)
                        .background(.white.opacity((tab == selection ? 0.13 : 0.045) + influence * 0.11),
                                    in: RoundedRectangle(cornerRadius: 8))
                        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.08 + influence * 0.1)) }
                        .scaleEffect(1 + 0.32 * influence)
                        .offset(y: -2 * influence)
                        .frame(width: IslandDockMotion.buttonWidth, height: 31)
                        .contentShape(Rectangle())
                }
                .buttonStyle(IslandButtonStyle(bare: true))
                .zIndex(Double(influence))
                .help(tab.title)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(tab == selection ? .isSelected : [])
            }
        }
        .onContinuousHover { phase in
            switch phase {
            case .active(let point):
                withAnimation(.interactiveSpring(response: 0.24, dampingFraction: 0.78)) { pointer = point.x }
            case .ended:
                withAnimation(.easeOut(duration: 0.22)) { pointer = nil }
            }
        }
    }
}

private struct OverviewView: View {
    let stats: StatsSnapshot
    @ViewState private var hoveredMetric: ProcessMetric?
    @ViewState private var processes: [ProcessUsage]?

    var body: some View {
        VStack(spacing: 0) {
            metric("İşlemci", icon: "cpu", value: stats.cpu.map(percent) ?? "—")
                .modifier(processDetails(for: .cpu))
                .zIndex(hoveredMetric == .cpu ? 1 : 0)
            Divider()
            metric("Bellek", icon: "memorychip", value: stats.usedMemory.map {
                "\(gib($0)) / \(gib(stats.totalMemory)) GB"
            } ?? "—")
            .modifier(processDetails(for: .memory))
            .zIndex(hoveredMetric == .memory ? 1 : 0)
            Divider()
            metric("CPU sıcaklığı", icon: "thermometer.medium",
                   value: stats.temperature.map { "\(Int($0.rounded())) °C" } ?? "—")
            Divider()
            metric("Isıl durum", icon: "flame", value: stats.thermalState.title)
            Divider()
            metric("Pil", icon: stats.pluggedIn ? "bolt.batteryblock" : batteryIcon,
                   value: stats.battery.map { percent(Double($0) / 100) } ?? "—")
        }
        .task(id: hoveredMetric) {
            guard let metric = hoveredMetric else { return }
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            while !Task.isCancelled {
                let sample = Task.detached(priority: .utility) { await ProcessUsage.top(metric) }
                let result = await withTaskCancellationHandler { await sample.value } onCancel: { sample.cancel() }
                guard !Task.isCancelled else { return }
                processes = result
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
    }

    private func processDetails(for metric: ProcessMetric) -> ProcessDetailsModifier {
        ProcessDetailsModifier(metric: metric, hoveredMetric: $hoveredMetric, processes: $processes)
    }

    private var batteryIcon: String {
        let level = Int((Double(stats.battery ?? 100) / 25).rounded()) * 25
        return "battery.\(min(100, max(0, level)))percent"
    }

    private func gib(_ bytes: UInt64) -> String {
        (Double(bytes) / 1_073_741_824).formatted(.number.precision(.fractionLength(0...1)))
    }

    private func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)))
    }

    private func metric(_ title: String, icon: String, value: String) -> some View {
        HStack {
            HStack(spacing: 8) {
                Image(systemName: icon).frame(width: 20).accessibilityHidden(true)
                Text(title)
            }
            .foregroundStyle(.white.opacity(0.62))
            Spacer()
            Text(value).fontWeight(.medium).monospacedDigit().contentTransition(.numericText())
        }
        .font(.system(size: 13))
        .padding(.vertical, 9)
    }
}

private struct ProcessDetailsModifier: ViewModifier {
    let metric: ProcessMetric
    @Binding var hoveredMetric: ProcessMetric?
    @Binding var processes: [ProcessUsage]?

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onHover { inside in
                if inside || hoveredMetric == metric {
                    processes = nil
                    hoveredMetric = inside ? metric : nil
                }
            }
            .overlay(alignment: .topTrailing) {
                if hoveredMetric == metric, let processes {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(metric.rawValue).fontWeight(.semibold)
                        if processes.isEmpty { Text("İşlem bilgisi alınamadı.").foregroundStyle(.secondary) }
                        ForEach(processes) { process in
                            HStack {
                                Text(process.name).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(metric.formatted(process.value)).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                    .font(.system(size: 11))
                    .padding(8)
                    .frame(width: 236)
                    .background(Color(white: 0.14), in: RoundedRectangle(cornerRadius: 10))
                    .offset(y: metric == .memory ? 24 : 35)
                    .allowsHitTesting(false)
                }
            }
    }
}

struct IslandMessage: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.48))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
