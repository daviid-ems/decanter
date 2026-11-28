import SwiftUI

struct NewBottleSheet: View {
    var onCreated: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(RuntimeManager.self) private var runtime
    @Environment(BottleStore.self) private var store
    @State private var name = ""
    @State private var settings = BottleSettings()
    @State private var working = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New Bottle").font(.title3.weight(.semibold))

            Form {
                TextField("Name", text: $name, prompt: Text("Steam, Elden Ring…"))
                Picker("Windows", selection: $settings.windowsVersion) {
                    ForEach(WindowsVersion.allCases) { Text($0.label).tag($0) }
                }
                Picker("Graphics", selection: $settings.engine) {
                    ForEach(Engine.allCases) { Text($0.label).tag($0) }
                }
            }
            .disabled(working)

            if working {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(progressText)
                        .foregroundStyle(.secondary)
                }
            }
            if let error {
                Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(working)
                Button("Create") { create() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(working || trimmedName.isEmpty)
            }
        }
        .padding(22)
        .frame(width: 440)
    }

    private var progressText: String {
        switch runtime.state(settings.engine) {
        case .downloading(let p): "Downloading \(settings.engine.label)… \(Int(p * 100))%"
        case .extracting: "Installing \(settings.engine.label)…"
        default: "Setting up Windows in this bottle. The first time takes about a minute."
        }
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func create() {
        working = true
        error = nil
        Task {
            do {
                // Fetch the engine first if this is the first bottle that uses it.
                if !runtime.isReady(settings.engine) {
                    runtime.download(settings.engine)
                    while true {
                        switch runtime.state(settings.engine) {
                        case .ready: break
                        case .failed(let message): throw DecanterError(message)
                        default:
                            try await Task.sleep(for: .milliseconds(300))
                            continue
                        }
                        break
                    }
                }
                let bottle = try await store.create(name: trimmedName, settings: settings, runtimes: runtime)
                onCreated(bottle.id)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            working = false
        }
    }
}
