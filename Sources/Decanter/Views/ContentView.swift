import SwiftUI

struct ContentView: View {
    @Environment(RuntimeManager.self) private var runtime
    @Environment(BottleStore.self) private var store
    @State private var selection: UUID?
    @State private var showingNewBottle = false

    var body: some View {
        if !runtime.isReady(.d3dmetal) {
            RuntimeSetupView()
        } else {
            NavigationSplitView {
                List(selection: $selection) {
                    ForEach(store.bottles) { bottle in
                        HStack {
                            Label(bottle.name, systemImage: "wineglass")
                            Spacer()
                            if store.busy.contains(bottle.id) {
                                ProgressView().controlSize(.small)
                            } else if store.running[bottle.id, default: 0] > 0 {
                                Circle().fill(.green).frame(width: 7, height: 7)
                            }
                        }
                        .tag(bottle.id)
                    }
                }
                .navigationSplitViewColumnWidth(min: 200, ideal: 230)
                .toolbar {
                    Button { showingNewBottle = true } label: {
                        Label("New Bottle", systemImage: "plus")
                    }
                    .help("New Bottle")
                }
            } detail: {
                if let id = selection, store.bottle(id) != nil {
                    BottleDetailView(bottleID: id)
                        .id(id)
                } else {
                    ContentUnavailableView {
                        Label(store.bottles.isEmpty ? "No Bottles Yet" : "Select a Bottle",
                              systemImage: "wineglass")
                    } description: {
                        Text("Each bottle is its own copy of Windows. Use one per game or launcher.")
                    } actions: {
                        Button("New Bottle") { showingNewBottle = true }
                    }
                }
            }
            .sheet(isPresented: $showingNewBottle) {
                NewBottleSheet { selection = $0 }
            }
            .alert("Something Went Wrong", isPresented: Binding(
                get: { store.lastError != nil },
                set: { if !$0 { store.lastError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.lastError ?? "")
            }
        }
    }
}
