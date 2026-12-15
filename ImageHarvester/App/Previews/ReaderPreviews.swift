#if DEBUG
    import HarvesterCore
    import SwiftUI

    private enum ReaderPreview {
        static let item = LibraryItem(title: "A Quiet Afternoon", filename: "preview.zip", pageCount: 3)
        static let url = URL(fileURLWithPath: "/preview-only/preview.zip")

        static func content(_ url: URL) async throws -> ReaderContent {
            ReaderContent(
                count: 3,
                page: { index in
                    let width = index == 1 ? 360 : 240
                    let height = index == 1 ? 240 : 360
                    guard
                        let context = CGContext(
                            data: nil, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: width * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                    else { throw HarvesterError.message("Preview unavailable") }
                    context.setFillColor(
                        CGColor(red: 0.25 + Double(index) * 0.15, green: 0.55, blue: 0.65, alpha: 1))
                    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                    context.setStrokeColor(CGColor(gray: 1, alpha: 1))
                    context.setLineWidth(8)
                    context.stroke(CGRect(x: 12, y: 12, width: width - 24, height: height - 24))
                    guard let image = context.makeImage() else {
                        throw HarvesterError.message("Preview unavailable")
                    }
                    return image
                }, close: {})
        }
    }

    #Preview("Reader - Portrait and Landscape Pages") {
        NavigationStack {
            ReaderView(item: ReaderPreview.item, url: ReaderPreview.url, loadContent: ReaderPreview.content) {
                _, _ in
            }
        }
    }

    #Preview("Reader - Loading") {
        NavigationStack {
            ReaderView(
                item: ReaderPreview.item, url: ReaderPreview.url,
                loadContent: { _ in
                    try await Task.sleep(for: .seconds(3600))
                    throw CancellationError()
                }, savePage: { _, _ in })
        }
    }

    #Preview("Reader - Missing Archive and Retry") {
        NavigationStack {
            ReaderView(
                item: ReaderPreview.item, url: ReaderPreview.url,
                loadContent: { _ in
                    throw HarvesterError.message(
                        "The archive could not be opened. Check that the file is available.")
                }, savePage: { _, _ in })
        }
    }
#endif
