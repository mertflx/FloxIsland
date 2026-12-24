import Foundation

enum Command {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    // Escalates when a child ignores SIGTERM, so callers waiting on its pipe always resume.
    static func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        let pid = process.processIdentifier
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) {
            if process.isRunning { kill(pid, SIGKILL) }
        }
    }

    static func run(_ executable: URL, _ arguments: [String], timeout: TimeInterval = 8,
                    environment: [String: String]? = nil, includeStandardError: Bool = true,
                    directory: URL? = nil) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                let pipe = Pipe()
                process.executableURL = executable
                process.arguments = arguments
                process.standardInput = FileHandle.nullDevice
                process.currentDirectoryURL = directory
                process.standardOutput = pipe
                process.standardError = includeStandardError ? pipe : FileHandle.nullDevice
                if let environment { process.environment = environment }
                do {
                    try process.run()
                    let timer = DispatchWorkItem {
                        stop(process)
                    }
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: timer)
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    timer.cancel()
                    let output = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard process.terminationStatus == 0,
                          process.terminationReason == .exit,
                          !output.hasPrefix("Failed.") else {
                        throw Failure(message: output.isEmpty ? "Komut tamamlanamadı." : output)
                    }
                    continuation.resume(returning: output)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
