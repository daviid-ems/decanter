import Foundation
import Observation

/// Paths of an installed Wine runtime.
struct WineRuntime {
    let root: URL
    var bin: URL { root.appendingPathComponent("bin") }
    var wine: URL { bin.appendingPathComponent("wine64") }
    var wineserver: URL { bin.appendingPathComponent("wineserver") }
}

/// The runtime Decanter uses: Gcenx's build of Apple's Game Porting Toolkit
/// (CodeWeavers' Wine + D3DMetal for DirectX 11/12).
struct RuntimeSpec {
    let id = "gptk-3.0-3"
    let name = "Game Porting Toolkit 3.0-3"
    let url = URL(string: "https://pub-b0f329f801cb41b1b2c4bf796f9ec376.r2.dev/runtimes/game-porting-toolkit-3.0-3.tar.xz")!
    /// Where the Wine tree sits inside the archive.
    let innerPath = "Game Porting Toolkit.app/Contents/Resources/wine"
}

@MainActor
@Observable
final class RuntimeManager {
    enum State: Equatable {
        case missing
        case downloading(Double)
        case extracting
        case ready
        case failed(String)
    }

    let spec = RuntimeSpec()
    private(set) var state: State = .missing

    var runtime: WineRuntime { WineRuntime(root: Paths.runtimes.appendingPathComponent(spec.id)) }

    init() {
        state = FileManager.default.isExecutableFile(atPath: runtime.wine.path) ? .ready : .missing
    }

    func download() {
        Task {
            do {
                state = .downloading(0)
                let file = try await Downloader().download(spec.url) { progress in
                    Task { @MainActor in
                        if case .downloading = self.state { self.state = .downloading(progress) }
                    }
                }
                try await install(from: file)
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    private func install(from archive: URL) async throws {
        state = .extracting
        let fm = FileManager.default
        let staging = Paths.runtimes.appendingPathComponent(".staging-\(UUID().uuidString)")
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: staging)
            try? fm.removeItem(at: archive)
        }

        let status = try await Shell.run(
            URL(fileURLWithPath: "/usr/bin/tar"), ["-xf", archive.path, "-C", staging.path]
        )
        guard status == 0 else { throw DecanterError("Could not extract the archive (tar exited with \(status)).") }

        let inner = staging.appendingPathComponent(spec.innerPath)
        guard fm.isExecutableFile(atPath: inner.appendingPathComponent("bin/wine64").path) else {
            throw DecanterError("This archive does not contain the expected Game Porting Toolkit.")
        }

        let target = runtime.root
        if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
        try fm.moveItem(at: inner, to: target)

        // Quarantined files would make Gatekeeper refuse Wine's unsigned libraries.
        _ = try? await Shell.run(URL(fileURLWithPath: "/usr/bin/xattr"), ["-dr", "com.apple.quarantine", target.path])

        state = .ready
    }
}

/// URLSession download with progress reporting.
final class Downloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private var continuation: CheckedContinuation<URL, Error>?
    private var onProgress: (@Sendable (Double) -> Void)?

    func download(_ url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        onProgress = progress
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
            session.downloadTask(with: url).resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        onProgress?(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        do {
            if let http = downloadTask.response as? HTTPURLResponse, http.statusCode != 200 {
                throw DecanterError("Download failed (HTTP \(http.statusCode)).")
            }
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("decanter-\(UUID().uuidString).tar.xz")
            try FileManager.default.moveItem(at: location, to: dest)
            finish(.success(dest))
        } catch {
            finish(.failure(error))
        }
        session.finishTasksAndInvalidate()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { finish(.failure(error)) }
        session.finishTasksAndInvalidate()
    }

    private func finish(_ result: Result<URL, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(with: result)
    }
}
