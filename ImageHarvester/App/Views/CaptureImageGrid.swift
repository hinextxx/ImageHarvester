import HarvesterCore
import SwiftUI

struct CaptureImageGrid: View {
    let store: AppStore
    let capture: CaptureResult
    let visible: [(offset: Int, element: CaptureImage)]
    let loadImage: CaptureImageLoader
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selection: URL?
    @State private var preview: PreviewSelection?
    #if os(macOS)
        @FocusState private var gridFocused: Bool
    #endif

    var body: some View {
        VStack(spacing: 0) {
            if visible.isEmpty {
                ContentUnavailableView {
                    Label("No kept images", systemImage: "photo.on.rectangle")
                } description: {
                    Text("Show all images to change your selection or adjust the filters.")
                } actions: {
                    Button("Show All Images") { store.hideExcluded = false }
                }
            } else {
                grid
            }
        }
        #if os(macOS)
            .sheet(item: $preview, onDismiss: { gridFocused = true }, content: detail)
        #else
            .fullScreenCover(item: $preview) { detail($0) }
        #endif
    }

    private var grid: some View {
        LazyVGrid(
            columns: [
                GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 260 : 140), spacing: 8)
            ],
            spacing: 8
        ) {
            ForEach(visible, id: \.element.id) { index, image in
                CaptureThumbnail(
                    url: image.url, referer: image.referer ?? capture.url, number: index + 1,
                    keep: Binding(
                        get: { store.keep(image.url) },
                        set: { store.overrides[image.url] = $0 }),
                    selected: image.url == selection,
                    select: { select(image.url) },
                    preview: { show(image.url) },
                    loadImage: loadImage
                ) { store.metadata[image.url] = $0 }
            }
        }
        #if os(macOS)
            .focusable()
            .focused($gridFocused)
            .focusEffectDisabled()
            .onKeyPress(.space, phases: .down) { key in
                guard gridFocused, key.modifiers.intersection([.command, .control, .option]).isEmpty,
                    let selection, preview == nil
                else {
                    return .ignored
                }
                show(selection)
                return .handled
            }
        #endif
        .disabled(store.isParsing)
    }

    private func select(_ url: URL) {
        #if os(macOS)
            selection = url
            gridFocused = true
        #endif
    }

    private func show(_ url: URL) {
        guard !store.isParsing, let index = visible.firstIndex(where: { $0.element.url == url }) else {
            return
        }
        select(url)
        // Freeze the visible sequence so excluding the last image won't dismiss its own preview.
        preview = PreviewSelection(images: visible.map(\.element), start: index)
    }

    private func detail(_ selection: PreviewSelection) -> some View {
        CaptureImagePreview(
            store: store, images: selection.images, fallback: capture.url, loadImage: loadImage,
            page: selection.start
        ) { self.selection = $0 }
    }

    private struct PreviewSelection: Identifiable {
        let images: [CaptureImage]
        let start: Int
        var id: URL { images[start].url }
    }
}

private struct CaptureImagePreview: View {
    let store: AppStore
    let images: [CaptureImage]
    let fallback: URL
    let loadImage: CaptureImageLoader
    @State var page: Int
    let select: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var zoom = 1.0
    @State private var jumpPresented = false
    #if os(macOS)
        @FocusState private var focused: Bool
    #endif

    private var current: CaptureImage { images[page] }
    private var location: ReaderLocation { ReaderLocation(page: page, count: images.count) }
    private var pager: ReaderPager {
        ReaderPager(
            location: location, enabled: true,
            previous: { turn(.previous) }, next: { turn(.next) },
            jumpPresented: $jumpPresented, jump: { page = $0 })
    }

    var body: some View {
        let image = current
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button("Close Preview", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly)
                    .keyboardShortcut(.cancelAction)
                    .help("Close preview")
                #if os(macOS)
                    pager
                    pager.pageButton
                #else
                    Spacer()
                    pager.pageButton
                #endif
                Spacer()
                #if os(macOS)
                    ReaderZoomMenu(zoom: $zoom).fixedSize()
                #endif
                keepButton
            }
            .padding(12)
            .background(.bar)
            Divider()
            PreviewCanvas(
                url: image.url, referer: image.referer ?? fallback,
                loadImage: loadImage, zoom: $zoom, turn: turn
            ) { store.metadata[image.url] = $0 }
            .id(image.url)
            #if os(iOS)
                HStack {
                    pager
                    Spacer()
                    ReaderZoomMenu(zoom: $zoom)
                }
                .padding(.horizontal)
                .padding(.vertical, 6)
                .background(.bar)
            #endif
        }
        .onChange(of: page) { _, _ in
            zoom = 1
            select(current.url)
        }
        #if os(macOS)
            .frame(minWidth: 460, idealWidth: 760, minHeight: 340, idealHeight: 560)
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .onAppear { focused = true }
            .onKeyPress(.space, phases: .down) { _ in
                dismiss()
                return .handled
            }
            .onKeyPress(keys: [.leftArrow, .rightArrow]) { key in
                guard key.modifiers.intersection([.command, .option, .control]).isEmpty else {
                    return .ignored
                }
                turn(key.key == .leftArrow ? .previous : .next)
                return .handled
            }
        #endif
    }

    private var keepButton: some View {
        let kept = store.keep(current.url)
        return Button {
            store.overrides[current.url] = !kept
        } label: {
            Label(kept ? "Kept" : "Excluded", systemImage: kept ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(kept ? Color.accentColor : Color.secondary)
                .frame(minHeight: 32)
        }
        .buttonStyle(.plain)
        .help(kept ? "Exclude this image" : "Keep this image")
    }

    private func turn(_ direction: ReaderPageSwipe.Direction) {
        page = direction == .previous ? location.previous : location.next
    }
}

private struct PreviewCanvas: View {
    let url: URL
    let referer: URL
    let loadImage: CaptureImageLoader
    @Binding var zoom: Double
    let turn: (ReaderPageSwipe.Direction) -> Void
    let onLoad: (ImageMetadata) -> Void
    @State private var loaded: LoadedImage?
    @State private var error: String?
    @State private var retry = 0

    var body: some View {
        VStack(spacing: 0) {
            if let loaded {
                #if os(macOS)
                    MacReaderCanvas(
                        images: [loaded.image], revision: url.absoluteString, zoom: $zoom, turn: turn)
                #else
                    IOSReaderCanvas(
                        images: [loaded.image], revision: url.absoluteString, zoom: $zoom, turn: turn)
                #endif
                Text("\(loaded.metadata.width) × \(loaded.metadata.height) · \(loaded.metadata.format)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 12)
            } else if let error {
                ContentUnavailableView {
                    Label("Preview Unavailable", systemImage: "photo.badge.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { retry += 1 }
                }
            } else {
                ProgressView("Loading image…")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: retry) {
            error = nil
            do {
                let image = try await loadImage(url, referer, 3000)
                try Task.checkCancellation()
                loaded = image
                onLoad(image.metadata)
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
}
