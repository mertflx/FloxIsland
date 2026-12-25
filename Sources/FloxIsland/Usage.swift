import Foundation
import SwiftUI

enum UsageProvider: String, CaseIterable, Identifiable, Sendable {
    case codex, claude

    var id: Self { self }
    var title: String { self == .claude ? "Claude" : "Codex" }
    var icon: String { self == .claude ? "asterisk" : "terminal" }
}

struct UsageWindow: Decodable, Sendable {
    let usedPercent: Double
    let windowMinutes: Int?
    let resetsAt: Date?
    let resetDescription: String?
    let scope: String?

    init(usedPercent: Double, windowMinutes: Int?, resetsAt: Date?, resetDescription: String? = nil,
         scope: String? = nil) {
        self.usedPercent = usedPercent
        self.windowMinutes = windowMinutes
        self.resetsAt = resetsAt
        self.resetDescription = resetDescription
        self.scope = scope
    }

    var fraction: Double { min(1, max(0, usedPercent / 100)) }

    // Seconds until the limit fills at the average rate of this window, or nil when it lasts until the reset.
    // Early in a window a short burst says little, so it waits for a tenth of the time and of the limit.
    func fillsIn(at now: Date) -> TimeInterval? {
        guard let resetsAt, let windowMinutes, windowMinutes > 0, usedPercent >= 10, usedPercent < 100 else { return nil }
        let length = Double(windowMinutes) * 60
        let left = resetsAt.timeIntervalSince(now)
        let elapsed = length - left
        guard left > 0, elapsed >= length / 10 else { return nil }
        let seconds = (100 - usedPercent) / (usedPercent / elapsed)
        return seconds < left ? seconds : nil
    }
    var title: String {
        switch windowMinutes {
        case 300: "5 saat"
        case 1_440: "24 saat"
        case 10_080: "7 gün"
        case 43_200: "30 gün"
        case let minutes? where minutes > 0: "\(minutes) dk"
        default: "Kullanım"
        }
    }
}

struct UsageResetCredits: Decodable, Sendable {
    struct Credit: Decodable, Identifiable, Sendable {
        let id: String
        let expiresAt: TimeInterval?

        func daysLeft(at now: Date) -> Int? {
            expiresAt.map { expiration in
                let days = ceil((expiration - now.timeIntervalSince1970) / 86_400)
                return Int(min(365_000, max(0, days)))
            }
        }
    }

    let availableCount: Int
    let credits: [Credit]?

    var missingDetailCount: Int { max(0, max(0, availableCount) - (credits?.count ?? 0)) }
    var detailRowCount: Int { (credits?.count ?? 0) + (missingDetailCount > 0 ? 1 : 0) }
}

struct UsageSnapshot: Sendable {
    let primary: UsageWindow?
    let secondary: UsageWindow?
    let tertiary: UsageWindow?
    var resetCredits: UsageResetCredits? = nil
    var windows: [UsageWindow] { [primary, secondary, tertiary].compactMap { $0 } }
}

enum UsageSource {
    static func read(_ provider: UsageProvider) async throws -> UsageSnapshot {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let supportPaths = [
            home.appending(path: ".local/bin").path, "/opt/homebrew/bin", "/usr/local/bin",
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS"
        ]
        var env = ProcessInfo.processInfo.environment
        let paths = supportPaths + (env["PATH"] ?? "/usr/bin:/bin").split(separator: ":").map(String.init)
            .filter { $0.hasPrefix("/") }
        env["PATH"] = paths.joined(separator: ":")
        guard let executable = paths.lazy.map({ URL(fileURLWithPath: $0).appending(path: provider.rawValue) })
            .first(where: { fm.isExecutableFile(atPath: $0.path) }) else {
            throw Command.Failure(message: "\(provider.title) komut satırı aracı bulunamadı.")
        }
        switch provider {
        case .codex: return try await CodexUsage.read(executable: executable, environment: env)
        case .claude: return try await ClaudeUsage.read(executable: executable, environment: env)
        }
    }
}

@MainActor
final class UsageMonitor: ObservableObject {
    @Published private(set) var values: [UsageProvider: UsageSnapshot] = [:]
    @Published private(set) var errors: [UsageProvider: String] = [:]
    @Published private(set) var pending: Set<UsageProvider> = []
    private var lastAttempt: [UsageProvider: Date] = [:]

    var creditDetailRows: Int { values.values.compactMap { $0.resetCredits?.detailRowCount }.reduce(0, +) }

    func refresh(force: Bool = false) async {
        await withTaskGroup(of: Void.self) { group in
            for provider in UsageProvider.allCases {
                group.addTask { await self.refresh(provider, force: force) }
            }
        }
    }

    private func refresh(_ provider: UsageProvider, force: Bool) async {
        guard !pending.contains(provider) else { return }
        if !force, let last = lastAttempt[provider], Date().timeIntervalSince(last) < 90 { return }
        pending.insert(provider)
        defer {
            pending.remove(provider)
            lastAttempt[provider] = .now
        }
        do {
            values[provider] = try await UsageSource.read(provider)
            errors[provider] = nil
        } catch let failure as Command.Failure where failure.message.hasSuffix("aracı bulunamadı.") {
            errors[provider] = failure.message
        } catch {
            errors[provider] = "\(provider.title) limitleri alınamadı. İlgili CLI oturumunu kontrol et."
        }
    }
}

struct UsageView: View {
    @ObservedObject var usage: UsageMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("Kullanım")
                    .font(.system(size: 20, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Text("Kullanılan limit")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.58))
                Spacer()
                Button {
                    Task { await usage.refresh(force: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("Kullanımı yenile")
                .help("Kullanımı yenile")
                .buttonStyle(IslandButtonStyle())
                .disabled(!usage.pending.isEmpty)
            }

            VStack(spacing: 8) {
                ForEach(UsageProvider.allCases) { provider in
                    providerCard(provider)
                }
                if usage.creditDetailRows > 0 { creditsCard }
            }
        }
        .task {
            while !Task.isCancelled {
                await usage.refresh()
                do { try await Task.sleep(for: .seconds(90)) }
                catch { return }
            }
        }
    }

    private static func colors(_ provider: UsageProvider) -> [Color] {
        provider == .codex ? [.cyan, .blue, .indigo] : [.orange, .yellow, .brown]
    }

    private func color(_ provider: UsageProvider, _ index: Int, _ window: UsageWindow) -> Color {
        let colors = Self.colors(provider)
        return window.fraction >= 0.9 ? .red : colors[index % colors.count]
    }

    private func providerCard(_ provider: UsageProvider) -> some View {
        let snapshot = usage.values[provider]
        let error = usage.errors[provider]
        let pending = usage.pending.contains(provider)
        let windows = Array((snapshot?.windows ?? []).enumerated())

        return HStack(spacing: 16) {
            ZStack {
                if windows.isEmpty { Circle().stroke(.white.opacity(0.1), lineWidth: 8).padding(4) }
                ForEach(windows, id: \.offset) { index, window in
                    IslandRing(fraction: window.fraction, color: color(provider, index, window), width: 8)
                        .padding(CGFloat(index) * 10)
                }
                Image(systemName: provider.icon)
                    .font(.system(size: windows.count > 2 ? 9 : 14, weight: .bold))
                    .foregroundStyle(Self.colors(provider)[0])
            }
            .frame(width: 74, height: 74)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(provider.title).font(.system(size: 14, weight: .semibold)).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    if !windows.isEmpty { pace(windows.map(\.element)) }
                    if pending {
                        ProgressView().controlSize(.mini).accessibilityLabel("Yenileniyor")
                    } else if snapshot != nil, let error {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.system(size: 12)).foregroundStyle(.yellow)
                            .help("Son alınan veriler gösteriliyor. " + error)
                            .accessibilityLabel("Son alınan veriler gösteriliyor. " + error)
                    }
                }
                if windows.isEmpty {
                    Text((pending ? nil : error) ?? "Limitler yükleniyor…")
                        .font(.system(size: 12)).foregroundStyle(IslandStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(windows, id: \.offset) { index, window in
                            windowColumn(window, color: color(provider, index, window), small: windows.count > 2)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 98, maxHeight: 98, alignment: .leading)
        .background(IslandStyle.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func pace(_ windows: [UsageWindow]) -> some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let soonest = windows.compactMap { window in
                window.fillsIn(at: context.date).map { (window: window, seconds: $0) }
            }.min { $0.seconds < $1.seconds }
            if let soonest, let time = Self.timeLeft(until: context.date.addingTimeInterval(soonest.seconds), now: context.date) {
                Label("\(soonest.window.title): \(time) sonra dolar", systemImage: "gauge.with.needle.fill")
                    .foregroundStyle(.yellow)
                    .help("Bu dönemin ortalama hızıyla limit, yenilenmeden önce dolar.")
            }
        }
        .font(.system(size: 11, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
    }

    private func windowColumn(_ window: UsageWindow, color: Color, small: Bool) -> some View {
        let title = [window.title, window.scope].compactMap { $0 }.joined(separator: " · ")
        let shortTitle = title.replacingOccurrences(of: " only", with: "", options: [.anchored, .backwards])
        let percent = window.fraction.formatted(.percent.precision(.fractionLength(0)))
        let reset = window.resetsAt?.formatted(.dateTime.day().month(.abbreviated).hour().minute())
            ?? window.resetDescription

        return VStack(alignment: .leading, spacing: 0) {
            Text(shortTitle).font(.system(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            Text(percent)
                .font(.system(size: small ? 19 : 24, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(color)
                .contentTransition(.numericText()).animation(.snappy, value: percent)
            if let reset {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.clockwise").font(.system(size: 8, weight: .bold))
                        Text(window.resetsAt.flatMap { Self.timeLeft(until: $0, now: context.date) } ?? reset)
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .font(.system(size: 11)).foregroundStyle(IslandStyle.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help([title, reset.map { "Sıfırlanma: " + $0 }].compactMap { $0 }.joined(separator: "\n"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(percent + " kullanıldı" + (reset.map { ", sıfırlanma: " + $0 } ?? ""))
    }

    static func timeLeft(until reset: Date, now: Date) -> String? {
        let minutes = Int((reset.timeIntervalSince(now) / 60).rounded(.up))
        guard minutes > 0 else { return nil }
        if minutes < 60 { return "\(minutes) dk" }
        if minutes < 1_440 { return "\(minutes / 60) sa \(minutes % 60) dk" }
        return "\(minutes / 1_440) gün \(minutes % 1_440 / 60) sa"
    }

    private var creditsCard: some View {
        let providers = UsageProvider.allCases.compactMap { provider in
            usage.values[provider]?.resetCredits.map { (provider: provider, credits: $0) }
        }
        return VStack(spacing: 4) {
            HStack {
                Text("Yenileme hakkı")
                Spacer()
                Text("\(providers.map(\.credits.availableCount).reduce(0, +))").foregroundStyle(IslandStyle.secondary)
            }
            .font(.system(size: 12, weight: .semibold))
            .accessibilityElement(children: .combine)
            TimelineView(.periodic(from: .now, by: 30)) { context in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(providers, id: \.provider) { provider, credits in
                            ForEach(credits.credits ?? []) { credit in creditRow(credit, provider: provider, now: context.date) }
                            if credits.missingDetailCount > 0 {
                                creditDetail("\(provider.title) · \(credits.missingDetailCount) hak", expiration: "Tarih paylaşılmadı")
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            .frame(height: IslandLayout.usageCreditDetailHeight(rows: usage.creditDetailRows), alignment: .top)
        }
        .monospacedDigit()
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(IslandStyle.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func creditRow(_ credit: UsageResetCredits.Credit, provider: UsageProvider, now: Date) -> some View {
        let dateStyle = Date.FormatStyle(date: .numeric, time: .shortened, locale: Locale(identifier: "tr_TR"))
        let expiration = credit.expiresAt.map { Date(timeIntervalSince1970: $0) }
        let remaining: String
        if let expiration, let days = credit.daysLeft(at: now) {
            if days == 0 { remaining = "Doldu" }
            else if expiration.timeIntervalSince(now) < 86_400 { remaining = "<1 gün" }
            else { remaining = "\(days) gün" }
        } else {
            remaining = "1 hak"
        }
        return creditDetail("\(provider.title) · \(remaining)", expiration: expiration?.formatted(dateStyle) ?? "Tarih paylaşılmadı")
    }

    private func creditDetail(_ remaining: String, expiration: String) -> some View {
        HStack(spacing: 4) {
            Text(remaining)
                .fontWeight(.medium)
                .foregroundStyle(.white.opacity(0.9))
            Spacer(minLength: 0)
            Text(expiration)
                .foregroundStyle(IslandStyle.secondary)
                .layoutPriority(1)
        }
        .font(.system(size: 11))
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .frame(height: IslandLayout.usageCreditRowHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(remaining + ", " + expiration)
    }
}
