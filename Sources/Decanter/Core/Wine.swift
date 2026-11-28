import Foundation

/// Thin layer that turns bottle settings into Wine commands.
enum Wine {
    static func environment(for bottle: Bottle, runtime: WineRuntime) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["WINEPREFIX"] = bottle.prefix.path
        env["WINEDEBUG"] = "-all"
        env["PATH"] = runtime.bin.path + ":" + (env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")

        switch bottle.settings.sync {
        case .msync: env["WINEMSYNC"] = "1"
        case .esync: env["WINEESYNC"] = "1"
        case .off: break
        }
        if bottle.settings.advertiseAVX { env["ROSETTA_ADVERTISE_AVX"] = "1" }
        if bottle.settings.metalHUD { env["MTL_HUD_ENABLED"] = "1" }
        if bottle.settings.dxr { env["D3DM_SUPPORT_DXR"] = "1" }
        return env
    }

    /// Runs wine64 with `arguments` inside the bottle and waits for it to exit.
    @discardableResult
    static func run(
        _ arguments: [String],
        in bottle: Bottle,
        runtime: WineRuntime,
        workingDirectory: URL? = nil,
        freshLog: Bool = true
    ) async throws -> Int32 {
        Paths.ensure(bottle.logs)
        if freshLog { try? FileManager.default.removeItem(at: bottle.lastLog) }
        let header = "$ wine64 \(arguments.joined(separator: " "))\n"
        appendToLog(header, bottle: bottle)
        let status = try await Shell.run(
            runtime.wine, arguments,
            environment: environment(for: bottle, runtime: runtime),
            workingDirectory: workingDirectory,
            log: bottle.lastLog
        )
        appendToLog("\n[exit code: \(status)]\n", bottle: bottle)
        return status
    }

    static func initialize(_ bottle: Bottle, runtime: WineRuntime) async throws {
        Paths.ensure(bottle.prefix)
        let status = try await run(["wineboot", "--init"], in: bottle, runtime: runtime)
        guard status == 0 else { throw DecanterError("wineboot failed (code \(status)). Check the bottle's log.") }
        // wineboot returns before the background wineserver finishes writing the registry.
        _ = try? await Shell.run(runtime.wineserver, ["-w"],
                                 environment: environment(for: bottle, runtime: runtime))
    }

    /// Applies the settings that live inside the prefix (Windows version, Retina).
    static func applyPrefixSettings(_ bottle: Bottle, runtime: WineRuntime) async throws {
        try await run(["winecfg", "-v", bottle.settings.windowsVersion.rawValue], in: bottle, runtime: runtime)
        try await run([
            "reg", "add", #"HKCU\Software\Wine\Mac Driver"#,
            "/v", "RetinaMode", "/t", "REG_SZ", "/d", bottle.settings.retinaMode ? "y" : "n", "/f",
        ], in: bottle, runtime: runtime, freshLog: false)
    }

    /// Launches a Windows file, picking the right Wine entry point for its type.
    static func launch(_ file: URL, arguments: [String] = [], in bottle: Bottle, runtime: WineRuntime) async throws -> Int32 {
        let ext = file.pathExtension.lowercased()
        let args: [String]
        switch ext {
        case "msi": args = ["msiexec", "/i", file.path] + arguments
        case "bat", "cmd": args = ["cmd", "/c", file.path] + arguments
        case "lnk": args = ["start", "/wait", "/unix", file.path] + arguments
        default: args = [file.path] + arguments
        }
        return try await run(args, in: bottle, runtime: runtime, workingDirectory: file.deletingLastPathComponent())
    }

    static func killAll(in bottle: Bottle, runtime: WineRuntime) async {
        _ = try? await Shell.run(runtime.wineserver, ["-k"], environment: environment(for: bottle, runtime: runtime))
    }

    /// Shortcuts installers left in the Start Menu (Steam, launchers, games).
    static func startMenuShortcuts(in bottle: Bottle) -> [URL] {
        let fm = FileManager.default
        var roots = [bottle.driveC.appendingPathComponent("ProgramData/Microsoft/Windows/Start Menu")]
        let users = bottle.driveC.appendingPathComponent("users")
        for user in (try? fm.contentsOfDirectory(at: users, includingPropertiesForKeys: nil)) ?? [] {
            roots.append(user.appendingPathComponent("AppData/Roaming/Microsoft/Windows/Start Menu"))
        }

        let skip = ["uninstall", "readme", "help", "website", "manual"]
        var found: [URL] = []
        for root in roots {
            guard let e = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in e where url.pathExtension.lowercased() == "lnk" {
                let name = url.deletingPathExtension().lastPathComponent.lowercased()
                if skip.contains(where: { name.contains($0) }) { continue }
                found.append(url)
            }
        }
        return found.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private static func appendToLog(_ text: String, bottle: Bottle) {
        let url = bottle.lastLog
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        guard let h = try? FileHandle(forWritingTo: url) else { return }
        h.seekToEndOfFile()
        h.write(Data(text.utf8))
        try? h.close()
    }
}
