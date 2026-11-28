import SwiftUI

struct LogView: View {
    let bottle: Bottle
    @Environment(\.dismiss) private var dismiss
    @State private var files: [URL] = []
    @State private var selected: URL?
    @State private var text = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Run", selection: $selected) {
                    ForEach(files, id: \.self) { url in
                        Text(url.deletingPathExtension().lastPathComponent).tag(Optional(url))
                    }
                }
                .frame(maxWidth: 420)
                Spacer()
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                .disabled(text.isEmpty)
            }
            .padding(12)
            Divider()
            ScrollView {
                Text(text.isEmpty ? "The log is empty." : text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            Divider()
            HStack {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([selected ?? bottle.logs])
                }
                Button("Reload") { refresh() }
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
        .frame(width: 760, height: 520)
        .onAppear(perform: refresh)
        .onChange(of: selected) { load() }
    }

    private func refresh() {
        files = bottle.logFiles
        if selected == nil || !files.contains(selected!) { selected = files.first }
        load()
    }

    private func load() {
        guard let url = selected, let data = try? Data(contentsOf: url) else { text = ""; return }
        // Only the tail: game logs can get huge. MoltenVK's long feature dump is dropped.
        let raw = String(decoding: data.suffix(400_000), as: UTF8.self)
        text = raw.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { line in
                let t = line.trimmingCharacters(in: .whitespaces)
                return !(t.hasPrefix("VK_") || t.hasPrefix("[mvk-info]") && t.contains("extension"))
            }
            .joined(separator: "\n")
    }
}
