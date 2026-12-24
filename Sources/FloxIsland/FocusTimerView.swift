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
        if timer.active { running } else { setup }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Button { change(-1) } label: { Image(systemName: "minus").accessibilityLabel("Süreyi azalt") }
                    .disabled(minutes <= FocusTimer.minuteRange.lowerBound)
                Text("\(minutes) dk").font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit().frame(maxWidth: .infinity)
                Button { change(1) } label: { Image(systemName: "plus").accessibilityLabel("Süreyi artır") }
                    .disabled(minutes >= FocusTimer.minuteRange.upperBound)
            }
            HStack(spacing: 7) {
                ForEach([5, 10, 15, 30, 60], id: \.self) { preset in
                    Button { minutes = preset } label: { Text("\(preset) dk").frame(maxWidth: .infinity) }
                        .buttonStyle(IslandButtonStyle(active: minutes == preset))
                }
            }
            HStack(spacing: 8) {
                Button { timer.start(minutes: minutes) } label: {
                    Label("Başlat", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(IslandButtonStyle(active: true))
                Button { timer.startPomodoro() } label: {
                    Label("Pomodoro 25/5", systemImage: "repeat").frame(maxWidth: .infinity)
                }
            }
        }
        .buttonStyle(IslandButtonStyle())
    }

    private var running: some View {
        VStack(spacing: 14) {
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                let left = timer.remaining(at: context.date)
                VStack(spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Label(timer.phase.title, systemImage: timer.phase.icon)
                            .font(.system(size: 13)).foregroundStyle(.white.opacity(0.62))
                        Spacer()
                        Text(MusicView.clock(left.rounded(.up)))
                            .font(.system(size: 38, weight: .semibold, design: .rounded)).monospacedDigit()
                    }
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.14))
                            Capsule().fill(.white.opacity(0.7))
                                .frame(width: geometry.size.width * (timer.total > 0 ? left / timer.total : 0))
                        }
                    }
                    .frame(height: 6)
                }
            }
            HStack(spacing: 8) {
                Button { timer.togglePause() } label: {
                    Label(timer.paused ? "Sürdür" : "Duraklat", systemImage: timer.paused ? "play.fill" : "pause.fill")
                        .frame(maxWidth: .infinity)
                }
                Button { timer.stop() } label: {
                    Label("Bitir", systemImage: "stop.fill").frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(IslandButtonStyle())
            if timer.phase != .countdown {
                IslandMessage(text: "Tamamlanan odak: \(timer.completedFocus)")
            }
        }
    }

    private func change(_ delta: Int) {
        minutes = min(FocusTimer.minuteRange.upperBound, max(FocusTimer.minuteRange.lowerBound, minutes + delta))
    }
}
