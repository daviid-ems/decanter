import Foundation
import Observation

/// How a bottle turns DirectX into Metal.
enum Engine: String, Codable, CaseIterable, Identifiable {
    /// Apple's D3DMetal on the Game Porting Toolkit build of Wine. Best for most DX11/DX12 games.
    case d3dmetal
    /// DXVK on MoltenVK with CrossOver's Wine. Some games only render correctly this way.
    case dxvk

    var id: String { rawValue }
    var label: String {
        switch self {
        case .d3dmetal: "D3DMetal"
        case .dxvk: "DXVK"
        }
    }

    var spec: RuntimeSpec {
        switch self {
        case .d3dmetal:
            RuntimeSpec(
                id: "gptk-3.0-3",
                name: "Game Porting Toolkit 3.0-3",
                file: "game-porting-toolkit-3.0-3.tar.xz",
                archiveRoot: "Game Porting Toolkit.app/Contents/Resources/wine",
                wineSubpath: nil,
                dxvkSubpath: nil,
                binary: "wine64"
            )
        case .dxvk:
            RuntimeSpec(
                id: "winecx-24.0.7-dxvk-1.10.3",
                name: "CrossOver Wine 24.0.7 with DXVK 1.10.3",
                file: "winecx-24.0.7-dxvk-1.10.3.tar.xz",
                archiveRoot: nil,
                wineSubpath: "wine",
                dxvkSubpath: "dxvk",
                binary: "wine"
            )
        }
    }
}

struct RuntimeSpec {
    static let baseURL = URL(string: "https://pub-b0f329f801cb41b1b2c4bf796f9ec376.r2.dev/runtimes/")!

    let id: String
    let name: String
    let file: String
    /// Folder inside the archive that becomes the runtime folder (nil: the whole archive).
    let archiveRoot: String?
    /// Where the Wine tree sits inside the runtime folder (nil: the runtime folder itself).
    let wineSubpath: String?
    let dxvkSubpath: String?
    let binary: String

    var url: URL { Self.baseURL.appendingPathComponent(file) }
    var installDirectory: URL { Paths.runtimes.appendingPathComponent(id, isDirectory: true) }

    var runtime: WineRuntime {
        let dir = installDirectory
        return WineRuntime(
            root: wineSubpath.map { dir.appendingPathComponent($0) } ?? dir,
            binaryName: binary,
            dxvk: dxvkSubpath.map { dir.appendingPathComponent($0) }
        )
    }
}

/// Paths of an installed Wine runtime.
struct WineRuntime {
    let root: URL
    let binaryName: String
    /// DXVK DLLs (x64/ and x32/) when this runtime renders through DXVK.
    let dxvk: URL?

    var bin: URL { root.appendingPathComponent("bin") }
    var wine: URL { bin.appendingPathComponent(binaryName) }
    var wineserver: URL { bin.appendingPathComponent("wineserver") }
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

    private(set) var states: [Engine: State] = [:]

    init() {
        for engine in Engine.allCases {
            let installed = FileManager.default.isExecutableFile(atPath: engine.spec.runtime.wine.path)
            states[engine] = installed ? .ready : .missing
        }
    }

    func state(_ engine: Engine) -> State { states[engine] ?? .missing }
    func isReady(_ engine: Engine) -> Bool { state(engine) == .ready }
    func runtime(_ engine: Engine) -> WineRuntime { engine.spec.runtime }

    func download(_ engine: Engine) {
        switch state(engine) {
        case .downloading, .extracting, .ready: return
        default: break
        }
        Task {
            do {
                states[engine] = .downloading(0)
                let file = try await Downloader().download(engine.spec.url) { progress in
                    Task { @MainActor in
                        if case .downloading = self.states[engine] { self.states[engine] = .downloading(progress) }
                    }
                }
                try await install(engine, from: file)
            } catch {
                states[engine] = .failed(error.localizedDescription)
            }
        }
    }

    private func install(_ engine: Engine, from archive: URL) async throws {
        states[engine] = .extracting
        let spec = engine.spec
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

        let source = spec.archiveRoot.map { staging.appendingPathComponent($0) } ?? staging
        let target = spec.installDirectory
        if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
        try fm.moveItem(at: source, to: target)

        guard fm.isExecutableFile(atPath: spec.runtime.wine.path) else {
            try? fm.removeItem(at: target)
            throw DecanterError("This archive does not contain the expected \(spec.name).")
        }

        // Quarantined files would make Gatekeeper refuse Wine's unsigned libraries.
        _ = try? await Shell.run(URL(fileURLWithPath: "/usr/bin/xattr"), ["-dr", "com.apple.quarantine", target.path])

        states[engine] = .ready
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
