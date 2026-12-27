import SwiftUI

@main
struct KoikoiApp: App {
    @StateObject private var store: NoteStore
    @StateObject private var sync: SyncManager
    @Environment(\.scenePhase) private var phase

    init() {
        let s = NoteStore()
        _store = StateObject(wrappedValue: s)
        _sync = StateObject(wrappedValue: SyncManager(store: s))
    }

    var body: some Scene {
        WindowGroup {
            iOSContentView()
                .environmentObject(store)
                .environmentObject(sync)
                .onChange(of: phase) { if $0 != .inactive { sync.run() } }
        }
    }
}
