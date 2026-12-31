import HarvesterCore
import SwiftUI

struct LibraryView: View {
    @Bindable var store: AppStore
    var loadImage: LibraryCoverLoader = { try await ImagePipeline.shared.cover($0) }
    @State private var search = ""
    @State private var favoritesOnly = false
    @State private var readingStatus: ReadingStatus?
    @State private var renaming: HarvesterCore.LibraryItem?
    @State private var draftTitle = ""
    @State private var sort = LibraryQuery.Sort.recent
    @SceneStorage("library.coverSize") private var coverSize = LibraryCoverSize.medium.rawValue
    @State private var selection: Set<UUID> = []
    @State private var selecting = false
    @State private var deleting: [HarvesterCore.LibraryItem] = []
    @State private var isDeleting = false
    @ScaledMetric(relativeTo: .body) private var gridScale = 1.0
    #if os(macOS)
        @Environment(\.openWindow) private var openWindow
    #endif

    private var query: LibraryQuery {
        LibraryQuery(
            search: search, favoritesOnly: favoritesOnly, sort: sort, readingStatus: readingStatus)
    }
    private var visible: [HarvesterCore.LibraryItem] { query.items(from: store.items) }
    private var selected: [HarvesterCore.LibraryItem] { query.selected(from: store.items, ids: selection) }
    private var selectedURLs: [URL] { selected.compactMap(store.fileURL) }
    private var size: LibraryCoverSize { LibraryCoverSize(rawValue: coverSize) ?? .medium }
    private var allFavorites: Bool { !selected.isEmpty && selected.allSatisfy(\.favorite) }
    private var countLabel: String {
        if !selected.isEmpty { return "\(selected.count) selected" }
        return visible.count == 1 ? "1 archive" : "\(visible.count) archives"
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Library")
            .searchable(text: $search, prompt: "Search your library")
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if store.isImporting {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Importing archives…").font(.callout)
                        Spacer()
                    }.padding().background(.bar)
                }
                #if os(macOS)
                    Text(countLabel).font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 8).background(.bar)
                #endif
            }
            .toolbar { libraryToolbar }
            .onChange(of: visible.map(\.id)) { _, ids in selection.formIntersection(ids) }
            .onDisappear {
                if store.readerItem == nil {
                    selecting = false
                    selection = []
                }
            }
            .alert(
                "Rename Archive",
                isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
                presenting: renaming
            ) { archive in
                TextField("Title", text: $draftTitle)
                Button("Cancel", role: .cancel) {}
                Button("Rename") { store.renameArchive(archive.id, to: draftTitle) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(ArchiveTitle.normalized(draftTitle) == nil)
            }
            .confirmationDialog(
                deleting.count == 1 ? "Delete this archive?" : "Delete \(deleting.count) archives?",
                isPresented: Binding(get: { !deleting.isEmpty }, set: { if !$0 { deleting = [] } }),
                titleVisibility: .visible
            ) {
                Button(deleting.count == 1 ? "Delete App's Copy" : "Delete App's Copies", role: .destructive)
                {
                    let ids = Set(deleting.map(\.id))
                    deleting = []
                    isDeleting = true
                    Task {
                        await store.remove(ids: ids)
                        isDeleting = false
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    "Only copies in this native library will be permanently deleted. Imported originals are not changed."
                )
            }
    }

    @ViewBuilder private var content: some View {
        if !store.isReady {
            WorkspaceLoadView(store: store)
        } else if store.items.isEmpty {
            ContentUnavailableView {
                Label("Your images, collected", systemImage: "books.vertical")
            } description: {
                Text("Import a ZIP or CBZ to start reading,\nor capture images from a webpage.")
            } actions: {
                Button("Import Archive…", systemImage: "plus") { store.importPresented = true }
                    .buttonStyle(.borderedProminent).disabled(!store.isReady || store.isImporting)
                Button("New Capture") { store.showCapture() }.buttonStyle(.bordered)
            }
        } else if visible.isEmpty {
            if readingStatus != nil || !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ContentUnavailableView {
                    Label("No Matching Archives", systemImage: "magnifyingglass")
                } description: {
                    Text("Try another title or clear the filters.")
                } actions: {
                    Button("Clear Filters") {
                        search = ""
                        favoritesOnly = false
                        readingStatus = nil
                    }
                }
            } else {
                ContentUnavailableView {
                    Label("No Favorites Yet", systemImage: "heart")
                } description: {
                    Text("Favorite an archive to find it here.")
                } actions: {
                    Button("Show All Archives") { favoritesOnly = false }
                }
            }
        } else if let root = store.root {
            #if os(macOS)
                MacLibraryGrid(
                    items: visible, root: root, coverSize: size, selection: $selection,
                    loadImage: loadImage, open: { store.readerItem = $0 },
                    favorite: favorite, rename: rename, markRead: markRead,
                    delete: { if !isDeleting { deleting = $0 } })
            #else
                mobileGrid
            #endif
        }
    }

    @ToolbarContentBuilder private var libraryToolbar: some ToolbarContent {
        #if os(macOS)
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Read", systemImage: "book") { store.readerItem = selected.first }
                    .disabled(selected.count != 1).help("Read selected archive")
                favoriteButton
                ShareLink(items: selectedURLs).disabled(selected.isEmpty).help("Share selected archives")
                deleteButton
            }
        #else
            ToolbarItem(placement: .primaryAction) {
                Button(selecting ? "Done" : "Select") {
                    selecting.toggle()
                    selection = []
                }.disabled(store.items.isEmpty)
            }
            if selecting {
                ToolbarItemGroup(placement: .bottomBar) {
                    ShareLink(items: selectedURLs).disabled(selected.isEmpty)
                    Spacer()
                    Text(countLabel).font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                    favoriteButton
                    deleteButton
                }
            }
        #endif
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                #if os(macOS)
                    Button("Open in New Window", systemImage: "macwindow") {
                        if let item = selected.first { openWindow(id: "reader", value: item.id) }
                    }.disabled(selected.count != 1)
                    Divider()
                #endif
                #if os(iOS)
                    if selecting {
                        Button("Select All") { selection = Set(visible.map(\.id)) }
                        Button("Deselect All") { selection = [] }.disabled(selection.isEmpty)
                        Divider()
                    }
                #endif
                if !selected.isEmpty {
                    archiveActions(selected)
                    Divider()
                }
                Picker("Reading Status", selection: $readingStatus) {
                    Text("All").tag(nil as ReadingStatus?)
                    ForEach(ReadingStatus.allCases, id: \.self) { status in
                        Text(status.rawValue).tag(Optional(status))
                    }
                }
                Picker("Sort by", selection: $sort) {
                    ForEach(LibraryQuery.Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Picker("Cover Size", selection: $coverSize) {
                    ForEach(LibraryCoverSize.allCases, id: \.self) { Text($0.rawValue).tag($0.rawValue) }
                }
                Toggle("Favorites Only", isOn: $favoritesOnly)
            } label: {
                Label(
                    "Library Options",
                    systemImage: readingStatus == nil
                        ? "ellipsis.circle" : "line.3.horizontal.decrease.circle.fill"
                )
            }.help("Sort, filter and resize covers")
            Button("Import Archive", systemImage: "plus") { store.importPresented = true }
                .disabled(!store.isReady || store.isImporting)
        }
    }

    @ViewBuilder private func archiveActions(_ items: [HarvesterCore.LibraryItem]) -> some View {
        if items.count == 1, let item = items.first {
            Button("Rename…", systemImage: "pencil") { rename(item) }
        }
        if items.contains(where: { $0.readingStatus != .read }) {
            Button("Mark as Read", systemImage: "checkmark.circle") { markRead(true, items) }
        }
        if items.contains(where: { $0.readingStatus != .unread }) {
            Button("Mark as Unread", systemImage: "circle") { markRead(false, items) }
        }
    }

    private func rename(_ item: HarvesterCore.LibraryItem) {
        guard !isDeleting else { return }
        draftTitle = item.title
        renaming = item
    }

    private func markRead(_ read: Bool, _ items: [HarvesterCore.LibraryItem]) {
        guard !isDeleting else { return }
        store.setRead(read, ids: Set(items.map(\.id)))
    }

    private var favoriteButton: some View {
        Button(
            allFavorites ? "Remove from Favorites" : "Add to Favorites",
            systemImage: allFavorites ? "heart.fill" : "heart"
        ) { favorite(selected) }
        .disabled(selected.isEmpty || isDeleting)
        .help(allFavorites ? "Remove selected archives from favorites" : "Favorite selected archives")
    }

    private var deleteButton: some View {
        Button("Delete from Library…", systemImage: "trash", role: .destructive) { deleting = selected }
            .disabled(selected.isEmpty || isDeleting).help("Delete selected app-owned copies")
    }

    private func favorite(_ items: [HarvesterCore.LibraryItem]) {
        store.setFavorite(!items.allSatisfy(\.favorite), ids: Set(items.map(\.id)))
    }

    #if os(iOS)
        private var mobileGrid: some View {
            GeometryReader { geometry in
                ScrollView {
                    LazyVGrid(
                        columns: [
                            GridItem(
                                .adaptive(
                                    minimum: min(size.width * gridScale, max(1, geometry.size.width - 32))),
                                spacing: 16, alignment: .bottom)
                        ],
                        alignment: .leading, spacing: 20
                    ) {
                        ForEach(visible) { item in
                            if let url = store.fileURL(item) {
                                Button {
                                    if selecting {
                                        if !selection.insert(item.id).inserted { selection.remove(item.id) }
                                    } else {
                                        store.readerItem = item
                                    }
                                } label: {
                                    LibraryCover(
                                        item: item, url: url, selected: selection.contains(item.id),
                                        selectionMode: selecting, loadImage: loadImage)
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint(selecting ? "Toggle selection" : "Read archive")
                                .accessibilityAddTraits(selection.contains(item.id) ? .isSelected : [])
                                .contextMenu {
                                    Button("Read", systemImage: "book") { store.readerItem = item }
                                    archiveActions([item])
                                    Button(
                                        item.favorite ? "Remove from Favorites" : "Add to Favorites",
                                        systemImage: "heart"
                                    ) { favorite([item]) }
                                    ShareLink(item: url)
                                    Divider()
                                    Button("Delete from Library…", systemImage: "trash", role: .destructive) {
                                        deleting = [item]
                                    }.disabled(isDeleting)
                                }
                            }
                        }
                    }.padding(16)
                    Text(visible.count == 1 ? "1 archive" : "\(visible.count) archives")
                        .font(.footnote).foregroundStyle(.secondary).padding(.bottom)
                }
            }
        }
    #endif
}
