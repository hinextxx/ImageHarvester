import Foundation
import Testing

@testable import HarvesterCore

private func download(_ status: DownloadStatus, title: String = "Gallery", date: Date = .distantPast)
    -> DownloadRecord
{
    var record = DownloadRecord(
        title: title, source: URL(string: "https://example.com/gallery")!, total: 10, createdAt: date)
    record.status = status
    return record
}

@Test func legacyDownloadJSONDecodesWithoutMigration() throws {
    let json = """
        [{"id":"00000000-0000-0000-0000-000000000001","title":"Original Capture",
        "source":"https://example.com/page","total":4,"processed":4,"saved":3,
        "skipped":0,"failures":1,"status":"Completed with errors","detail":"HTTP 404",
        "libraryID":"00000000-0000-0000-0000-000000000002","createdAt":100}]
        """
    let records = try JSONDecoder().decode([DownloadRecord].self, from: Data(json.utf8))
    #expect(records[0].status == .completedWithErrors)
    #expect(records[0].saved == 3 && records[0].failures == 1)
    #expect(records[0].libraryID != nil)
    let data = try JSONEncoder().encode(records)
    #expect(try JSONDecoder().decode([DownloadRecord].self, from: data) == records)
    #expect(String(decoding: data, as: UTF8.self).contains("Completed with errors"))
    #expect(records[0].images.isEmpty)
}

@Test func retryableDownloadRecordsKeepTheCaptureSnapshot() {
    let image = DownloadImage(url: URL(string: "https://example.com/one.jpg")!, manualChoice: true)
    var record = DownloadRecord(
        title: "Gallery", source: URL(string: "https://example.com")!, total: 1,
        images: [image], useTitle: false)
    record.status = .interrupted
    #expect(record.canRetry)
    #expect(record.images == [image] && !record.useTitle)
    record.status = .completed
    #expect(!record.canRetry)
}

@Test func interruptedDownloadTracksPendingImagesForResume() {
    var record = DownloadRecord(
        title: "Gallery", source: URL(string: "https://example.com")!, total: 2,
        images: [
            DownloadImage(url: URL(string: "https://example.com/one.jpg")!, state: .saved),
            DownloadImage(url: URL(string: "https://example.com/two.jpg")!, state: .failed),
        ])
    record.status = .interrupted
    #expect(record.canResume)
    record.images[1].state = .skipped
    #expect(!record.canResume)
}

@Test func backgroundImageTransferManifestRoundTrips() throws {
    let transfer = BackgroundImageTransfer(
        url: URL(string: "https://example.com/image.jpg")!,
        referer: URL(string: "https://example.com/gallery")!,
        destination: URL(fileURLWithPath: "/tmp/image.jpg"), taskIdentifier: 42)
    let data = try JSONEncoder().encode(transfer)
    #expect(try JSONDecoder().decode(BackgroundImageTransfer.self, from: data) == transfer)
}

@Test func unknownDownloadStatusDoesNotHideHistory() throws {
    let status = try JSONDecoder().decode(DownloadStatus.self, from: Data("\"Future status\"".utf8))
    #expect(status == .unknown)
    #expect(status.needsAttention && !status.isRunning)
}

@Test func activeDownloadPhasesInterruptAfterRestart() {
    for status in DownloadStatus.allCases {
        var record = download(status)
        record.markInterrupted()
        if status.isRunning {
            #expect(record.status == .interrupted)
            #expect(!record.detail.isEmpty)
        } else {
            #expect(record.status == status)
        }
        record.markInterrupted()
        #expect(!record.isRunning)
    }
    #expect(download(.downloading).canCancel)
    #expect(!download(.cancelling).canCancel)
    #expect(!download(.finishing).canCancel)
}

@Test func downloadProgressIsBounded() {
    var record = download(.downloading)
    record.processed = 5
    #expect(record.progress == 0.5)
    record.processed = 99
    #expect(record.progress == 1)
    record.processed = -1
    #expect(record.progress == 0)
    record.total = 0
    #expect(record.progress == 0)
}

@Test func downloadHistoryFiltersComposeWithoutIncludingActiveTasks() {
    let records = DownloadStatus.allCases.map { download($0) }
    let completed = DownloadHistoryQuery(filter: .completed).history(from: records)
    #expect(Set(completed.map(\.status)) == [.completed, .completedWithErrors])
    let attention = DownloadHistoryQuery(filter: .needsAttention).history(from: records)
    #expect(Set(attention.map(\.status)) == [.completedWithErrors, .failed, .interrupted, .unknown])
    #expect(DownloadHistoryQuery(filter: .cancelled).history(from: records).count == 1)
    #expect(DownloadHistoryQuery().history(from: records).allSatisfy { !$0.isRunning })
    #expect(
        DownloadHistoryQuery(search: " EXAMPLE.COM ", filter: .completed).history(from: records).count == 2)
    #expect(DownloadHistoryQuery(search: " gallery ").history(from: records).count == 6)
    #expect(DownloadHistoryQuery(search: "no match").history(from: records).isEmpty)
}

@Test func downloadHistoryOrderingIsDeterministic() {
    var first = download(.completed)
    first.id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    var second = download(.failed)
    second.id = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    let recent = download(.cancelled, date: .now)
    let sorted = DownloadHistoryQuery().history(from: [second, recent, first])
    #expect(sorted.map(\.id) == [recent.id, first.id, second.id])
}

@Test func historyRemovalUsesConfirmationSnapshotAndProtectsActiveTasks() {
    let old = download(.completed)
    let active = download(.downloading)
    let cancelling = download(.cancelling)
    let finishing = download(.finishing)
    let newlyFinished = download(.completed)
    let records = [old, active, cancelling, finishing, newlyFinished]
    let requested = Set([old.id, active.id, cancelling.id, finishing.id, UUID()])
    let remaining = DownloadHistoryQuery.removing(requested, from: records)
    #expect(remaining.map(\.id) == [active.id, cancelling.id, finishing.id, newlyFinished.id])
    #expect(DownloadHistoryQuery.removing([], from: records) == records)
    // A task that finishes while the confirmation is open wasn't in its history snapshot.
    let snapshot = Set(DownloadHistoryQuery().history(from: [old, active]).map(\.id))
    var finished = active
    finished.status = .completed
    #expect(DownloadHistoryQuery.removing(snapshot, from: [old, finished]).map(\.id) == [active.id])
}
