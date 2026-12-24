import Foundation

enum CodexUsage {
    private struct Reply: Decodable {
        let id: Int?
        let result: Limits?
    }

    private struct Limits: Decodable {
        let rateLimits: Bucket?
        let rateLimitsByLimitId: [String: Bucket]?
        let rateLimitResetCredits: UsageResetCredits?
    }

    private struct Bucket: Decodable {
        let primary: Window?
        let secondary: Window?
    }

    private struct Window: Decodable {
        let usedPercent: Double
        let windowDurationMins: Int?
        let resetsAt: TimeInterval?

        var value: UsageWindow {
            UsageWindow(usedPercent: usedPercent, windowMinutes: windowDurationMins,
                        resetsAt: resetsAt.map(Date.init(timeIntervalSince1970:)))
        }
    }

    // A stdio connection stays open until the asynchronous quota reply arrives.
    // Closing stdin after writing the request would end the server first.
    static func read(executable: URL, environment: [String: String]) async throws -> UsageSnapshot {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                do {
                    let value = try fetch(executable: executable, environment: environment)
                    continuation.resume(returning: value)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func fetch(executable: URL, environment: [String: String]) throws -> UsageSnapshot {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = executable
        process.arguments = ["app-server", "--listen", "stdio://"]
        process.environment = environment
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()

        let timeout = DispatchWorkItem {
            Command.stop(process)
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 12, execute: timeout)
        defer {
            timeout.cancel()
            try? input.fileHandleForWriting.close()
            Command.stop(process)
            process.waitUntilExit()
        }

        let connection = input.fileHandleForWriting
        // A server that exits early must surface as a write error, not a SIGPIPE that kills the app.
        _ = fcntl(connection.fileDescriptor, F_SETNOSIGPIPE, 1)
        try connection.write(contentsOf: Data(#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"floxisland","title":"Flox Island","version":"1.0"}}}"#.utf8) + Data([10]))

        let decoder = JSONDecoder()
        var buffer = Data()
        while true {
            let data = output.fileHandleForReading.availableData
            if data.isEmpty { break }
            buffer.append(data)
            while let newline = buffer.firstIndex(of: 10) {
                let record = Data(buffer[..<newline])
                buffer.removeSubrange(...newline)
                guard let reply = try? decoder.decode(Reply.self, from: record) else { continue }
                if reply.id == 1 {
                    let request = #"""
                    {"method":"initialized"}
                    {"id":2,"method":"account/rateLimits/read"}
                    """# + "\n"
                    try connection.write(contentsOf: Data(request.utf8))
                } else if reply.id == 2 {
                    if let usage = parseLimits(reply.result) { return usage }
                    throw Command.Failure(message: "Codex kullanım penceresi alınamadı.")
                }
            }
            if buffer.count > 1_000_000 { break }
        }
        throw Command.Failure(message: "Codex uygulama sunucusu zamanında yanıt vermedi.")
    }

    static func decodeReply(_ data: Data) throws -> UsageSnapshot? {
        parseLimits(try JSONDecoder().decode(Reply.self, from: data).result)
    }

    private static func parseLimits(_ limits: Limits?) -> UsageSnapshot? {
        let bucket = limits?.rateLimitsByLimitId?["codex"] ?? limits?.rateLimits
        let result = UsageSnapshot(primary: bucket?.primary?.value, secondary: bucket?.secondary?.value,
                                   tertiary: nil, resetCredits: limits?.rateLimitResetCredits)
        return result.windows.isEmpty && result.resetCredits == nil ? nil : result
    }
}
