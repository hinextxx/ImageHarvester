import HarvesterCore
import SwiftUI

@main
struct ImageHarvesterApp: App {
    @State private var store = AppStore()
    #if os(macOS)
        @State private var settingsPlacement = SettingsWindowPlacement()
    #endif
    private var scheme: ColorScheme? {
        store.preferences.appearance == .light
            ? .light : store.preferences.appearance == .dark ? .dark : nil
    }

    var body: some Scene {
        #if os(macOS)
            Window("ImageHarvester", id: "main") {
                ContentView(store: store).preferredColorScheme(scheme)
                    .background(SceneWindowReader { settingsPlacement.mainWindow = $0 })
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
                    .background(SceneWindowReader { settingsPlacement.attach($0) })
            }
            .defaultSize(width: 560, height: 500)
            WindowGroup("Reader", id: "reader", for: UUID.self) { $id in
                NavigationStack {
                    if let item = store.items.first(where: { $0.id == id }), let url = store.fileURL(item) {
                        ReaderView(item: item, url: url, embedded: false) {
                            store.savePage(item.id, location: $0, scrollFraction: $1, readingURL: url)
                        } toggleBookmark: {
                            store.toggleBookmark(item.id, page: $0)
                        } opened: {
                            store.markOpened(item.id, readingURL: url)
                        }
                        .id(url)
                    } else {
                        ContentUnavailableView("Archive Unavailable", systemImage: "book.closed")
                    }
                }
                .preferredColorScheme(scheme)
            }
            .defaultSize(width: 1000, height: 780)
        #else
            WindowGroup("ImageHarvester") {
                ContentView(store: store).preferredColorScheme(scheme)
            }
        #endif
    }
}
