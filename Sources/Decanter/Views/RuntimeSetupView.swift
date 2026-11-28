import SwiftUI

struct RuntimeSetupView: View {
    @Environment(RuntimeManager.self) private var runtime

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "wineglass")
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(.secondary)

            Text("Windows engine not installed")
                .font(.title2.weight(.semibold))

            Text("Decanter runs games with \(Engine.d3dmetal.spec.name): CodeWeavers' Wine plus Apple's D3DMetal for DirectX 11 and 12. It's a one-time download of about 230 MB.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 460)

            switch runtime.state(.d3dmetal) {
            case .downloading(let p):
                ProgressView(value: p) { Text("Downloading… \(Int(p * 100))%") }
                    .frame(width: 320)
            case .extracting:
                ProgressView { Text("Extracting…") }
            case .failed(let message):
                Text(message).foregroundStyle(.red).frame(maxWidth: 460)
                buttons
            default:
                buttons
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var buttons: some View {
        Button("Download") { runtime.download(.d3dmetal) }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
    }
}
