import FlatpageCore
import SwiftUI

@main
struct FlatpageiOSApp: App {
    @StateObject private var store = IOSLibraryStore()

    var body: some Scene {
        WindowGroup {
            TabView {
                IOSReaderView(store: store)
                    .tabItem { Label("Books", systemImage: "book.closed") }
                IOSWriterView(store: store)
                    .tabItem { Label("Notes", systemImage: "doc.text") }
                IOSNotebookView(store: store)
                    .tabItem { Label("Notebook", systemImage: "pencil.and.outline") }
                IOSSettingsAndShortcutsView(store: store)
                    .tabItem { Label("Paper", systemImage: "slider.horizontal.3") }
            }
            .modifier(IOSPaperOverlayModifier(config: store.config, enabled: store.isEnabled))
        }
    }
}
