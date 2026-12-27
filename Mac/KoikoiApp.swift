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
            MacContentView()
                .environmentObject(store)
                .environmentObject(sync)
                .onChange(of: phase) { if $0 == .active { sync.run() } }
                .frame(minWidth: 940, minHeight: 620)
        }
        .windowToolbarStyle(.unifiedCompact)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新規ノート") { store.createNote() }
                    .keyboardShortcut("n", modifiers: .command)
            }
            CommandMenu("公開") {
                Button("タイトルをコピー") { store.copyTitle() }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
                Button("本文をコピー") { store.copyBody() }
                    .keyboardShortcut("b", modifiers: [.command, .shift])
                Button("X用にコピー") { store.copyForX() }
                    .keyboardShortcut("x", modifiers: [.command, .shift])
                Button("スレッド用にコピー") { store.copyThread() }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
            }
        }
    }
}
