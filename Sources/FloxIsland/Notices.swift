import Foundation
import SwiftUI

struct Notice: Equatable {
    enum Kind: Equatable { case alert, level, battery, device, message, track, unlock }
    // A passing hint never cuts another notice short.
    var passing: Bool { kind == .level || kind == .track }
    var kind = Kind.alert
    var icon: String
    var title: String
    var detail = ""
    var level: Double? = nil
    var tint: Color? = nil
    var waiting = false
    var parts: [BatteryPart] = []
    // Shown in Finder when the notice is clicked.
    var file: URL? = nil
    var hasRow: Bool { kind == .alert || kind == .device || kind == .message || kind == .track }
}

@MainActor
final class NoticeCenter: ObservableObject {
    @Published private(set) var current: Notice?
    private var expiry: Task<Void, Never>?

    func show(_ notice: Notice, seconds: Double = 4) {
        // A volume key press must not cut an alert short.
        if notice.passing, let current, !current.passing { return }
        if current != notice { current = notice }
        expiry?.cancel()
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.current = nil
        }
    }
}

struct PowerWatcher {
    private var plugged: Bool?
    private var warned = 101

    private static func notice(_ icon: String, _ title: String, _ battery: Int) -> Notice {
        Notice(kind: .battery, icon: icon, title: title, detail: "%\(battery)", level: Double(battery) / 100)
    }

    mutating func update(battery: Int?, pluggedIn: Bool) -> Notice? {
        guard let battery else { return nil }
        defer { plugged = pluggedIn }
        if pluggedIn {
            warned = 101
            return plugged == false ? Self.notice("bolt.fill", "Şarj oluyor", battery) : nil
        }
        if let limit = [10, 20].first(where: { battery <= $0 }), limit < warned {
            warned = limit
            return Self.notice("battery.25percent", "Pil azaldı", battery)
        }
        return plugged == true ? Self.notice("battery.75percent", "Pilde", battery) : nil
    }
}

// Announces a song once, and not the one already playing when the app starts.
struct TrackAnnouncer {
    struct Input: Equatable {
        let title: String
        let artist: String
        let playing: Bool
    }
    private var last: String?
    private var started = false

    mutating func update(_ track: Input?) -> Notice? {
        defer { started = true }
        guard let track, track.playing, !track.title.isEmpty else { return nil }
        let key = track.title + "\n" + track.artist
        guard key != last else { return nil }
        last = key
        return started ? Notice(kind: .track, icon: "music.note", title: track.title, detail: track.artist) : nil
    }
}

struct UsageWatcher {
    static let threshold = 80.0
    static let paceThreshold = 60.0
    private var warnedPace: Set<String> = []
    private var warned: Set<String> = []

    mutating func update(_ values: [UsageProvider: UsageSnapshot], now: Date = .now) -> Notice? {
        var notice: Notice?
        for provider in UsageProvider.allCases {
            for window in values[provider]?.windows ?? [] {
                let key = [provider.rawValue, window.title, window.scope ?? ""].joined(separator: "|")
                if window.usedPercent < Self.threshold {
                    warned.remove(key)
                } else if warned.insert(key).inserted {
                    notice = Notice(icon: "chart.bar.fill", title: "\(provider.title) limiti · \(window.title)",
                                    detail: "%\(Int(window.usedPercent.rounded()))")
                }
                if window.usedPercent < Self.paceThreshold {
                    warnedPace.remove(key)
                } else if window.usedPercent < Self.threshold, let seconds = window.fillsIn(at: now),
                          warnedPace.insert(key).inserted {
                    notice = Notice(icon: "gauge.with.needle.fill", title: "\(provider.title) \(window.title) limiti hızlı doluyor",
                                    detail: UsageView.timeLeft(until: now.addingTimeInterval(seconds), now: now) ?? "")
                }
            }
        }
        return notice
    }
}

struct NoticeRow: View {
    let notice: Notice

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: notice.icon).font(.system(size: 13, weight: .semibold)).frame(width: 20)
            if notice.kind == .level, let level = notice.level {
                LevelBar(level: level).frame(height: 6)
                Text(level.formatted(.percent.precision(.fractionLength(0))))
                    .monospacedDigit().frame(width: 40, alignment: .trailing)
            } else {
                Text(notice.title).lineLimit(1)
                Spacer(minLength: 6)
                Text(notice.detail).monospacedDigit().foregroundStyle(.white.opacity(0.65))
            }
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(notice.title)
        .accessibilityValue(notice.kind == .level ? (notice.level ?? 0).formatted(.percent.precision(.fractionLength(0))) : notice.detail)
    }
}
