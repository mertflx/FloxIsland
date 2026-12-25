import Foundation

// Claude Code runs this app's executable when it finishes or needs an answer.
// That short-lived process only tells the running island which event happened and in which folder.
enum ClaudeHooks {
    enum Event: String { case done, waiting }

    static let argument = "--claude-hook"
    static let notification = Notification.Name("org.floxisland.claude-code")
    static let settingsFile = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/settings.json")
    private static let matchers: [(event: String, matcher: String?)] = [
        ("Stop", nil), ("Notification", "permission_prompt|elicitation_dialog|agent_needs_input")
    ]

    // MARK: Hook process

    static func runAsHook() {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        guard let message = message(from: input) else { return }
        DistributedNotificationCenter.default().postNotificationName(notification, object: nil, userInfo: message,
                                                                     deliverImmediately: true)
    }

    // Prompts, replies, and paths stay out of the message. Any app can read distributed notifications.
    static func message(from input: Data) -> [String: String]? {
        guard let json = try? JSONSerialization.jsonObject(with: input) as? [String: Any],
              let name = json["hook_event_name"] as? String else { return nil }
        let event: Event
        switch name {
        case "Stop":
            // Claude resumes by itself when background work ends, so it is not done yet.
            if let tasks = json["background_tasks"] as? [Any], !tasks.isEmpty { return nil }
            event = .done
        case "Notification": event = .waiting
        default: return nil
        }
        let folder = (json["cwd"] as? String).map { URL(fileURLWithPath: $0).lastPathComponent } ?? ""
        return ["event": event.rawValue, "folder": folder]
    }

    static func notice(from message: [AnyHashable: Any]?) -> Notice? {
        guard let event = (message?["event"] as? String).flatMap(Event.init(rawValue:)) else { return nil }
        let folder = String((message?["folder"] as? String ?? "").prefix(60))
        return switch event {
        case .done: Notice(kind: .message, icon: "asterisk", title: "Claude tamamladı", detail: folder, tint: .orange)
        case .waiting: Notice(kind: .message, icon: "asterisk", title: "Claude yanıt bekliyor", detail: folder, tint: .orange, waiting: true)
        }
    }

    // MARK: Claude Code settings

    static func command(executable: String) -> String {
        let quoted = "'" + executable.replacingOccurrences(of: "'", with: "'\\''") + "'"
        // Does nothing once the app is moved or deleted.
        return "[ -x \(quoted) ] && \(quoted) \(argument) || true"
    }

    static func isInstalled(in file: URL = settingsFile) -> Bool {
        guard let settings = try? read(file), let hooks = settings["hooks"] as? [String: Any] else { return false }
        return hooks.values.contains { ($0 as? [[String: Any]])?.contains(where: isOurs) == true }
    }

    static func setInstalled(_ installed: Bool, executable: String, file: URL = settingsFile) throws {
        var settings = try read(file)
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        if settings["hooks"] != nil, !(settings["hooks"] is [String: Any]) { throw unreadable }
        for key in hooks.keys {
            guard let groups = hooks[key] as? [[String: Any]], groups.contains(where: isOurs) else { continue }
            let kept = groups.filter { !isOurs($0) }
            hooks[key] = kept.isEmpty ? nil : kept
        }
        if installed {
            for (event, matcher) in matchers {
                var group: [String: Any] = ["hooks": [["type": "command", "command": command(executable: executable), "timeout": 5]]]
                if let matcher { group["matcher"] = matcher }
                guard hooks[event] == nil || hooks[event] is [[String: Any]] else { throw unreadable }
                hooks[event] = (hooks[event] as? [[String: Any]] ?? []) + [group]
            }
        }
        settings["hooks"] = hooks.isEmpty ? nil : hooks
        try write(settings, to: file)
    }

    private static let unreadable = Command.Failure(message: "Claude Code ayar dosyası okunamadı. Dosya değiştirilmedi.")

    private static func isOurs(_ group: [String: Any]) -> Bool {
        (group["hooks"] as? [[String: Any]])?.contains { ($0["command"] as? String)?.contains(argument) == true } == true
    }

    private static func read(_ file: URL) throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
        guard let settings = try? JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any] else { throw unreadable }
        return settings
    }

    private static func write(_ settings: [String: Any], to file: URL) throws {
        // Follows a link so settings kept in a dotfiles folder stay linked.
        let target = file.resolvingSymlinksInPath()
        let files = FileManager.default
        try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let mode = try? files.attributesOfItem(atPath: target.path)[.posixPermissions]
        let backup = target.appendingPathExtension("flox-backup")
        if files.fileExists(atPath: target.path), !files.fileExists(atPath: backup.path) {
            try files.copyItem(at: target, to: backup)
        }
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: target, options: .atomic)
        if let mode { try? files.setAttributes([.posixPermissions: mode], ofItemAtPath: target.path) }
    }
}
