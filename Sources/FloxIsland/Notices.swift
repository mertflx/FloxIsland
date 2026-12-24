import Foundation
import SwiftUI

struct Notice: Equatable {
    var icon: String
    var title: String
    var detail = ""
    var level: Double? = nil
}

@MainActor
final class NoticeCenter: ObservableObject {
    @Published private(set) var current: Notice?
    private var expiry: Task<Void, Never>?

    func show(_ notice: Notice, seconds: Double = 4) {
        // A volume key press must not cut an alert short.
        if notice.level != nil, let current, current.level == nil { return }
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

    mutating func update(battery: Int?, pluggedIn: Bool) -> Notice? {
        guard let battery else { return nil }
        defer { plugged = pluggedIn }
        if pluggedIn {
            warned = 101
            return plugged == false ? Notice(icon: "bolt.fill", title: "Şarj oluyor", detail: "%\(battery)") : nil
        }
        if let limit = [10, 20].first(where: { battery <= $0 }), limit < warned {
            warned = limit
            return Notice(icon: "battery.25percent", title: "Pil azaldı", detail: "%\(battery)")
        }
        return plugged == true ? Notice(icon: "battery.75percent", title: "Pilden çalışıyor", detail: "%\(battery)") : nil
    }
}

struct UsageWatcher {
    static let threshold = 80.0
    private var warned: Set<String> = []

    mutating func update(_ values: [UsageProvider: UsageSnapshot]) -> Notice? {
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
            if let level = notice.level {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(.white.opacity(0.9)).frame(width: geometry.size.width * min(1, max(0, level)))
                    }
                }
                .frame(height: 6)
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
        .accessibilityValue(notice.level.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? notice.detail)
    }
}
