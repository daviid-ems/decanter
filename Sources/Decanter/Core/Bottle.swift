import Foundation

enum WindowsVersion: String, Codable, CaseIterable, Identifiable {
    case win11, win10, win81, win7
    var id: String { rawValue }
    var label: String {
        switch self {
        case .win11: "Windows 11"
        case .win10: "Windows 10"
        case .win81: "Windows 8.1"
        case .win7: "Windows 7"
        }
    }
}

enum SyncMode: String, Codable, CaseIterable, Identifiable {
    case msync, esync, off
    var id: String { rawValue }
    var label: String {
        switch self {
        case .msync: "MSync"
        case .esync: "ESync"
        case .off: "Off"
        }
    }
}

struct BottleSettings: Codable, Hashable {
    var engine: Engine = .d3dmetal
    var windowsVersion: WindowsVersion = .win10
    var sync: SyncMode = .msync
    /// Tells Rosetta to report AVX, which many recent games require.
    var advertiseAVX = true
    var metalHUD = false
    /// When off, DXVK presents without waiting for vsync. Some games
    /// (Black Desert) hang on a black screen otherwise.
    var vsync = true
    var retinaMode = false
    /// DirectX ray tracing in D3DMetal (M3 and newer).
    var dxr = false

    init() {}

    // Tolerant decoding so new settings never break old bottles.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = BottleSettings()
        engine = (try? c.decode(Engine.self, forKey: .engine)) ?? d.engine
        windowsVersion = (try? c.decode(WindowsVersion.self, forKey: .windowsVersion)) ?? d.windowsVersion
        sync = (try? c.decode(SyncMode.self, forKey: .sync)) ?? d.sync
        advertiseAVX = (try? c.decode(Bool.self, forKey: .advertiseAVX)) ?? d.advertiseAVX
        metalHUD = (try? c.decode(Bool.self, forKey: .metalHUD)) ?? d.metalHUD
        vsync = (try? c.decode(Bool.self, forKey: .vsync)) ?? d.vsync
        retinaMode = (try? c.decode(Bool.self, forKey: .retinaMode)) ?? d.retinaMode
        dxr = (try? c.decode(Bool.self, forKey: .dxr)) ?? d.dxr
    }
}

struct PinnedProgram: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var path: String
    var arguments: String = ""
}

struct Bottle: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var created = Date()
    var settings = BottleSettings()
    var programs: [PinnedProgram] = []

    var directory: URL { Paths.bottles.appendingPathComponent(id.uuidString, isDirectory: true) }
    var metadataFile: URL { directory.appendingPathComponent("bottle.json") }
    var prefix: URL { directory.appendingPathComponent("prefix", isDirectory: true) }
    var driveC: URL { prefix.appendingPathComponent("drive_c", isDirectory: true) }
    var logs: URL { directory.appendingPathComponent("logs", isDirectory: true) }

    /// A new, empty log file for one run, named by time and what ran.
    func newLog(_ label: String) -> URL {
        Paths.ensure(logs)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let safe = label.replacingOccurrences(of: "/", with: "-").prefix(60)
        let url = logs.appendingPathComponent("\(f.string(from: Date())) \(safe).log")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        pruneLogs(keep: 40)
        return url
    }

    /// Log files, newest first.
    var logFiles: [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: logs, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return urls.filter { $0.pathExtension == "log" }.sorted { a, b in
            let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return da > db
        }
    }

    private func pruneLogs(keep: Int) {
        for old in logFiles.dropFirst(keep) { try? FileManager.default.removeItem(at: old) }
    }
}
