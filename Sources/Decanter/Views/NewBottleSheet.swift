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
            }
            .disabled(working)

            if working {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Setting up Windows in this bottle. The first time takes about a minute.")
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

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func create() {
        working = true
        error = nil
        Task {
            do {
                let bottle = try await store.create(name: trimmedName, settings: settings, runtime: runtime.runtime)
                onCreated(bottle.id)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            working = false
        }
    }
}
