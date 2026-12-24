import Foundation

@MainActor
final class FocusTimer: ObservableObject {
    enum Phase: Equatable { case countdown, focus, rest }
    enum Event: Equatable { case countdownDone, focusDone, restDone }

    static let minuteRange = 1...180
    static let focusMinutes = 25
    static let restMinutes = 5
    static let longRestMinutes = 15

    @Published private(set) var phase = Phase.countdown
    @Published private(set) var endsAt: Date?
    @Published private(set) var pausedRemaining: TimeInterval?
    @Published private(set) var total: TimeInterval = 0
    @Published private(set) var completedFocus = 0

    var active: Bool { endsAt != nil || pausedRemaining != nil }
    var paused: Bool { pausedRemaining != nil }

    func remaining(at now: Date = .now) -> TimeInterval {
        max(0, pausedRemaining ?? endsAt?.timeIntervalSince(now) ?? 0)
    }

    func start(minutes: Int, now: Date = .now) {
        begin(.countdown, minutes: min(Self.minuteRange.upperBound, max(Self.minuteRange.lowerBound, minutes)), now: now)
    }

    func startPomodoro(now: Date = .now) {
        completedFocus = 0
        begin(.focus, minutes: Self.focusMinutes, now: now)
    }

    func togglePause(now: Date = .now) {
        if let left = pausedRemaining {
            pausedRemaining = nil
            endsAt = now.addingTimeInterval(left)
        } else if endsAt != nil {
            let left = remaining(at: now)
            endsAt = nil
            pausedRemaining = left
        }
    }

    func stop() {
        endsAt = nil
        pausedRemaining = nil
        total = 0
    }

    // Pomodoro phases follow each other. A plain countdown ends here.
    func tick(now: Date = .now) -> Event? {
        guard let endsAt, now >= endsAt else { return nil }
        switch phase {
        case .countdown:
            stop()
            return .countdownDone
        case .focus:
            completedFocus += 1
            begin(.rest, minutes: completedFocus.isMultiple(of: 4) ? Self.longRestMinutes : Self.restMinutes, now: now)
            return .focusDone
        case .rest:
            begin(.focus, minutes: Self.focusMinutes, now: now)
            return .restDone
        }
    }

    private func begin(_ phase: Phase, minutes: Int, now: Date) {
        self.phase = phase
        total = Double(minutes) * 60
        pausedRemaining = nil
        endsAt = now.addingTimeInterval(total)
    }
}
