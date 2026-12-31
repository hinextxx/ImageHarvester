import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var store: AppStore
    @State private var settingsPresented = false
    @State private var sidebar: Workspace? = .library
    #if os(macOS)
        @State private var columns: NavigationSplitViewVisibility = .automatic
        @State private var browsingColumns: NavigationSplitViewVisibility = .automatic
    #endif

    var body: some View {
        shell
            .task { await store.start() }
            .fileImporter(
                isPresented: $store.importPresented,
                allowedContentTypes: [.zip, UTType(filenameExtension: "cbz") ?? .archive],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls): Task { await store.importArchives(urls) }
                case .failure(let error): store.error = error.localizedDescription
                }
            }
            .alert(
                "Could Not Complete the Action",
                isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })
            ) {
                Button("OK") { store.error = nil }
            } message: {
                Text(store.error ?? "")
            }
            #if os(macOS)
                .safeAreaInset(edge: .top, spacing: 0) {
                    if store.updates.restartPending {
                        PendingUpdateView(store: store)
                        .padding(.horizontal, 16).padding(.vertical, 10).background(.bar)
                    }
                }
                .onChange(of: store.readerItem != nil) { _, reading in
                    if reading {
                        browsingColumns = columns
                        columns = .detailOnly
                    } else {
                        columns = browsingColumns
                    }
                }
            #endif
    }

    @ViewBuilder private var shell: some View {
        #if os(macOS)
            NavigationSplitView(columnVisibility: $columns) {
                List(Workspace.allCases, selection: $sidebar) { destination in
                    Label(destination.rawValue, systemImage: destination.symbol).tag(destination)
                }
                .listStyle(.sidebar)
                .navigationTitle("ImageHarvester")
                .navigationSplitViewColumnWidth(min: 170, ideal: 200, max: 260)
                .safeAreaInset(edge: .bottom) {
                    HStack {
                        Spacer()
                        SettingsLink { Label("Settings", systemImage: "gearshape") }
                            .labelStyle(.iconOnly).buttonStyle(.plain).help("Settings (⌘,)")
                    }.padding(16)
                }
            } detail: {
                workspaceStack(store.workspace).id(store.workspace)
            }
            .frame(minWidth: 680, minHeight: 500)
            .onAppear { sidebar = store.workspace }
            .onChange(of: sidebar) { _, value in
                if let value {
                    store.workspace = value
                }
            }
            .onChange(of: store.workspace) { _, value in sidebar = value }
        #else
            TabView(selection: $store.workspace) {
                ForEach(Workspace.allCases) { workspace in
                    workspaceStack(workspace)
                        .tabItem { Label(workspace.rawValue, systemImage: workspace.symbol) }.tag(workspace)
                }
            }
            .sheet(isPresented: $settingsPresented) {
                SettingsSheet(store: store)
            }
        #endif
    }

    @ViewBuilder private func destination(_ workspace: Workspace) -> some View {
        switch workspace {
        case .library: LibraryView(store: store)
        case .capture: CaptureView(store: store)
        case .downloads: DownloadsView(store: store)
        }
    }

    private func workspaceStack(_ workspace: Workspace) -> some View {
        NavigationStack {
            destination(workspace)
                #if os(iOS)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Settings", systemImage: "gearshape") { settingsPresented = true }
                        }
                    }
                #endif
                .navigationDestination(
                    isPresented: Binding(
                        get: { store.workspace == workspace && store.readerItem != nil },
                        set: { if !$0, store.workspace == workspace { store.readerItem = nil } })
                ) {
                    if let id = store.readerItem?.id, let item = store.items.first(where: { $0.id == id }),
                        let url = store.fileURL(item)
                    {
                        ReaderView(item: item, url: url) {
                            store.savePage(item.id, location: $0, scrollFraction: $1, readingURL: url)
                        } toggleBookmark: {
                            store.toggleBookmark(item.id, page: $0)
                        } opened: {
                            store.markOpened(item.id, readingURL: url)
                        }
                        .id(url)
                    }
                }
        }
    }
}
