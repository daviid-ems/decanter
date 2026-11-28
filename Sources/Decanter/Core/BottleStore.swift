import Foundation
import Observation

@MainActor
@Observable
final class BottleStore {
    private(set) var bottles: [Bottle] = []
    /// Bottles busy with setup work (creating, applying settings, switching engines).
    private(set) var busy: Set<UUID> = []
    /// How many programs Decanter launched are still running, per bottle.
    private(set) var running: [UUID: Int] = [:]
    var lastError: String?

    init() { load() }

    func bottle(_ id: UUID) -> Bottle? { bottles.first { $0.id == id } }

    func load() {
        let fm = FileManager.default
        let dirs = (try? fm.contentsOfDirectory(at: Paths.bottles, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        bottles = dirs.compactMap { dir in
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("bottle.json")) else { return nil }
            return try? decoder.decode(Bottle.self, from: data)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func save(_ bottle: Bottle) {
        Paths.ensure(bottle.directory)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(bottle) {
            try? data.write(to: bottle.metadataFile, options: .atomic)
        }
        if let i = bottles.firstIndex(where: { $0.id == bottle.id }) {
            bottles[i] = bottle
        } else {
            bottles.append(bottle)
            bottles.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    /// The runtime a bottle's engine needs, or nil (with an error shown) if it isn't installed yet.
    private func runtime(for bottle: Bottle, _ runtimes: RuntimeManager) -> WineRuntime? {
        let engine = bottle.settings.engine
        guard runtimes.isReady(engine) else {
            lastError = "The \(engine.label) engine isn't installed yet. Download it in the bottle's settings."
            return nil
        }
        return runtimes.runtime(engine)
    }

    func create(name: String, settings: BottleSettings, runtimes: RuntimeManager) async throws -> Bottle {
        var bottle = Bottle(name: name)
        bottle.settings = settings
        guard runtimes.isReady(settings.engine) else {
            throw DecanterError("The \(settings.engine.label) engine isn't installed yet.")
        }
        let runtime = runtimes.runtime(settings.engine)
        save(bottle)
        busy.insert(bottle.id)
        defer { busy.remove(bottle.id) }
        // On failure the bottle stays so its log can be read.
        try await Wine.initialize(bottle, runtime: runtime)
        try await Wine.applyPrefixSettings(bottle, runtime: runtime)
        return bottle
    }

    /// Saves new settings and applies whatever has to change inside the prefix.
    func update(_ bottle: Bottle, runtimes: RuntimeManager) {
        guard let old = self.bottle(bottle.id) else { return }
        save(bottle)

        let engineChanged = old.settings.engine != bottle.settings.engine
        let prefixChanged = old.settings.windowsVersion != bottle.settings.windowsVersion
            || old.settings.retinaMode != bottle.settings.retinaMode
        guard engineChanged || prefixChanged else { return }

        Task {
            busy.insert(bottle.id)
            defer { busy.remove(bottle.id) }
            do {
                if engineChanged {
                    // Two Wine versions can't share a running wineserver.
                    if runtimes.isReady(old.settings.engine) {
                        await Wine.killAll(in: old, runtime: runtimes.runtime(old.settings.engine))
                    }
                    // A missing engine gets prepared once it has been downloaded.
                    guard runtimes.isReady(bottle.settings.engine) else { return }
                    try await Wine.prepare(bottle, runtime: runtimes.runtime(bottle.settings.engine))
                }
                if prefixChanged, let runtime = runtime(for: bottle, runtimes) {
                    try await Wine.applyPrefixSettings(bottle, runtime: runtime)
                }
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    /// Called once an engine finishes downloading for a bottle that already uses it.
    func engineInstalled(for bottle: Bottle, runtimes: RuntimeManager) {
        guard runtimes.isReady(bottle.settings.engine) else { return }
        Task {
            busy.insert(bottle.id)
            defer { busy.remove(bottle.id) }
            do { try await Wine.prepare(bottle, runtime: runtimes.runtime(bottle.settings.engine)) }
            catch { lastError = error.localizedDescription }
        }
    }

    func delete(_ bottle: Bottle, runtimes: RuntimeManager) async {
        for engine in Engine.allCases where runtimes.isReady(engine) {
            await Wine.killAll(in: bottle, runtime: runtimes.runtime(engine))
        }
        try? FileManager.default.removeItem(at: bottle.directory)
        bottles.removeAll { $0.id == bottle.id }
    }

    func launch(_ file: URL, arguments: [String] = [], in bottle: Bottle, runtimes: RuntimeManager) {
        guard let runtime = runtime(for: bottle, runtimes) else { return }
        running[bottle.id, default: 0] += 1
        Task {
            defer { running[bottle.id, default: 1] -= 1 }
            do { _ = try await Wine.launch(file, arguments: arguments, in: bottle, runtime: runtime) }
            catch { lastError = error.localizedDescription }
        }
    }

    func runTool(_ tool: String, in bottle: Bottle, runtimes: RuntimeManager) {
        guard let runtime = runtime(for: bottle, runtimes) else { return }
        running[bottle.id, default: 0] += 1
        Task {
            defer { running[bottle.id, default: 1] -= 1 }
            do { try await Wine.run([tool], in: bottle, runtime: runtime) }
            catch { lastError = error.localizedDescription }
        }
    }

    func killAll(in bottle: Bottle, runtimes: RuntimeManager) {
        Task {
            for engine in Engine.allCases where runtimes.isReady(engine) {
                await Wine.killAll(in: bottle, runtime: runtimes.runtime(engine))
            }
        }
    }
}
