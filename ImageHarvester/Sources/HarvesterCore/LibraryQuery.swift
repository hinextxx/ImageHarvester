import Foundation

public struct LibraryQuery: Sendable {
    public enum Sort: String, CaseIterable, Sendable {
        case recent = "Recently Added"
        case recentlyOpened = "Recently Opened"
        case title = "Title"
    }

    public var search: String
    public var favoritesOnly: Bool
    public var sort: Sort
    public var readingStatus: ReadingStatus?

    public init(
        search: String = "", favoritesOnly: Bool = false, sort: Sort = .recent,
        readingStatus: ReadingStatus? = nil
    ) {
        self.search = search
        self.favoritesOnly = favoritesOnly
        self.sort = sort
        self.readingStatus = readingStatus
    }

    public func items(from library: [LibraryItem]) -> [LibraryItem] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return library.filter {
            (!favoritesOnly || $0.favorite)
                && (readingStatus == nil || $0.readingStatus == readingStatus)
                && (term.isEmpty || $0.title.localizedStandardContains(term))
        }.sorted {
            switch sort {
            case .recent:
                if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
            case .recentlyOpened:
                let lhs = $0.lastOpenedAt ?? $0.createdAt
                let rhs = $1.lastOpenedAt ?? $1.createdAt
                if lhs != rhs { return lhs > rhs }
            case .title:
                let order = $0.title.localizedStandardCompare($1.title)
                if order != .orderedSame { return order == .orderedAscending }
            }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    // Actions resolve against the visible snapshot, never hidden or stale selections.
    public func selected(from library: [LibraryItem], ids: Set<UUID>) -> [LibraryItem] {
        items(from: library).filter { ids.contains($0.id) }
    }
}
