import SwiftUI

extension FocusTimer.Phase {
    var title: String {
        switch self {
        case .countdown: "Geri sayım"
        case .focus: "Odaklan"
        case .rest: "Mola"
        }
    }

    var icon: String { self == .rest ? "cup.and.saucer" : "timer" }
}

struct FocusTimerView: View {
    @ObservedObject var timer: FocusTimer
    @AppStorage("timerMinutes") private var minutes = 10

    var body: some View {
        ZStack {
            if timer.active { running.transition(.islandPage) } else { setup.transition(.islandPage) }
        }
        .animation(IslandMotion.page, value: timer.active)
    }

    private var setup: some View {
        VStack(spacing: 14) {
            HStack {
                IslandRoundButton(icon: "minus", label: "Süreyi azalt", size: 36) { change(-1) }
                    .disabled(minutes <= FocusTimer.minuteRange.lowerBound)
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\(minutes)").font(.system(size: 44, weight: .semibold, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText(value: Double(minutes)))
                    Text("dk").font(.system(size: 17, weight: .semibold, design: .rounded)).foregroundStyle(IslandStyle.secondary)
                }
                .accessibilityElement(children: .combine)
                Spacer()
                IslandRoundButton(icon: "plus", label: "Süreyi artır", size: 36) { change(1) }
                    .disabled(minutes >= FocusTimer.minuteRange.upperBound)
            }
            .frame(height: 44)
            HStack(spacing: 7) {
                ForEach([5, 10, 15, 30, 60], id: \.self) { preset in
                    Button { withAnimation(.snappy) { minutes = preset } } label: { Text("\(preset) dk").frame(maxWidth: .infinity) }
                        .buttonStyle(IslandButtonStyle(active: minutes == preset))
                }
            }
            HStack(spacing: 8) {
                Button { timer.start(minutes: minutes) } label: {
                    Label("Başlat", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(IslandButtonStyle(tint: .green))
                Button { timer.startPomodoro() } label: {
                    Label("Pomodoro 25/5", systemImage: "repeat").frame(maxWidth: .infinity)
                }
                .buttonStyle(IslandButtonStyle(tint: .orange))
            }
        }
    }

    private var running: some View {
        let color: Color = timer.phase == .rest ? .green : .orange
        return HStack(spacing: 22) {
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                let left = timer.remaining(at: context.date)
                let seconds = left.rounded(.up)
                IslandRing(fraction: timer.total > 0 ? left / timer.total : 0, color: color, width: 7)
                    .overlay {
                        Text(MusicView.clock(seconds))
                            .font(.system(size: seconds >= 3_600 ? 24 : 31, weight: .semibold, design: .rounded)).monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                            .animation(.snappy(duration: 0.3), value: seconds)
                    }
            }
            .frame(width: 134, height: 134)
            VStack(alignment: .leading, spacing: 4) {
                Label(timer.phase.title, systemImage: timer.phase.icon)
                    .font(.system(size: 17, weight: .semibold)).foregroundStyle(color)
                if let end = timer.endsAt {
                    Label(end.formatted(.dateTime.hour().minute()), systemImage: "bell.fill")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(IslandStyle.secondary).monospacedDigit()
                        .accessibilityLabel("Bitiş saati \(end.formatted(.dateTime.hour().minute()))")
                } else {
                    Text("Duraklatıldı").font(.system(size: 13, weight: .medium)).foregroundStyle(IslandStyle.secondary)
                }
                if timer.phase != .countdown {
                    Text("Tamamlanan odak: \(timer.completedFocus)")
                        .font(.system(size: 12)).foregroundStyle(IslandStyle.secondary)
                }
                Spacer(minLength: 0)
                HStack(spacing: 12) {
                    IslandRoundButton(icon: "xmark", label: "Bitir") { timer.stop() }
                    IslandRoundButton(icon: timer.paused ? "play.fill" : "pause.fill",
                                      label: timer.paused ? "Sürdür" : "Duraklat", tint: color) { timer.togglePause() }
                }
            }
            .padding(.vertical, 4)
            Spacer(minLength: 0)
        }
        .frame(height: 134)
    }

    private func change(_ delta: Int) {
        withAnimation(.snappy) {
            minutes = min(FocusTimer.minuteRange.upperBound, max(FocusTimer.minuteRange.lowerBound, minutes + delta))
        }
    }
}
