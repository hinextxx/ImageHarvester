import HarvesterCore
import SwiftUI

struct ReaderView: View {
    let item: HarvesterCore.LibraryItem
    let url: URL
    let savePage: (ReaderLocation, Double?) -> Void
    let opened: () -> Void
    let toggleBookmark: (Int) -> Void
    let embedded: Bool
    let loadContent: ReaderContentLoader
    @Environment(\.dismiss) private var dismiss
    #if os(macOS)
        @Environment(\.dismissWindow) private var dismissWindow
    #endif
    @State private var reader = ReaderStore()
    @State private var page: Int
    @State private var scrollFraction: Double
    @State private var mode: ReadingMode
    @State private var direction: ReadingDirection
    @State private var bookmarks: Set<Int>
    @State private var scrollRequest = UUID()
    @State private var zoom = 1.0
    @State private var inspector = false
    @State private var jumpPresented = false
    @State private var openAttempt = 0
    @State private var pageAttempt = 0
    private var location: ReaderLocation {
        ReaderLocation(page: page, count: reader.pageCount, mode: mode, direction: direction)
    }
    private var loadID: String { "\(reader.isOpen)-\(mode)-\(location.pages)-\(pageAttempt)" }

    init(
        item: HarvesterCore.LibraryItem, url: URL,
        loadContent: @escaping ReaderContentLoader = ReaderContent.archive,
        embedded: Bool = true,
        savePage: @escaping (ReaderLocation, Double?) -> Void,
        toggleBookmark: @escaping (Int) -> Void = { _ in },
        opened: @escaping () -> Void = {}
    ) {
        self.item = item
        self.url = url
        self.savePage = savePage
        self.opened = opened
        self.toggleBookmark = toggleBookmark
        self.embedded = embedded
        self.loadContent = loadContent
        _mode = State(initialValue: item.lastScrollFraction == nil ? .single : .continuous)
        _direction = State(initialValue: item.lastReadingDirection)
        _bookmarks = State(initialValue: item.bookmarks)
        _page = State(initialValue: max(0, item.lastPage))
        _scrollFraction = State(initialValue: min(1, max(0, item.lastScrollFraction ?? 0)))
    }

    var body: some View {
        Group {
            canvas
                .opacity(reader.loading ? 0.35 : 1)
                .allowsHitTesting(!reader.loading && reader.error == nil)
                .overlay { status }
                .navigationTitle(item.title)
                #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar(.hidden, for: .tabBar)
                #endif
                .toolbar { readerToolbar }
                .inspector(isPresented: $inspector) {
                    ReaderInspector(
                        item: item, url: url, location: location, zoom: zoom,
                        bookmarks: bookmarks, presented: $inspector
                    )
                    .inspectorColumnWidth(min: 240, ideal: 280, max: 340)
                }
        }
        #if os(macOS)
            .navigationBarBackButtonHidden()
            .onReceive(NotificationCenter.default.publisher(for: SoftwareUpdates.saveReadingPositions)) { _ in
                savePosition()
            }
            .frame(minWidth: 440, minHeight: 400)
            .focusedSceneValue(
                \.readerActions,
                ReaderActions(
                    location: location, ready: reader.isOpen && !reader.loading, zoom: zoom,
                    previous: previous, next: next, jump: { jumpPresented = true },
                    setZoom: { zoom = $0 }, toggleInspector: { inspector.toggle() },
                    goBack: embedded ? { dismiss() } : nil))
        #endif
        .task(id: openAttempt) {
            await reader.open(url, using: loadContent)
            if reader.isOpen && !Task.isCancelled { opened() }
        }
        .task(id: loadID) {
            if reader.isOpen {
                if mode != .continuous { await reader.load(pages: location.pages) }
            }
        }
        .onChange(of: reader.pageCount) { _, count in page = min(page, max(0, count - 1)) }
        .onChange(of: page) { _, _ in if mode != .continuous { zoom = 1 } }
        .onChange(of: mode) { _, newMode in
            zoom = 1
            if newMode == .continuous {
                reader.beginContinuous()
                scrollRequest = UUID()
            } else {
                reader.endContinuous()
                scrollFraction = 0
            }
        }
        .onChange(of: direction) { _, newDirection in
            guard reader.pageCount > 0 else { return }
            if newDirection.isRTL, page == 0 {
                page = reader.pageCount - 1
            } else if !newDirection.isRTL, page == reader.pageCount - 1 {
                page = 0
            }
            zoom = 1
            scrollFraction = 0
            scrollRequest = UUID()
        }
        .onDisappear {
            savePosition()
            reader.close()
        }
    }

    @ViewBuilder private var canvas: some View {
        #if os(macOS)
            if mode == .continuous {
                MacContinuousReaderCanvas(
                    pageCount: reader.pageCount, images: reader.continuousImages,
                    loading: reader.continuousLoading, errors: reader.continuousErrors,
                    revision: reader.continuousRevision, scrollRequest: scrollRequest, initialPage: page,
                    initialFraction: scrollFraction, zoom: $zoom,
                    load: { reader.requestContinuous($0) },
                    retry: { reader.retryContinuous(page: $0) },
                    pageChanged: { page, fraction in
                        self.page = page
                        self.scrollFraction = fraction
                    })
            } else {
                MacReaderCanvas(images: reader.images, revision: loadID, zoom: $zoom, turn: turn)
            }
        #else
            if mode == .continuous {
                IOSContinuousReaderCanvas(
                    pageCount: reader.pageCount, images: reader.continuousImages,
                    loading: reader.continuousLoading, errors: reader.continuousErrors,
                    revision: reader.continuousRevision, scrollRequest: scrollRequest, initialPage: page,
                    initialFraction: scrollFraction, zoom: $zoom,
                    load: { reader.requestContinuous($0) },
                    retry: { reader.retryContinuous(page: $0) },
                    pageChanged: { page, fraction in
                        self.page = page
                        self.scrollFraction = fraction
                    })
            } else {
                IOSReaderCanvas(images: reader.images, revision: loadID, zoom: $zoom, turn: turn)
            }
        #endif
    }

    @ViewBuilder private var status: some View {
        if reader.loading {
            ProgressView("Loading page…").padding()
        } else if let error = reader.error {
            ContentUnavailableView {
                Label("Cannot Read Archive", systemImage: "photo.badge.exclamationmark")
            } description: {
                Text(error)
            } actions: {
                Button("Try Again") {
                    if reader.isOpen { pageAttempt += 1 } else { openAttempt += 1 }
                }.buttonStyle(.borderedProminent)
            }
        }
    }

    @ToolbarContentBuilder private var readerToolbar: some ToolbarContent {
        #if os(macOS)
            if #available(macOS 26, *) {
                ToolbarItem(placement: .navigation) {
                    exitReaderButton.buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: Circle())
                        .padding(.trailing, 12)
                }
                .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .navigation) { exitReaderButton.padding(.trailing, 12) }
            }
            ToolbarItem(placement: .navigation) {
                pager
            }
            if #available(macOS 26, *) {
                ToolbarSpacer(.fixed, placement: .navigation)
            }
            ToolbarItem(placement: .navigation) {
                pager.pageButton
            }
            ToolbarItem(placement: .primaryAction) {
                ViewThatFits(in: .horizontal) {
                    Picker("Page Layout", selection: $mode) {
                        ForEach(ReadingMode.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 210)
                    Menu {
                        Picker("Page Layout", selection: $mode) {
                            ForEach(ReadingMode.allCases, id: \.self) { Text($0.rawValue) }
                        }
                    } label: {
                        Label(
                            "Page Layout",
                            systemImage: mode == .continuous ? "arrow.up.and.down" : "rectangle")
                    }
                }
            }
        #else
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker("Page Layout", selection: $mode) {
                        ForEach(ReadingMode.allCases, id: \.self) { Text($0.rawValue) }
                    }
                } label: {
                    Label(
                        "Page Layout",
                        systemImage: mode == .continuous
                            ? "arrow.up.and.down" : (mode == .single ? "rectangle" : "book"))
                }
            }
            ToolbarItem(placement: .primaryAction) { directionPicker }
            ToolbarItemGroup(placement: .bottomBar) {
                Spacer()
                pager
                pager.pageButton
                Spacer()
            }
        #endif
        ToolbarItem(placement: .primaryAction) { ReaderZoomMenu(zoom: $zoom) }
        ToolbarItem(placement: .primaryAction) {
            Button(
                bookmarks.contains(page) ? "Remove Bookmark" : "Add Bookmark",
                systemImage: bookmarks.contains(page) ? "bookmark.fill" : "bookmark"
            ) {
                if bookmarks.contains(page) { bookmarks.remove(page) } else { bookmarks.insert(page) }
                toggleBookmark(page)
            }
            .help(bookmarks.contains(page) ? "Remove bookmark" : "Bookmark this page")
        }
        #if os(macOS)
            ToolbarItem(placement: .primaryAction) { readerOptionsMenu }
        #else
            ToolbarItem(placement: .primaryAction) { bookmarksMenu }
        #endif
        ToolbarItem(placement: .primaryAction) {
            Button("Info", systemImage: "sidebar.right") { inspector.toggle() }
                .help(inspector ? "Hide Inspector" : "Show Inspector")
                .accessibilityValue(inspector ? "Shown" : "Hidden")
        }
    }

    #if os(macOS)
        private var exitReaderButton: some View {
            Button {
                if embedded { dismiss() } else { dismissWindow() }
            } label: {
                Label(
                    embedded ? "Back to Library" : "Close Reader",
                    systemImage: embedded ? "chevron.left" : "xmark"
                )
                // Match the native toolbar's 36-point surface, including its
                // hit area, instead of the smaller standalone glass button.
                .frame(width: 36, height: 36)
                .contentShape(Circle())
            }
            .labelStyle(.iconOnly)
            .help(embedded ? "Back to library" : "Close reader window")
        }
    #endif

    private var directionPicker: some View {
        Menu {
            Picker("Reading Direction", selection: $direction) {
                ForEach(ReadingDirection.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
        } label: {
            Label("Reading Direction", systemImage: direction.isRTL ? "arrow.left" : "arrow.right")
        }
        .help("Reading direction")
    }

    private var bookmarksMenu: some View {
        Menu {
            if bookmarks.isEmpty {
                Text("No bookmarks yet")
            } else {
                ForEach(bookmarks.sorted(), id: \.self) { bookmark in
                    Button("Page \(bookmark + 1)") { jump(bookmark) }
                }
            }
        } label: {
            Label("Bookmarks", systemImage: "bookmark")
        }
        .help("Jump to a bookmark")
    }

    #if os(macOS)
        private var readerOptionsMenu: some View {
            Menu {
                Picker("Reading Direction", selection: $direction) {
                    ForEach(ReadingDirection.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Divider()
                if bookmarks.isEmpty {
                    Text("No bookmarks yet")
                } else {
                    Section("Bookmarks") {
                        ForEach(bookmarks.sorted(), id: \.self) { bookmark in
                            Button("Page \(bookmark + 1)") { jump(bookmark) }
                        }
                    }
                }
            } label: {
                Label("Reader Options", systemImage: "ellipsis.circle")
            }
            .help("Reading direction and bookmarks")
        }
    #endif

    private var pager: ReaderPager {
        ReaderPager(
            location: location, enabled: reader.isOpen && !reader.loading,
            previous: previous, next: next, jumpPresented: $jumpPresented, jump: jump)
    }

    private func savePosition() {
        guard reader.isOpen, reader.error == nil else { return }
        savePage(location, mode == .continuous ? scrollFraction : nil)
    }

    private func jump(_ index: Int) {
        page = index
        scrollFraction = 0
        scrollRequest = UUID()
    }

    private func next() {
        guard reader.isOpen, !reader.loading, location.canGoForward else { return }
        jump(location.next)
    }
    private func previous() {
        guard reader.isOpen, !reader.loading, location.canGoBack else { return }
        jump(location.previous)
    }
    private func turn(_ direction: ReaderPageSwipe.Direction) {
        let isNext = self.direction.isRTL ? direction == .previous : direction == .next
        isNext ? next() : previous()
    }
}
