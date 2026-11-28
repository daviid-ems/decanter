import SwiftUI

struct BottleDetailView: View {
    let bottleID: UUID

    @Environment(RuntimeManager.self) private var runtime
    @Environment(BottleStore.self) private var store
    @State private var pickingToRun = false
    @State private var pickingToPin = false
    @State private var showingLog = false
    @State private var confirmingDelete = false
    @State private var shortcuts: [URL] = []
    @State private var dropTargeted = false

    var body: some View {
        if let bottle = store.bottle(bottleID) {
            content(bottle)
        }
    }

    private func content(_ bottle: Bottle) -> some View {
        Form {
            Section {
                HStack(spacing: 10) {
                    Button { pickingToRun = true } label: { Label("Run .exe…", systemImage: "play.fill") }
                    Button { pickingToPin = true } label: { Label("Add Program…", systemImage: "pin") }
                    Button { NSWorkspace.shared.open(bottle.driveC) } label: { Label("Open C:", systemImage: "folder") }
                    Spacer()
                    if store.busy.contains(bottle.id) {
                        ProgressView().controlSize(.small)
                        Text("Applying…").foregroundStyle(.secondary).font(.callout)
                    } else if store.running[bottle.id, default: 0] > 0 {
                        Text("Running").foregroundStyle(.green).font(.callout)
                    }
                }
                Text("You can also drop an .exe, .msi or .lnk here to run it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("Programs") {
                if bottle.programs.isEmpty && shortcuts.isEmpty {
                    Text("Install something (the Steam installer, for example) and its shortcuts will show up here.")
                        .foregroundStyle(.secondary)
                }
                ForEach(bottle.programs) { program in
                    programRow(name: program.name, detail: program.path, systemImage: "pin.fill") {
                        store.launch(URL(fileURLWithPath: program.path),
                                     arguments: splitArguments(program.arguments),
                                     in: bottle, runtimes: runtime)
                    }
                    .contextMenu {
                        Button("Remove") {
                            var b = bottle
                            b.programs.removeAll { $0.id == program.id }
                            store.save(b)
                        }
                    }
                }
                ForEach(shortcuts, id: \.self) { url in
                    programRow(name: url.deletingPathExtension().lastPathComponent,
                               detail: "Start Menu", systemImage: "arrow.up.forward.app") {
                        store.launch(url, in: bottle, runtimes: runtime)
                    }
                }
            }

            Section {
                Picker("Graphics", selection: binding(bottle, \.settings.engine)) {
                    ForEach(Engine.allCases) { Text($0.label).tag($0) }
                }
                engineStatus(bottle)
                if bottle.settings.engine == .dxvk {
                    Toggle("VSync", isOn: binding(bottle, \.settings.vsync))
                }
            } header: {
                Text("Graphics")
            } footer: {
                Text("D3DMetal suits most DirectX 11 and 12 games. If a game shows a black screen, try DXVK, and if it still hangs, turn VSync off.")
            }

            Section("Settings") {
                Picker("Windows", selection: binding(bottle, \.settings.windowsVersion)) {
                    ForEach(WindowsVersion.allCases) { Text($0.label).tag($0) }
                }
                Picker("Sync", selection: binding(bottle, \.settings.sync)) {
                    ForEach(SyncMode.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Advertise AVX (needed by many recent games)", isOn: binding(bottle, \.settings.advertiseAVX))
                Toggle("Retina Mode", isOn: binding(bottle, \.settings.retinaMode))
                Toggle("DXR Ray Tracing (M3 or later)", isOn: binding(bottle, \.settings.dxr))
                Toggle("Metal HUD (FPS)", isOn: binding(bottle, \.settings.metalHUD))
            }

            Section("Tools") {
                HStack {
                    Button("Wine Configuration") { store.runTool("winecfg", in: bottle, runtimes: runtime) }
                    Button("Regedit") { store.runTool("regedit", in: bottle, runtimes: runtime) }
                    Button("View Log") { showingLog = true }
                    Spacer()
                    Button("Stop All") { store.killAll(in: bottle, runtimes: runtime) }
                }
                Button("Delete Bottle…", role: .destructive) { confirmingDelete = true }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(bottle.name)
        .onAppear { shortcuts = Wine.startMenuShortcuts(in: bottle) }
        .onChange(of: store.running[bottle.id, default: 0]) { shortcuts = Wine.startMenuShortcuts(in: bottle) }
        .onChange(of: runtime.state(bottle.settings.engine)) { _, state in
            if state == .ready { store.engineInstalled(for: bottle, runtimes: runtime) }
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.accentColor, lineWidth: 3)
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            store.launch(url, in: bottle, runtimes: runtime)
            return true
        } isTargeted: { dropTargeted = $0 }
        .fileImporter(isPresented: $pickingToRun, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result { store.launch(url, in: bottle, runtimes: runtime) }
        }
        .fileImporter(isPresented: $pickingToPin, allowedContentTypes: [.item]) { result in
            guard case .success(let url) = result else { return }
            var b = bottle
            b.programs.append(PinnedProgram(name: url.deletingPathExtension().lastPathComponent, path: url.path))
            store.save(b)
        }
        .sheet(isPresented: $showingLog) { LogView(bottle: bottle) }
        .confirmationDialog("Delete “\(bottle.name)”?", isPresented: $confirmingDelete) {
            Button("Delete Bottle and Everything Installed", role: .destructive) {
                Task { await store.delete(bottle, runtimes: runtime) }
            }
        } message: {
            Text("Its C: drive and everything installed on it will be deleted. This can't be undone.")
        }
    }

    @ViewBuilder
    private func engineStatus(_ bottle: Bottle) -> some View {
        let engine = bottle.settings.engine
        switch runtime.state(engine) {
        case .ready:
            EmptyView()
        case .downloading(let p):
            ProgressView(value: p) { Text("Downloading \(engine.label)… \(Int(p * 100))%") }
        case .extracting:
            HStack { ProgressView().controlSize(.small); Text("Installing \(engine.label)…").foregroundStyle(.secondary) }
        case .failed(let message):
            HStack {
                Text(message).foregroundStyle(.red)
                Spacer()
                Button("Retry") { runtime.download(engine) }
            }
        case .missing:
            HStack {
                Text("\(engine.spec.name) isn't installed yet (about 250 MB).").foregroundStyle(.secondary)
                Spacer()
                Button("Download") { runtime.download(engine) }
            }
        }
    }

    private func programRow(name: String, detail: String, systemImage: String, run: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage).foregroundStyle(.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Button(action: run) {
                Label("Play", systemImage: "play.fill")
                    .font(.body.weight(.semibold))
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(.vertical, 4)
    }

    private func binding<T>(_ bottle: Bottle, _ keyPath: WritableKeyPath<Bottle, T>) -> Binding<T> {
        Binding(
            get: { store.bottle(bottle.id)?[keyPath: keyPath] ?? bottle[keyPath: keyPath] },
            set: { value in
                guard var b = store.bottle(bottle.id) else { return }
                b[keyPath: keyPath] = value
                store.update(b, runtimes: runtime)
            }
        )
    }

    private func splitArguments(_ text: String) -> [String] {
        text.split(separator: " ").map(String.init)
    }
}
