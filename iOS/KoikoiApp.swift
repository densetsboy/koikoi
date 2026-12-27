import SwiftUI

@main
struct KoikoiApp: App {
    @StateObject private var store = NoteStore()
    var body: some Scene {
        WindowGroup { iOSContentView().environmentObject(store) }
    }
}
