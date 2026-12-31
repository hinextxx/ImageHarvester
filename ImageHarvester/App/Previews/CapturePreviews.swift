#if DEBUG
    import HarvesterCore
    import SwiftUI

    @MainActor private enum CapturePreview {
        static func store(empty: Bool = false, excluded: Bool = false, loading: Bool = false) -> AppStore {
            let store = AppStore()
            store.isReady = true
            store.captureURL = "https://example.invalid/gallery"
            if !empty, let url = URL(string: store.captureURL) {
                let html =
                    "<title>A collection of images with a longer title</title>"
                    + (1...12).map { "<img src='/image-\($0).png'>" }.joined()
                store.capture = try? PageParser.parse(html: html, url: url, titleSelector: "")
            }
            if excluded {
                store.keepAll(false)
                store.hideExcluded = true
            }
            store.isParsing = loading
            return store
        }

        // Generated in memory: Canvas previews never access network or development data.
        nonisolated static func image(_ url: URL, _: URL, _: Int) async throws -> LoadedImage {
            guard
                let context = CGContext(
                    data: nil, width: 240, height: 160, bitsPerComponent: 8, bytesPerRow: 960,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            else { throw HarvesterError.message("Preview fixture could not be created.") }
            let warm = url.lastPathComponent.count.isMultiple(of: 2)
            context.setFillColor(CGColor(red: warm ? 0.7 : 0.2, green: 0.55, blue: 0.5, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 240, height: 160))
            context.setFillColor(CGColor(gray: 0.95, alpha: 0.7))
            context.fillEllipse(in: CGRect(x: 130, y: 60, width: 70, height: 70))
            guard let image = context.makeImage() else {
                throw HarvesterError.message("Preview fixture could not be rendered.")
            }
            return LoadedImage(image: image, metadata: .init(width: 240, height: 160, format: "PNG"))
        }
    }

    #Preview("Capture - Images") {
        NavigationStack {
            CaptureView(store: CapturePreview.store(), loadImage: CapturePreview.image)
        }
    }

    #Preview("Capture - Empty") {
        NavigationStack {
            CaptureView(store: CapturePreview.store(empty: true), loadImage: CapturePreview.image)
        }
    }

    #Preview("Capture - All Excluded") {
        NavigationStack {
            CaptureView(store: CapturePreview.store(excluded: true), loadImage: CapturePreview.image)
        }
    }

    #Preview("Capture - Updating") {
        NavigationStack {
            CaptureView(store: CapturePreview.store(loading: true), loadImage: CapturePreview.image)
        }
    }

    #Preview("Capture - Preview Failure") {
        NavigationStack {
            CaptureView(store: CapturePreview.store()) { _, _, _ in
                throw HarvesterError.message("Preview unavailable")
            }
        }
    }
#endif
