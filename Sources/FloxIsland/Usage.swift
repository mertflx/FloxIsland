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

    var creditDetailRows: Int { values.values.compactMap { $0.resetCredits?.detailRowCount }.max() ?? 0 }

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
                    .font(.system(size: 18, weight: .semibold))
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

            HStack(alignment: .top, spacing: 10) {
                ForEach(UsageProvider.allCases) { provider in
                    providerCard(provider)
                }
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

    private func providerCard(_ provider: UsageProvider) -> some View {
        let snapshot = usage.values[provider]
        let error = usage.errors[provider]
        let pending = usage.pending.contains(provider)
        let accent = provider == .codex
            ? Color(red: 0.72, green: 0.76, blue: 1)
            : Color(red: 1, green: 0.72, blue: 0.57)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: provider.icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 23, height: 23)
                    .background(accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 6))
                    .accessibilityHidden(true)
                Text(provider.title)
                    .font(.system(size: 14, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if pending {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Yenileniyor")
                } else if snapshot != nil, let error {
                    Image(systemName: "exclamationmark.circle")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.yellow)
                        .help("Son alınan veriler gösteriliyor. " + error)
                        .accessibilityLabel("Son alınan veriler gösteriliyor. " + error)
                }
            }

            if let snapshot {
                ForEach(Array(snapshot.windows.enumerated()), id: \.offset) { _, window in
                    windowRow(window, accent: accent)
                }

                if let credits = snapshot.resetCredits {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        renewalRow(credits)
                    }
                }
            } else {
                Text((pending ? nil : error) ?? "Limitler yükleniyor…")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 13))
        .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(.white.opacity(0.09)) }
        .accessibilityElement(children: .contain)
    }

    private func windowRow(_ window: UsageWindow, accent: Color) -> some View {
        let title = [window.title, window.scope].compactMap { $0 }.joined(separator: " · ")
        let shortTitle = title.replacingOccurrences(of: " only", with: "", options: [.anchored, .backwards])
        let percent = window.fraction.formatted(.percent.precision(.fractionLength(0)))
        let reset = window.resetsAt?.formatted(.dateTime.day().month(.abbreviated).hour().minute())
            ?? window.resetDescription

        return VStack(spacing: 3) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(shortTitle)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .help(title)
                    if let reset {
                        Label(reset, systemImage: "clock")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.61))
                            .lineLimit(1)
                            .help("Sıfırlanma: " + reset)
                    }
                }
                Spacer(minLength: 0)
                Text(percent)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .fixedSize()
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.11))
                    Capsule().fill(accent).frame(width: geometry.size.width * window.fraction)
                }
            }
            .frame(height: 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(percent + " kullanıldı" + (reset.map { ", sıfırlanma: " + $0 } ?? ""))
    }

    private func renewalRow(_ reset: UsageResetCredits) -> some View {
        VStack(spacing: 4) {
            Rectangle().fill(.white.opacity(0.11)).frame(height: 1)
            HStack {
                Label("Yenileme hakkı", systemImage: "arrow.counterclockwise")
                    .foregroundStyle(.white.opacity(0.66))
                Spacer(minLength: 4)
                Text("\(reset.availableCount)")
            }
            .font(.system(size: 10, weight: .medium))
            .accessibilityElement(children: .combine)

            if usage.creditDetailRows > 0 {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    let rows = VStack(spacing: 0) {
                        ForEach(reset.credits ?? []) { credit in
                            creditRow(credit, now: context.date)
                        }
                        if reset.missingDetailCount > 0 {
                            creditDetail("\(reset.missingDetailCount) hak", expiration: "Tarih paylaşılmadı")
                        }
                    }
                    if reset.detailRowCount > IslandLayout.visibleUsageCreditRows {
                        ScrollView { rows }
                    } else {
                        rows
                    }
                }
                .frame(height: IslandLayout.usageCreditDetailHeight(rows: usage.creditDetailRows), alignment: .top)
            }
        }
        .monospacedDigit()
    }

    private func creditRow(_ credit: UsageResetCredits.Credit, now: Date) -> some View {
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
        return creditDetail(remaining, expiration: expiration?.formatted(dateStyle) ?? "Tarih paylaşılmadı")
    }

    private func creditDetail(_ remaining: String, expiration: String) -> some View {
        HStack(spacing: 4) {
            Text(remaining)
                .fontWeight(.medium)
                .foregroundStyle(.white.opacity(0.9))
            Spacer(minLength: 0)
            Text(expiration)
                .foregroundStyle(.white.opacity(0.64))
                .layoutPriority(1)
        }
        .font(.system(size: 10))
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .frame(height: IslandLayout.usageCreditRowHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(remaining + ", " + expiration)
    }
}
