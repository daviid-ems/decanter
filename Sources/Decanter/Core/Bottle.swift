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
    var windowsVersion: WindowsVersion = .win10
    var sync: SyncMode = .msync
    /// Tells Rosetta to report AVX, which many recent games require.
    var advertiseAVX = true
    var metalHUD = false
    var retinaMode = false
    /// DirectX ray tracing in D3DMetal (M3 and newer).
    var dxr = false

    init() {}

    // Tolerant decoding so new settings never break old bottles.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = BottleSettings()
        windowsVersion = (try? c.decode(WindowsVersion.self, forKey: .windowsVersion)) ?? d.windowsVersion
        sync = (try? c.decode(SyncMode.self, forKey: .sync)) ?? d.sync
        advertiseAVX = (try? c.decode(Bool.self, forKey: .advertiseAVX)) ?? d.advertiseAVX
        metalHUD = (try? c.decode(Bool.self, forKey: .metalHUD)) ?? d.metalHUD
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
    var lastLog: URL { logs.appendingPathComponent("last.log") }
}
