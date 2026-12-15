#if DEBUG
    import HarvesterCore
    import SwiftUI

    @MainActor private enum LibraryPreview {
        static func store(empty: Bool = false, importing: Bool = false) -> AppStore {
            let store = AppStore()
            store.isReady = true
            store.isImporting = importing
            // Paths are identifiers only; the injected loader never opens them.
            store.root = URL(fileURLWithPath: "/preview-only")
            if !empty {
                store.items = (1...9).map {
                    LibraryItem(
                        title: $0 == 1
                            ? "A collection with a longer title across two lines" : "Collection \($0)",
                        filename: "\($0).zip", pageCount: 12 + $0,
                        createdAt: Date(timeIntervalSince1970: Double($0)), lastPage: $0 == 2 ? 5 : 0,
                        favorite: $0.isMultiple(of: 3))
                }
            }
            return store
        }

        nonisolated static func image(_ url: URL) async throws -> CGImage {
            let index = Int(url.deletingPathExtension().lastPathComponent) ?? 1
            let width = 240
            let height = [360, 240, 160, 300][(index - 1) % 4]
            let portrait = height > width
            guard
                let context = CGContext(
                    data: nil, width: width, height: height,
                    bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw HarvesterError.message("Preview unavailable") }
            context.setFillColor(CGColor(red: portrait ? 0.6 : 0.25, green: 0.5, blue: 0.55, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.setStrokeColor(CGColor(gray: 1, alpha: 0.8))
            context.setLineWidth(8)
            context.stroke(CGRect(x: 8, y: 8, width: width - 16, height: height - 16))
            guard let image = context.makeImage() else { throw HarvesterError.message("Preview unavailable") }
            return image
        }
    }

    struct LibraryLayoutPreview: View {
        @State private var store = LibraryPreview.store()

        var body: some View {
            NavigationStack { LibraryView(store: store, loadImage: LibraryPreview.image) }
        }
    }

    #Preview("Library - Landscape, Square and Portrait Covers") {
        LibraryLayoutPreview()
    }

    #Preview("Library - Empty") {
        NavigationStack {
            LibraryView(store: LibraryPreview.store(empty: true), loadImage: LibraryPreview.image)
        }
    }

    #Preview("Library - Importing Without Losing Content") {
        NavigationStack {
            LibraryView(store: LibraryPreview.store(importing: true), loadImage: LibraryPreview.image)
        }
    }

    #Preview("Library - Selected Cover") {
        LibraryCover(
            item: LibraryItem(title: "Selected Collection", filename: "1.zip", pageCount: 20),
            url: URL(fileURLWithPath: "/preview-only/1.zip"), selected: true, selectionMode: true,
            loadImage: LibraryPreview.image
        ).frame(width: 184).padding()
    }

    #Preview("Library - Missing Cover") {
        NavigationStack {
            LibraryView(store: LibraryPreview.store()) { _ in
                throw HarvesterError.message("Preview unavailable")
            }
        }
    }
#endif
