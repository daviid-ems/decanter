import Foundation

enum Shell {
    /// Runs a process and waits for it. Output goes to `log` (appended) or is discarded.
    static func run(
        _ executable: URL,
        _ arguments: [String],
        environment: [String: String]? = nil,
        workingDirectory: URL? = nil,
        log: URL? = nil
    ) async throws -> Int32 {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let environment { process.environment = environment }
        if let workingDirectory { process.currentDirectoryURL = workingDirectory }

        let handle: FileHandle?
        if let log {
            if !FileManager.default.fileExists(atPath: log.path) {
                FileManager.default.createFile(atPath: log.path, contents: nil)
            }
            let h = try FileHandle(forWritingTo: log)
            h.seekToEndOfFile()
            process.standardOutput = h
            process.standardError = h
            handle = h
        } else {
            handle = nil
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
        }

        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { p in
                try? handle?.close()
                continuation.resume(returning: p.terminationStatus)
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                try? handle?.close()
                continuation.resume(throwing: error)
            }
        }
    }
}
