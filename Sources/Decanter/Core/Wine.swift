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

        env["MVK_CONFIG_LOG_LEVEL"] = "1"

        let dlls = dxvkDLLs.joined(separator: ",")
        if runtime.dxvk != nil {
            // DXVK's DLLs are copied into the prefix; prefer them over Wine's.
            env["WINEDLLOVERRIDES"] = "\(dlls)=n,b"
            env["DXVK_ASYNC"] = "1"
            env["DXVK_LOG_LEVEL"] = "none"
            if !bottle.settings.vsync { env["DXVK_CONFIG"] = "dxgi.syncInterval=0" }
            // CrossOver's Wine expects its libraries (MoltenVK, FreeType, GnuTLS,
            // GStreamer...) from a wrapper app; Decanter ships them next to Wine.
            let lib = runtime.root.appendingPathComponent("lib")
            env["DYLD_FALLBACK_LIBRARY_PATH"] = [
                lib.path,
                lib.appendingPathComponent("GStreamer.framework/Versions/1.0/lib").path,
                "/usr/lib",
            ].joined(separator: ":")
        } else {
            // Ignore DXVK DLLs a previous engine left behind.
            env["WINEDLLOVERRIDES"] = "\(dlls)=b"
        }
        return env
    }

    /// The DXVK DLLs Decanter installs and overrides. DXVK's d3d9/d3d10 stay unused.
    static let dxvkDLLs = ["d3d11", "d3d10core", "dxgi"]

    /// Runs Wine with `arguments` inside the bottle and waits for it to exit.
    @discardableResult
    static func run(
        _ arguments: [String],
        in bottle: Bottle,
        runtime: WineRuntime,
        workingDirectory: URL? = nil,
        log: URL? = nil,
        label: String? = nil
    ) async throws -> Int32 {
        let log = log ?? bottle.newLog(label ?? arguments.first.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "wine")
        let header = "$ \(runtime.binaryName) \(arguments.joined(separator: " "))\n"
        append(header, to: log)
        let status = try await Shell.run(
            runtime.wine, arguments,
            environment: environment(for: bottle, runtime: runtime),
            workingDirectory: workingDirectory,
            log: log
        )
        append("\n[exit code: \(status)]\n", to: log)
        return status
    }

    static func initialize(_ bottle: Bottle, runtime: WineRuntime) async throws {
        Paths.ensure(bottle.prefix)
        let status = try await run(["wineboot", "--init"], in: bottle, runtime: runtime)
        guard status == 0 else { throw DecanterError("wineboot failed (code \(status)). Check the bottle's log.") }
        try installDXVK(in: bottle, runtime: runtime)
        // wineboot returns before the background wineserver finishes writing the registry.
        _ = try? await Shell.run(runtime.wineserver, ["-w"],
                                 environment: environment(for: bottle, runtime: runtime))
    }

    /// Applies the settings that live inside the prefix (Windows version, Retina).
    static func applyPrefixSettings(_ bottle: Bottle, runtime: WineRuntime) async throws {
        let log = bottle.newLog("settings")
        try await run(["winecfg", "-v", bottle.settings.windowsVersion.rawValue], in: bottle, runtime: runtime, log: log)
        try await run([
            "reg", "add", #"HKCU\Software\Wine\Mac Driver"#,
            "/v", "RetinaMode", "/t", "REG_SZ", "/d", bottle.settings.retinaMode ? "y" : "n", "/f",
        ], in: bottle, runtime: runtime, log: log)
    }

    /// Launches a Windows file, picking the right Wine entry point for its type.
    static func launch(_ file: URL, arguments: [String] = [], in bottle: Bottle, runtime: WineRuntime) async throws -> Int32 {
        try installDXVK(in: bottle, runtime: runtime)
        let ext = file.pathExtension.lowercased()
        let args: [String]
        switch ext {
        case "msi": args = ["msiexec", "/i", file.path] + arguments
        case "bat", "cmd": args = ["cmd", "/c", file.path] + arguments
        case "lnk": args = ["start", "/wait", "/unix", file.path] + arguments
        default: args = [file.path] + arguments
        }
        return try await run(args, in: bottle, runtime: runtime, workingDirectory: file.deletingLastPathComponent(),
                             label: file.deletingPathExtension().lastPathComponent)
    }

    /// Runs Wine's prefix update with this runtime and installs its DXVK DLLs.
    /// Needed when a bottle moves to another engine.
    static func prepare(_ bottle: Bottle, runtime: WineRuntime) async throws {
        let status = try await run(["wineboot", "-u"], in: bottle, runtime: runtime)
        guard status == 0 else { throw DecanterError("wineboot failed (code \(status)). Check the bottle's log.") }
        _ = try? await Shell.run(runtime.wineserver, ["-w"],
                                 environment: environment(for: bottle, runtime: runtime))
        try installDXVK(in: bottle, runtime: runtime)
    }

    /// Copies DXVK into system32. Cheap, so it runs before every launch:
    /// a Wine prefix update would otherwise silently put Wine's own DLLs back.
    ///
    /// Only the 64-bit DLLs are used. 32-bit launchers built on Chromium
    /// (Black Desert's, for one) crash with 32-bit DXVK under Wine's WoW64,
    /// so 32-bit programs keep Wine's own Direct3D.
    static func installDXVK(in bottle: Bottle, runtime: WineRuntime) throws {
        guard let dxvk = runtime.dxvk else { return }
        let fm = FileManager.default
        let windows = bottle.driveC.appendingPathComponent("windows")

        let x64 = dxvk.appendingPathComponent("x64")
        let system32 = windows.appendingPathComponent("system32")
        if fm.fileExists(atPath: system32.path) {
            for name in dxvkDLLs {
                let dll = name + ".dll"
                guard fm.fileExists(atPath: x64.appendingPathComponent(dll).path) else { continue }
                let to = system32.appendingPathComponent(dll)
                try? fm.removeItem(at: to)
                try fm.copyItem(at: x64.appendingPathComponent(dll), to: to)
            }
        }

        // Remove 32-bit DXVK copies an earlier version installed, so Wine falls back to its builtin.
        let x32 = dxvk.appendingPathComponent("x32")
        let syswow64 = windows.appendingPathComponent("syswow64")
        for dll in (try? fm.contentsOfDirectory(atPath: x32.path)) ?? [] where dll.hasSuffix(".dll") {
            let installed = syswow64.appendingPathComponent(dll)
            if fm.contentsEqual(atPath: installed.path, andPath: x32.appendingPathComponent(dll).path) {
                try? fm.removeItem(at: installed)
            }
        }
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

    private static func append(_ text: String, to url: URL) {
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        guard let h = try? FileHandle(forWritingTo: url) else { return }
        h.seekToEndOfFile()
        h.write(Data(text.utf8))
        try? h.close()
    }
}
