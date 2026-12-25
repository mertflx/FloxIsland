import SwiftUI

// Command Line Tools can use the SwiftUI property wrapper without the Xcode macro.
typealias ViewState<Value> = SwiftUI.State<Value>

private struct IslandOutline: Shape {
    let hasNotch: Bool
    var shoulder: CGFloat
    var bottom: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(shoulder, bottom) }
        set { shoulder = newValue.first; bottom = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let radius = max(0, min(bottom, rect.height / 2, rect.width / 4))
        return hasNotch
            ? NotchShape(topCornerRadius: max(0, min(shoulder, rect.height / 2)), bottomCornerRadius: radius).path(in: rect)
            : DynamicIslandShape(cornerRadius: radius).path(in: rect)
    }
}

// The window never changes size. Only this shape and its contents animate inside it.
struct IslandView: View {
    @ObservedObject var state: IslandState
    @ObservedObject var history: History
    @ObservedObject var music: MusicControls
    @ObservedObject var display: DisplayControls
    @Namespace private var art
    @Namespace private var dock
    @ViewState private var dropTargeted = false

    var body: some View {
        ZStack(alignment: .top) {
            if state.expanded {
                VStack(spacing: 0) {
                    navigation.padding(.top, state.navigationTopInset)
                    ZStack(alignment: .top) {
                        content.id(state.tab).transition(.islandPage)
                    }
                    .overlay(alignment: .bottom) { expandedNotice }
                }
                .frame(width: state.expandedSize.width, height: state.expandedSize.height, alignment: .top)
                .transition(.asymmetric(
                    insertion: .scale(scale: state.tab.scrolls ? 1 : 0.9, anchor: .top).combined(with: .opacity),
                    removal: .scale(scale: 0.92, anchor: .top).combined(with: .opacity.animation(.easeOut(duration: 0.14)))
                ))
            } else {
                CompactIsland(content: state.compact, notchWidth: state.notchWidth, height: state.notchHeight, art: art,
                              music: music, timer: state.timer, downloads: state.downloads) { tab in
                    if let tab { state.select?(tab) } else { state.toggle?() }
                }
                .offset(x: state.nudge)
                .frame(width: state.compactSize.width, height: state.compactSize.height, alignment: .top)
                .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.16).delay(0.07)),
                                        removal: .opacity.animation(.easeOut(duration: 0.08))))
            }
        }
        .frame(width: state.size.width, height: state.size.height, alignment: .top)
        .background {
            ZStack {
                Color.black
                if state.expanded, state.tab == .music, let tint = music.coverColor {
                    RadialGradient(colors: [Color(nsColor: tint).opacity(0.32), .clear],
                                   center: UnitPoint(x: 0.2, y: 0.24), startRadius: 10,
                                   endRadius: max(1, state.expandedSize.width * 0.55))
                        .transition(.opacity)
                }
            }
        }
        .clipShape(outline)
        .overlay { outline.stroke(.white.opacity(state.expanded ? 0.07 : 0), lineWidth: 1).clipShape(outline).allowsHitTesting(false) }
        .contentShape(outline)
        .shadow(color: .black.opacity(state.expanded ? 0.5 : 0), radius: 16, y: 6)
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            guard state.expanded, state.shelf.accept(providers) else { return false }
            state.select?(.shelf)
            return true
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .tint(.white)
        .task(id: state.expanded && state.tab == .display) {
            if state.expanded && state.tab == .display { await display.refresh() }
        }
    }

    private var outline: IslandOutline {
        let hasNotch = state.notchWidth > 0
        return IslandOutline(hasNotch: hasNotch,
                             shoulder: state.expanded ? IslandChrome.expandedShoulder : IslandChrome.compactShoulder,
                             bottom: state.expanded ? (hasNotch ? IslandChrome.expandedBottomRadius : IslandChrome.floatingRadius)
                                 : state.compact.row.height > 0 ? 20 : hasNotch ? IslandChrome.compactBottomRadius : 16)
    }

    @ViewBuilder private var expandedNotice: some View {
        if let notice = state.compact.notice {
            NoticeRow(notice: notice).frame(width: 300, height: 34)
                .background(Color(white: 0.2), in: Capsule())
                .padding(.bottom, 8)
                .allowsHitTesting(false)
                .transition(.islandItem)
        }
    }

    private var navigation: some View {
        HStack(spacing: 0) {
            IslandDock(tabs: [.music, .overview, .usage, .timer], selection: state.tab, pill: dock, select: { state.select?($0) })
                .frame(maxWidth: .infinity, alignment: state.notchWidth > 0 ? .trailing : .center)

            if state.notchWidth > 0 {
                Button { state.toggle?() } label: {
                    Color.clear.frame(width: state.notchWidth, height: state.notchHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(IslandButtonStyle(bare: true))
                .accessibilityLabel("Flox Island’ı kapat")
            }

            IslandDock(tabs: [.notes, .clipboard, .shelf, .display], selection: state.tab, pill: dock, select: { state.select?($0) })
                .frame(maxWidth: .infinity, alignment: state.notchWidth > 0 ? .leading : .center)
        }
        .frame(height: state.notchHeight + 8)
        .padding(.horizontal, state.notchWidth > 0 ? 48 : 30)
    }

    @ViewBuilder private var content: some View {
        if state.tab == .music {
            MusicView(music: music, art: art)
                .padding(.horizontal, state.notchWidth > 0 ? 54 : 25)
                .padding(.top, 4)
                .padding(.bottom, 17)
        } else {
            VStack(alignment: .leading, spacing: 11) {
                if state.tab != .notes && state.tab != .usage {
                    HStack {
                        Text(state.tab.title)
                            .font(.system(size: 20, weight: .bold))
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
                case .shelf: ShelfView(shelf: state.shelf, targeted: dropTargeted)
                case .display: DisplayView(display: display)
                case .settings:
                    ScrollView {
                        IslandSettingsView(preferences: state.preferences, loginItem: state.loginItem, claude: state.claude)
                    }.islandScroll()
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

private struct IslandDock: View {
    let tabs: [IslandTab]
    let selection: IslandTab
    let pill: Namespace.ID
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
                        .background(.white.opacity(influence * 0.12), in: Circle())
                        .background {
                            if tab == selection {
                                Circle().fill(.white.opacity(0.2)).matchedGeometryEffect(id: "selection", in: pill)
                            }
                        }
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
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                gauge("İşlemci", icon: "cpu", fraction: stats.cpu, value: stats.cpu.map(percent) ?? "—",
                      detail: "\(ProcessInfo.processInfo.activeProcessorCount) çekirdek", color: load(stats.cpu, .blue))
                    .modifier(processDetails(for: .cpu))
                gauge("Bellek", icon: "memorychip", fraction: memory, value: memory.map(percent) ?? "—",
                      detail: stats.usedMemory.map { "\(gib($0)) / \(gib(stats.totalMemory)) GB" } ?? "—", color: load(memory, .indigo))
                    .modifier(processDetails(for: .memory))
            }
            .zIndex(1)
            HStack(spacing: 8) {
                gauge("Sıcaklık", icon: "thermometer.medium", fraction: stats.temperature.map { $0 / 110 },
                      value: stats.temperature.map { "\(Int($0.rounded()))°" } ?? "—",
                      detail: "Isıl durum: \(stats.thermalState.title.lowercased(with: Locale(identifier: "tr")))",
                      color: heat)
                gauge("Pil", icon: stats.pluggedIn ? "bolt.fill" : batteryIcon, fraction: stats.battery.map { Double($0) / 100 },
                      value: stats.battery.map { percent(Double($0) / 100) } ?? "—",
                      detail: stats.battery == nil ? "Pil yok" : stats.pluggedIn ? "Güç bağlı" : "Pilden çalışıyor",
                      color: (stats.battery ?? 100) <= 20 && !stats.pluggedIn ? .red : .green)
            }
        }
        .task(id: hoveredMetric) {
            guard let metric = hoveredMetric else { return }
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            while !Task.isCancelled {
                let sample = Task.detached(priority: .utility) { await ProcessUsage.top(metric) }
                let result = await withTaskCancellationHandler { await sample.value } onCancel: { sample.cancel() }
                guard !Task.isCancelled else { return }
                withAnimation(IslandStyle.select) { processes = result }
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

    private var memory: Double? { stats.usedMemory.map { Double($0) / Double(max(1, stats.totalMemory)) } }

    private func load(_ fraction: Double?, _ normal: Color) -> Color { (fraction ?? 0) >= 0.9 ? .red : normal }

    private var heat: Color {
        switch stats.temperature ?? 0 {
        case ..<70: .teal
        case ..<90: .orange
        default: .red
        }
    }

    private func gauge(_ title: String, icon: String, fraction: Double?, value: String, detail: String, color: Color) -> some View {
        HStack(spacing: 11) {
            IslandRing(fraction: fraction ?? 0, color: color)
                .overlay { Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(color) }
                .frame(width: 46, height: 46)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(IslandStyle.secondary)
                Text(value).font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText()).animation(.snappy, value: value)
                Text(detail).font(.system(size: 10, weight: .medium)).foregroundStyle(IslandStyle.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: 84, alignment: .leading)
        .background(IslandStyle.card, in: RoundedRectangle(cornerRadius: IslandStyle.cardRadius, style: .continuous))
        .accessibilityElement(children: .combine)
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
            .overlay(alignment: .top) {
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
                    .padding(10)
                    .frame(maxWidth: .infinity)
                    .background(Color(white: 0.17), in: RoundedRectangle(cornerRadius: IslandStyle.cardRadius, style: .continuous))
                    .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
                    .offset(y: 90)
                    .transition(.islandItem)
                    .allowsHitTesting(false)
                }
            }
    }
}

struct IslandMessage: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 12)).foregroundStyle(IslandStyle.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
