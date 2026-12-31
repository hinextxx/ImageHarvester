import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import ZIPFoundation

@testable import HarvesterCore

@Test func normalizeAndRejectUnsafeURLs() throws {
    #expect(
        try PageParser.normalizedURL(" example.com/gallery ").absoluteString == "https://example.com/gallery")
    for value in [
        "", "file:///tmp/file", "ftp://example.com", "https://user:secret@example.com", "not a url",
    ] {
        #expect(throws: (any Error).self) { try PageParser.normalizedURL(value) }
    }
}

@Test func normalizeMultiplePageURLsAcceptsWhitespaceAndSchemeSeparatedCommas() throws {
    let urls = try PageParser.normalizedURLs(
        " example.com/one,https://example.com/two\nhttps://example.com/three "
    )
    #expect(
        urls.map(\.absoluteString) == [
            "https://example.com/one", "https://example.com/two", "https://example.com/three",
        ])
}

@Test func parseLazyRelativeAndDuplicateImages() throws {
    let html = """
        <html><head><title>Fallback</title><base href="/assets/"></head><body>
        <h1 id="title">Gallery</h1><img data-src="one.jpg" src="placeholder.png">
        <img src="one.jpg"><img srcset="small.png 1x, large.png 2x">
        <img src="data:image/png;base64,abc"><img src="//cdn.example.com/two.webp">
        </body></html>
        """
    let result = try PageParser.parse(
        html: html, url: URL(string: "https://example.com/page")!, titleSelector: "#title")
    #expect(result.title == "Gallery")
    #expect(result.sources == [URL(string: "https://example.com/page")!])
    #expect(result.images.allSatisfy { $0.referer == URL(string: "https://example.com/page")! })
    #expect(
        result.images.map(\.url.absoluteString) == [
            "https://example.com/assets/one.jpg", "https://example.com/assets/large.png",
            "https://cdn.example.com/two.webp",
        ])
}

@Test func parseCommonLazySourcesStructuredDataStylesAndSocialTitle() throws {
    let html = """
        <html><head><title>Fallback</title><meta property="og:title" content="Social title"></head>
        <body>
        <img data-image-url="thumb.jpg" data-src="small.jpg">
        <picture><source srcset="small.jpg 400w, large.jpg 1200w"></picture>
        <div style="background-image: url('background.webp')"></div>
        <script type="application/ld+json">{"image":["json-one.jpg",{"contentUrl":"json-two.jpg"}]}</script>
        </body></html>
        """
    let result = try PageParser.parse(html: html, url: URL(string: "https://example.com/gallery")!)
    #expect(result.title == "Social title")
    #expect(
        result.images.map(\.url.absoluteString) == [
            "https://example.com/small.jpg", "https://example.com/large.jpg",
            "https://example.com/background.webp", "https://example.com/json-one.jpg",
            "https://example.com/json-two.jpg",
        ])
}

@Test func htmlDecoderHonorsResponseAndMetaCharset() {
    let latin = Data([
        0x3C, 0x74, 0x69, 0x74, 0x6C, 0x65, 0x3E, 0x43, 0x61, 0x66, 0xE9, 0x3C, 0x2F, 0x74, 0x69, 0x74, 0x6C,
        0x65, 0x3E,
    ])
    #expect(
        PageParser.decodeHTML(latin, contentType: "text/html; charset=windows-1252") == "<title>Café</title>")
    let utf8 = Data("<meta charset='utf-8'><title>你好</title>".utf8)
    #expect(PageParser.decodeHTML(utf8)?.contains("你好") == true)
}

@Test func filterChecksDecodedSizeAndFormat() {
    var filter = ImageFilter()
    filter.minimumWidth = 200
    filter.minimumHeight = 300
    filter.formats = ["JPEG"]
    #expect(filter.accepts(.init(width: 200, height: 300, format: "JPEG")))
    #expect(!filter.accepts(.init(width: 199, height: 900, format: "JPEG")))
    #expect(!filter.accepts(.init(width: 500, height: 900, format: "PNG")))
}

@Test func manualChoicesOverrideFiltersWithoutHidingPendingImages() {
    var filter = ImageFilter()
    filter.minimumWidth = 200
    filter.formats = ["JPEG"]
    let small = ImageMetadata(width: 12, height: 8, format: "PNG")
    let large = ImageMetadata(width: 400, height: 300, format: "JPEG")
    #expect(filter.keeps(nil))
    #expect(!filter.keeps(nil, manualChoice: false))
    #expect(!filter.keeps(small))
    #expect(filter.keeps(small, manualChoice: true))
    #expect(!filter.keeps(large, manualChoice: false))
    filter.minimumWidth = 500
    #expect(filter.keeps(small, manualChoice: true))
    #expect(!filter.keeps(large))
}

@Test func spreadsDoNotSkipLastOddPage() {
    #expect(ReadingMode.double.pages(start: 8, count: 9) == [8])
    #expect(ReadingMode.double.next(start: 6, count: 9) == 8)
    #expect(ReadingMode.double.next(start: 8, count: 9) == 8)
    #expect(ReadingMode.double.previous(start: 8) == 6)
    #expect(ReadingMode.double.pages(start: 3, count: 9) == [2, 3])
    #expect(ReadingMode.single.pages(start: 99, count: 0).isEmpty)
}

@Test func archiveReadsOnlyRequestedEntriesInNaturalOrder() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let url = root.appendingPathComponent("test.zip")
    do {
        let archive = try Archive(url: url, accessMode: .create)
        for name in ["page10.png", "page2.png", "__MACOSX/ignored.png", "notes.txt"] {
            let data = Data(name.utf8)
            try archive.addEntry(with: name, type: .file, uncompressedSize: Int64(data.count)) { pos, count in
                data.subdata(in: Int(pos)..<(Int(pos) + count))
            }
        }
    }
    let session = try ArchiveSession(url: url)
    #expect(session.entries == ["page2.png", "page10.png"])
    #expect(try await session.data(at: 0) == Data("page2.png".utf8))
    await session.close()
    await #expect(throws: (any Error).self) { try await session.data(at: 1) }
    #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["test.zip"])
}

@Test func libraryRoundTripUsesIsolatedRoot() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let repository = try LibraryRepository(root: root)
    #expect(try await repository.load().isEmpty)
    let items = [LibraryItem(title: "Test", filename: "test.zip", pageCount: 9)]
    try await repository.save(items)
    #expect(try await repository.load() == items)
}

@Test func zipWriterFiltersDecodedBytesAndRoundTrips() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let data = try samplePNG()
    #expect(try ImageCodec.metadata(data) == ImageMetadata(width: 12, height: 8, format: "PNG"))
    let url = root.appendingPathComponent("result.zip")
    let writer = try ArchiveWriter(url: url)
    var filter = ImageFilter()
    filter.minimumWidth = 13
    #expect(try await !writer.append(data, filter: filter))
    filter.minimumWidth = 12
    #expect(try await writer.append(data, filter: filter))
    #expect(await writer.finish() == 1)
    let reader = try ArchiveSession(url: url)
    #expect(reader.entries == ["0001.png"])
    #expect(try await reader.data(at: 0) == data)
    await reader.close()
}

@Test func zipWriterHonorsManualKeepButStillRejectsInvalidImages() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let url = root.appendingPathComponent("manual.zip")
    let writer = try ArchiveWriter(url: url)
    let data = try samplePNG()
    var filter = ImageFilter()
    filter.minimumWidth = 200
    filter.formats = ["JPEG"]
    #expect(try await !writer.append(data, filter: filter))
    #expect(try await writer.append(data, filter: filter, manualChoice: true))
    #expect(try await !writer.append(data, filter: ImageFilter(), manualChoice: false))
    await #expect(throws: (any Error).self) {
        try await writer.append(Data("invalid image".utf8), filter: filter, manualChoice: true)
    }
    var oversized = data
    oversized.append(Data(repeating: 0, count: ImageCodec.maximumBytes + 1 - data.count))
    await #expect(throws: (any Error).self) {
        try await writer.append(oversized, filter: filter, manualChoice: true)
    }
    #expect(await writer.finish() == 1)
    let reader = try ArchiveSession(url: url)
    #expect(reader.entries == ["0001.png"])
    #expect(try await reader.data(at: 0) == data)
    await reader.close()
}

@Test func zipWriterCanResumeAValidPartialArchive() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let data = try samplePNG()
    let url = root.appendingPathComponent("resume.zip")
    let first = try ArchiveWriter(url: url)
    #expect(try await first.append(data, filter: ImageFilter()))
    #expect(await first.finish() == 1)
    let resumed = try ArchiveWriter(url: url, resume: true)
    #expect(try await resumed.append(data, filter: ImageFilter()))
    #expect(await resumed.finish() == 2)
    let reader = try ArchiveSession(url: url)
    #expect(reader.entries == ["0001.png", "0002.png"])
    await reader.close()
}

@Test func zipWriterCheckpointCanRestoreTheLastCompleteBatch() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let data = try samplePNG()
    let url = root.appendingPathComponent("partial.zip")
    let checkpoint = root.appendingPathComponent("partial.checkpoint")
    let writer = try ArchiveWriter(url: url)
    #expect(try await writer.append(data, filter: ImageFilter()))
    try await writer.checkpoint(to: checkpoint)
    #expect(try await writer.append(data, filter: ImageFilter()))
    _ = await writer.finish()
    try FileManager.default.removeItem(at: url)
    try FileManager.default.copyItem(at: checkpoint, to: url)
    let restored = try ArchiveSession(url: url)
    #expect(restored.entries == ["0001.png"])
    await restored.close()
}

func samplePNG(width: Int = 12) throws -> Data {
    let context = try #require(
        CGContext(
            data: nil, width: width, height: 8, bitsPerComponent: 8,
            bytesPerRow: 4 * width, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    let image = try #require(context.makeImage())
    let encoded = NSMutableData()
    let destination = try #require(
        CGImageDestinationCreateWithData(encoded, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return encoded as Data
}

@Test func invalidArchiveAndImageFailExplicitly() async throws {
    #expect(throws: (any Error).self) { try ImageCodec.metadata(Data("not an image".utf8)) }
    #expect(throws: (any Error).self) { try ArchiveSession(url: URL(fileURLWithPath: "/does-not-exist.zip")) }
}

@Test func titleFallbackAndInvalidSelector() throws {
    let url = URL(string: "https://example.com")!
    #expect(
        try PageParser.parse(html: "<title>Fallback</title>", url: url, titleSelector: "#missing").title
            == "Fallback")
    #expect(throws: (any Error).self) {
        try PageParser.parse(html: "<title>Title</title>", url: url, titleSelector: "[")
    }
}

@Test func archiveRejectsCorruptedPayload() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let url = root.appendingPathComponent("corrupted.zip")
    let payload = Data("UNIQUE-PAYLOAD-TO-CORRUPT".utf8)
    do {
        let archive: Archive = try Archive(url: url, accessMode: .create)
        try archive.addEntry(
            with: "page.png", type: .file, uncompressedSize: Int64(payload.count), compressionMethod: .none
        ) { pos, count in
            payload.subdata(in: Int(pos)..<(Int(pos) + count))
        }
    }
    var bytes = try Data(contentsOf: url)
    let range = try #require(bytes.range(of: payload))
    bytes[range.lowerBound] ^= 0xFF
    try bytes.write(to: url)
    let reader = try ArchiveSession(url: url)
    await #expect(throws: (any Error).self) { try await reader.data(at: 0) }
    await reader.close()
}

@Test func libraryRejectsTraversalAndInvalidPageCount() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let repository = try LibraryRepository(root: root)
    try await repository.save([LibraryItem(title: "Unsafe", filename: "../original.zip", pageCount: 2)])
    await #expect(throws: (any Error).self) { try await repository.load() }
    try await repository.save([LibraryItem(title: "Empty", filename: "empty.zip", pageCount: 0)])
    await #expect(throws: (any Error).self) { try await repository.load() }
}
