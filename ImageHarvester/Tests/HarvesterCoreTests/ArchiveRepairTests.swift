import Foundation
import Testing

@testable import HarvesterCore

private struct RepairFixture {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var source: URL { root.appendingPathComponent("source.zip") }
    var target: URL { root.appendingPathComponent("target.zip") }
    var item = LibraryItem(
        title: "Renamed", filename: "source.zip", pageCount: 2, lastPage: 1,
        lastScrollFraction: 0.25, bookmarks: [0, 1], favorite: true)
    let pages: [Data]
    var record: DownloadRecord

    init() async throws {
        let base = URL(string: "https://example.com/")!
        let states: [DownloadImageState] = [.failed, .saved, .failed, .skipped, .saved]
        let images = states.enumerated().map { i, state in
            DownloadImage(url: base.appendingPathComponent("\(i)"), referer: base, state: state)
        }
        record = DownloadRecord(title: "Capture", source: base, total: images.count, images: images)
        record.libraryID = item.id
        record.processed = 5
        record.saved = 2
        record.failures = 2
        record.skipped = 1
        record.status = .completedWithErrors
        pages = try (0..<5).map { try samplePNG(width: 10 + $0) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let writer = try ArchiveWriter(url: source)
        for index in [1, 4] { try await writer.append(pages[index], filter: ImageFilter()) }
        _ = await writer.finish()
    }

    func cleanup() { try? FileManager.default.removeItem(at: root) }
}

@Test func repairOnlyFetchesMissingPagesAndPreservesLibraryIdentity() async throws {
    let fixture = try await RepairFixture()
    defer { fixture.cleanup() }
    let old = try Data(contentsOf: fixture.source)
    let repaired = try await ArchiveRepair.prepare(
        record: fixture.record, source: fixture.source, destination: fixture.target,
        fetch: { image in
            #expect(image.state == .failed && image.referer == fixture.record.source)
            let index = try #require(Int(image.url.lastPathComponent))
            return fixture.pages[index]
        })
    let record = repaired.record
    #expect(record.status == .completed && record.saved == 4 && record.skipped == 1)
    #expect(record.id == fixture.record.id && record.libraryID == fixture.item.id)
    #expect(!record.canRepair && record.failures == 0 && record.detail.isEmpty)
    #expect(record.images.map(\.archivePage) == [0, 1, 2, nil, 3])
    #expect(try Data(contentsOf: fixture.source) == old)
    let item = try repaired.applying(to: fixture.item, filename: fixture.target.lastPathComponent)
    #expect(item.title == "Renamed" && item.favorite && item.id == fixture.item.id)
    #expect(item.pageCount == 4 && item.bookmarks == [1, 3])
    #expect(item.lastPage == 3 && item.lastScrollFraction == 0.25 && item.readingStatus == .reading)
    let session = try ArchiveSession(url: fixture.target)
    for (page, index) in [0, 1, 2, 4].enumerated() {
        #expect(try await session.data(at: page) == fixture.pages[index])
    }
    await session.close()
    let repo = try LibraryRepository(root: fixture.root)
    try LibraryRepository.commitRepair(
        root: fixture.root, library: [item], history: [record], repaired: record)
    #expect(try await repo.load() == [item])
    let data = try Data(contentsOf: fixture.root.appendingPathComponent("downloads.json"))
    #expect(try JSONDecoder().decode([DownloadRecord].self, from: data) == [record])
}

@Test func repeatedRepairSkipsSuccessfulAndFilteredPages() async throws {
    let fixture = try await RepairFixture()
    defer { fixture.cleanup() }
    var first = fixture.record
    first.images[0].manualChoice = true
    first.filter.minimumWidth = 20
    let partial = try await ArchiveRepair.prepare(
        record: first, source: fixture.source, destination: fixture.target,
        fetch: { image in
            if image.url.lastPathComponent == "0" { return fixture.pages[0] }
            return Data("server error".utf8)
        })
    #expect(partial.record.canRepair && partial.record.failures == 1 && partial.record.saved == 3)
    let next = try await ArchiveRepair.prepare(
        record: partial.record, source: fixture.target,
        destination: fixture.root.appendingPathComponent("second.zip"),
        fetch: { image in
            #expect(image.url.lastPathComponent == "2")
            return fixture.pages[2]
        })
    #expect(next.record.status == .completed && next.record.saved == 3 && next.record.skipped == 2)
}

@Test func repairRespectsExplicitSavedOrderFromResumedDownloads() async throws {
    let fixture = try await RepairFixture()
    defer { fixture.cleanup() }
    var record = fixture.record
    record.images[1].archivePage = 1
    record.images[4].archivePage = 0
    let repaired = try await ArchiveRepair.prepare(
        record: record, source: fixture.source, destination: fixture.target, fetch: { _ in fixture.pages[0] })
    let item = try repaired.applying(to: fixture.item, filename: "target.zip")
    #expect(item.lastPage == 1)
    let reader = try ArchiveSession(url: fixture.target)
    #expect(try await reader.data(at: 1) == fixture.pages[4])
    #expect(try await reader.data(at: 3) == fixture.pages[1])
    await reader.close()
}

@Test func cancelledOrMismatchedRepairLeavesOriginalIntact() async throws {
    let fixture = try await RepairFixture()
    defer { fixture.cleanup() }
    let original = try Data(contentsOf: fixture.source)
    await #expect(throws: CancellationError.self) {
        try await ArchiveRepair.prepare(
            record: fixture.record, source: fixture.source, destination: fixture.target,
            fetch: { _ in throw CancellationError() })
    }
    var mismatch = fixture.record
    mismatch.saved = 3
    await #expect(throws: (any Error).self) {
        try await ArchiveRepair.prepare(
            record: mismatch, source: fixture.source, destination: fixture.target,
            fetch: { _ in
                Issue.record("Unexpected network request")
                return Data()
            })
    }
    #expect(try Data(contentsOf: fixture.source) == original)
    #expect(!FileManager.default.fileExists(atPath: fixture.target.path))
}

@Test func recoveryCompletesHistoryAfterAnInterruptedRepairCommit() async throws {
    let fixture = try await RepairFixture()
    defer { fixture.cleanup() }
    let repo = try LibraryRepository(root: fixture.root)
    let history = fixture.root.appendingPathComponent("downloads.json")
    let journal = fixture.root.appendingPathComponent("repair.json")
    // A directory in place of the history file simulates failure of the second atomic write.
    try FileManager.default.createDirectory(at: history, withIntermediateDirectories: false)
    var changed = fixture.record
    changed.detail = "Recovered"
    try LibraryRepository.commitRepair(
        root: fixture.root, library: [fixture.item], history: [changed], repaired: changed)
    #expect(FileManager.default.fileExists(atPath: journal.path))
    try FileManager.default.removeItem(at: history)
    let recovered = try await repo.recoverRepair(library: [fixture.item], history: [fixture.record])
    #expect(recovered == [changed])
    #expect(!FileManager.default.fileExists(atPath: journal.path))
    #expect(try JSONDecoder().decode([DownloadRecord].self, from: Data(contentsOf: history)) == recovered)
}
