import Foundation

extension DownloadRecord {
    public var canRepair: Bool {
        status == .completedWithErrors && libraryID != nil && total == images.count
            && images.contains { $0.state == .failed } && !images.contains { $0.state == .pending }
    }
}

/// Rebuild into a different file. The old archive is the only source for saved images.
public struct ArchiveRepair: Sendable {
    public let record: DownloadRecord
    private let originalPageCount: Int
    private let pageMap: [Int]

    public func applying(to archive: LibraryItem, filename: String) throws -> LibraryItem {
        guard archive.id == record.libraryID, archive.pageCount == originalPageCount,
            pageMap.indices.contains(archive.lastPage),
            archive.bookmarks.allSatisfy({ pageMap.indices.contains($0) })
        else { throw HarvesterError.message("The archive changed during repair. Try again.") }
        var result = archive
        result.replacePages(filename: filename, count: record.saved, mapping: pageMap)
        return result
    }

    public static func prepare(
        record: DownloadRecord, source: URL, destination: URL,
        fetch: @Sendable (DownloadImage) async throws -> Data,
        progress: @Sendable (Int) async -> Void = { _ in }
    ) async throws -> ArchiveRepair {
        guard record.canRepair, !FileManager.default.fileExists(atPath: destination.path)
        else { throw HarvesterError.message("This download cannot be repaired.") }
        try Task.checkCancellation()
        let reader = try ArchiveSession(url: source)
        let count = reader.entries.count
        let saved = record.images.filter { $0.state == .saved }
        // Older versions saved successful entries sequentially. Resumed downloads also
        // record their exact ZIP page, which can differ from their position in the scan.
        let positions = saved.enumerated().map { $0.element.archivePage ?? $0.offset }
        guard saved.count == count, record.saved == count, Set(positions) == Set(0..<count) else {
            throw HarvesterError.message("The archive no longer matches its download record.")
        }
        let writer = try ArchiveWriter(url: destination)
        var repaired = record
        repaired.failures = 0
        repaired.skipped = 0
        repaired.saved = 0
        repaired.detail = ""
        var mapping = Array(repeating: 0, count: count)
        var existing = 0
        do {
            for (index, image) in record.images.enumerated() {
                try Task.checkCancellation()
                switch image.state {
                case .saved:
                    let page = positions[existing]
                    let bytes = try await reader.data(at: page)
                    try await writer.append(bytes, filter: record.filter, manualChoice: true)
                    mapping[page] = repaired.saved
                    existing += 1
                    repaired.images[index].archivePage = repaired.saved
                    repaired.saved += 1
                case .failed:
                    let bytes: Data
                    do {
                        bytes = try await fetch(image)
                        let metadata = try ImageCodec.metadata(bytes)
                        guard ImageFilter.formats.contains(metadata.format) else {
                            throw HarvesterError.message("Unsupported image format.")
                        }
                    } catch {
                        try Task.checkCancellation()
                        if error is CancellationError { throw CancellationError() }
                        repaired.failures += 1
                        repaired.detail = error.localizedDescription
                        await progress(index + 1)
                        continue
                    }
                    // A disk error aborts the repair, even when other downloads succeeded.
                    let added = try await writer.append(
                        bytes, filter: record.filter, manualChoice: image.manualChoice)
                    if added {
                        repaired.images[index].state = .saved
                        repaired.images[index].archivePage = repaired.saved
                        repaired.saved += 1
                    } else {
                        repaired.images[index].state = .skipped
                        repaired.skipped += 1
                    }
                case .skipped:
                    repaired.skipped += 1
                case .pending:
                    throw HarvesterError.message("Resume this download before retrying failed images.")
                }
                await progress(index + 1)
            }
            try Task.checkCancellation()
            await reader.close()
            let written = await writer.finish()
            let check = try ArchiveSession(url: destination)
            guard written == repaired.saved, check.entries.count == written else {
                throw HarvesterError.message("The repaired ZIP is incomplete.")
            }
            await check.close()
            repaired.status = repaired.failures == 0 ? .completed : .completedWithErrors
            repaired.processed = repaired.total
            return ArchiveRepair(record: repaired, originalPageCount: count, pageMap: mapping)
        } catch {
            await reader.close()
            _ = await writer.finish()
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }
}
