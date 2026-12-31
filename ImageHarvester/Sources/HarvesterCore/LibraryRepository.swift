import Foundation

public actor LibraryRepository {
    public let root: URL
    public init(root: URL) throws {
        self.root = root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    public func load() throws -> [LibraryItem] {
        let url = root.appendingPathComponent("library.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let items = try JSONDecoder().decode([LibraryItem].self, from: Data(contentsOf: url))
        guard Set(items.map(\.id)).count == items.count,
            items.allSatisfy({ item in
                !item.filename.isEmpty && item.filename != "." && item.filename != ".."
                    && item.filename == URL(fileURLWithPath: item.filename).lastPathComponent
                    && item.pageCount > 0 && item.lastPage >= 0 && item.lastPage < item.pageCount
                    && item.bookmarks.allSatisfy { bookmark in bookmark >= 0 && bookmark < item.pageCount }
            })
        else {
            throw HarvesterError.message("The native library index contains invalid entries.")
        }
        return items
    }
    public func save(_ items: [LibraryItem]) throws {
        try JSONEncoder().encode(items).write(
            to: root.appendingPathComponent("library.json"), options: .atomic)
    }

    // The index write commits the repair. A short-lived journal lets a restart finish
    // the history write if the app stops between the two atomic replacements.
    private struct PendingRepair: Codable {
        let record: DownloadRecord
        let filename: String
    }

    public static func commitRepair(
        root: URL, library: [LibraryItem], history: [DownloadRecord], repaired: DownloadRecord
    ) throws {
        guard let item = library.first(where: { $0.id == repaired.libraryID }),
            history.contains(repaired), item.pageCount == repaired.saved
        else { throw HarvesterError.message("The repaired archive does not match the library.") }
        let journal = root.appendingPathComponent("repair.json")
        let encoder = JSONEncoder()
        let index = try encoder.encode(library)
        let records = try encoder.encode(history)
        try encoder.encode(PendingRepair(record: repaired, filename: item.filename))
            .write(to: journal, options: .atomic)
        do {
            try index.write(to: root.appendingPathComponent("library.json"), options: .atomic)
        } catch {
            try? FileManager.default.removeItem(at: journal)
            throw error
        }
        // After the index commits the new ZIP must stay in place, even on a history error.
        if (try? records.write(to: root.appendingPathComponent("downloads.json"), options: .atomic)) != nil {
            try? FileManager.default.removeItem(at: journal)
        }
    }

    public func recoverRepair(library: [LibraryItem], history: [DownloadRecord]) throws -> [DownloadRecord] {
        let journal = root.appendingPathComponent("repair.json")
        guard FileManager.default.fileExists(atPath: journal.path) else { return history }
        let pending = try JSONDecoder().decode(PendingRepair.self, from: Data(contentsOf: journal))
        var records = history
        if library.contains(where: { $0.id == pending.record.libraryID && $0.filename == pending.filename }),
            let index = records.firstIndex(where: { $0.id == pending.record.id })
        {
            records[index] = pending.record
            try JSONEncoder().encode(records).write(
                to: root.appendingPathComponent("downloads.json"), options: .atomic)
        }
        try FileManager.default.removeItem(at: journal)
        return records
    }
}
