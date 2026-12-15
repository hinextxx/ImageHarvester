import HarvesterCore
import SwiftUI

@main
struct ImageHarvesterApp: App {
    @State private var store = AppStore()
    private var scheme: ColorScheme? {
        store.preferences.appearance == .light
            ? .light : store.preferences.appearance == .dark ? .dark : nil
    }

    var body: some Scene {
        #if os(macOS)
            Window("Image Harvester", id: "main") {
                ContentView(store: store).preferredColorScheme(scheme)
            }
            .defaultSize(width: 1120, height: 780)
            .commands {
                WorkspaceCommands(store: store)
                SidebarCommands()
                ReaderCommands()
            }
            Settings {
                SettingsView(store: store)
                    .frame(
                        minWidth: 520, idealWidth: 560, maxWidth: 680,
                        minHeight: 440, idealHeight: 500
                    )
                    .preferredColorScheme(scheme)
            }
            .defaultSize(width: 560, height: 500)
            WindowGroup("Reader", id: "reader", for: UUID.self) { $id in
                NavigationStack {
                    if let item = store.items.first(where: { $0.id == id }), let url = store.fileURL(item) {
                        ReaderView(item: item, url: url, embedded: false) {
                            store.savePage(item.id, page: $0, scrollFraction: $1)
                        } toggleBookmark: {
                            store.toggleBookmark(item.id, page: $0)
                        }
                        .onAppear { store.markOpened(item.id) }
                    } else {
                        ContentUnavailableView("Archive Unavailable", systemImage: "book.closed")
                    }
                }
                .preferredColorScheme(scheme)
            }
            .defaultSize(width: 1000, height: 780)
        #else
            WindowGroup("Image Harvester") {
                ContentView(store: store).preferredColorScheme(scheme)
            }
        #endif
    }
}
