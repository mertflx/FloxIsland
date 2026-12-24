import Foundation

enum ClaudeUsage {
    static func read(executable: URL, environment: [String: String]) async throws -> UsageSnapshot {
        let directory = FileManager.default.temporaryDirectory.appending(path: "FloxUsage-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }

        var env = environment
        env.removeValue(forKey: "CLAUDECODE")
        env["PWD"] = directory.path
        env["LC_ALL"] = "en_US.UTF-8"
        env["NO_COLOR"] = "1"
        let settings = #"{"remoteControlAtStartup":false,"disableAllHooks":true}"#
        let args = ["--no-session-persistence", "--strict-mcp-config", "--setting-sources", "",
                    "--tools", "", "--settings", settings, "/usage"]
        let output = try await Command.run(executable, args, timeout: 45, environment: env,
                                           includeStandardError: false, directory: directory)
        return try parse(output)
    }

    static func parse(_ output: String, now: Date = .now) throws -> UsageSnapshot {
        let text = output.replacingOccurrences(of: #"\x1B\[[0-?]*[ -/]*[@-~]"#, with: "",
                                                options: .regularExpression)
        let window = #/^\s*(Current session|Current (?:week|month))(?: \(([^)]+)\))?:\s*(\d+(?:\.\d+)?)%\s+used(?:\s*[·•]\s*resets?\s+(.+?))?\s*$/#
        let credits = #/^\s*(?:Available )?(?:Rate[- ]limit )?Reset credits:\s*(\d+)\s*$/#.ignoresCase()
        var primary: UsageWindow?
        var secondary: UsageWindow?
        var tertiary: UsageWindow?
        var resetCredits: UsageResetCredits?
        for line in text.split(whereSeparator: \.isNewline) {
            if let match = line.wholeMatch(of: credits), let count = Int(match.1) {
                resetCredits = UsageResetCredits(availableCount: count, credits: nil)
            }
            guard let match = line.wholeMatch(of: window), let used = Double(match.3) else { continue }
            let label = match.1
            let minutes = label == "Current session" ? 300 : label == "Current month" ? 43_200 : 10_080
            let reset = match.4.map(String.init)
            let scope = match.2.map(String.init)
            let value = UsageWindow(usedPercent: used, windowMinutes: minutes,
                                    resetsAt: reset.flatMap { resetDate($0, now: now) }, resetDescription: reset,
                                    scope: scope == "all models" ? nil : scope)
            if minutes == 300 { primary = value }
            else if label == "Current week", scope == nil || scope == "all models" { secondary = value }
            else if tertiary == nil { tertiary = value }
        }
        if secondary == nil, tertiary?.windowMinutes == 10_080 {
            secondary = tertiary
            tertiary = nil
        }
        let snapshot = UsageSnapshot(primary: primary, secondary: secondary, tertiary: tertiary, resetCredits: resetCredits)
        guard !snapshot.windows.isEmpty || resetCredits != nil else {
            throw Command.Failure(message: "Claude /usage çıktısında kullanım bilgisi bulunamadı.")
        }
        return snapshot
    }

    private static func resetDate(_ value: String, now: Date) -> Date? {
        var text = value
        var zone = TimeZone.current
        if let range = value.range(of: #"\s+\(([^)]+)\)$"#, options: .regularExpression) {
            let name = value[range].drop(while: { $0.isWhitespace || $0 == "(" }).dropLast()
            if let parsedZone = TimeZone(identifier: String(name)) { zone = parsedZone }
            text = String(value[..<range.lowerBound])
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.calendar = calendar
        let year = calendar.component(.year, from: now)
        for pattern in ["yyyy MMM d 'at' h:mma", "yyyy MMM d 'at' ha", "yyyy MMM d 'at' H:mm"] {
            formatter.dateFormat = pattern
            if let date = formatter.date(from: "\(year) \(text)") {
                if date < now.addingTimeInterval(-180 * 86_400) {
                    return calendar.date(byAdding: .year, value: 1, to: date)
                }
                return date
            }
        }
        let base = calendar.startOfDay(for: now)
        formatter.defaultDate = base
        for pattern in ["h:mma", "ha", "H:mm"] {
            formatter.dateFormat = pattern
            if let date = formatter.date(from: text) {
                return date < now ? calendar.date(byAdding: .day, value: 1, to: date) : date
            }
        }
        return nil
    }
}
