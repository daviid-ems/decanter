import SwiftUI

struct LogView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                Text(text.isEmpty ? "The log is empty." : text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            Divider()
            HStack {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                Button("Reload") { reload() }
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
        .frame(width: 720, height: 480)
        .onAppear(perform: reload)
    }

    private func reload() {
        guard let data = try? Data(contentsOf: url) else { text = ""; return }
        // Only the tail: game logs can get huge.
        let tail = data.suffix(200_000)
        text = String(decoding: tail, as: UTF8.self)
    }
}
