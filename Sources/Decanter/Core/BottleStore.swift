import Foundation
import Observation

@MainActor
@Observable
final class BottleStore {
    private(set) var bottles: [Bottle] = []
    /// Bottles busy with setup work (creating, applying settings).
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

    func create(name: String, settings: BottleSettings, runtime: WineRuntime) async throws -> Bottle {
        var bottle = Bottle(name: name)
        bottle.settings = settings
        save(bottle)
        busy.insert(bottle.id)
        defer { busy.remove(bottle.id) }
        // On failure the bottle stays so its log can be read.
        try await Wine.initialize(bottle, runtime: runtime)
        try await Wine.applyPrefixSettings(bottle, runtime: runtime)
        return bottle
    }

    /// Saves new settings; re-applies them inside the prefix when needed.
    func update(_ bottle: Bottle, runtime: WineRuntime) {
        let old = self.bottle(bottle.id)
        save(bottle)
        guard let old,
              old.settings.windowsVersion != bottle.settings.windowsVersion
                || old.settings.retinaMode != bottle.settings.retinaMode
        else { return }
        Task {
            busy.insert(bottle.id)
            defer { busy.remove(bottle.id) }
            do { try await Wine.applyPrefixSettings(bottle, runtime: runtime) }
            catch { lastError = error.localizedDescription }
        }
    }

    func delete(_ bottle: Bottle, runtime: WineRuntime) async {
        await Wine.killAll(in: bottle, runtime: runtime)
        try? FileManager.default.removeItem(at: bottle.directory)
        bottles.removeAll { $0.id == bottle.id }
    }

    func launch(_ file: URL, arguments: [String] = [], in bottle: Bottle, runtime: WineRuntime) {
        running[bottle.id, default: 0] += 1
        Task {
            defer { running[bottle.id, default: 1] -= 1 }
            do { _ = try await Wine.launch(file, arguments: arguments, in: bottle, runtime: runtime) }
            catch { lastError = error.localizedDescription }
        }
    }

    func runTool(_ tool: String, in bottle: Bottle, runtime: WineRuntime) {
        running[bottle.id, default: 0] += 1
        Task {
            defer { running[bottle.id, default: 1] -= 1 }
            do { try await Wine.run([tool], in: bottle, runtime: runtime) }
            catch { lastError = error.localizedDescription }
        }
    }

    func killAll(in bottle: Bottle, runtime: WineRuntime) {
        Task { await Wine.killAll(in: bottle, runtime: runtime) }
    }
}
