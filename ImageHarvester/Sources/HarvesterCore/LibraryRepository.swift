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
}
