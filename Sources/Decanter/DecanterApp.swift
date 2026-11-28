import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct DecanterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var runtime = RuntimeManager()
    @State private var store = BottleStore()

    var body: some Scene {
        WindowGroup("Decanter") {
            ContentView()
                .environment(runtime)
                .environment(store)
                .frame(minWidth: 880, minHeight: 580)
        }
    }
}
