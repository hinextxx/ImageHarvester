import Foundation
import Testing

@testable import HarvesterCore

private func archive(_ title: String, favorite: Bool = false, date: TimeInterval = 0) -> LibraryItem {
    LibraryItem(
        title: title, filename: title + ".zip", pageCount: 2,
        createdAt: Date(timeIntervalSince1970: date), favorite: favorite)
}

@Test func librarySearchAndFavoritesCompose() {
    let cafe = archive("Cafe Collection", favorite: true)
    let other = archive("Cafe Sketches")
    let items = [cafe, other, archive("Mountains", favorite: true)]
    #expect(LibraryQuery(search: " cafe ", favoritesOnly: true).items(from: items) == [cafe])
    #expect(LibraryQuery(search: "missing").items(from: items).isEmpty)
    #expect(LibraryQuery(search: " \n ").items(from: items).count == 3)
    #expect(LibraryQuery(favoritesOnly: true).items(from: [other]).isEmpty)
}

@Test func librarySortingIsNaturalAndStable() {
    let second = archive("Volume 2", date: 10)
    let tenth = archive("Volume 10", date: 20)
    #expect(LibraryQuery(sort: .title).items(from: [tenth, second]) == [second, tenth])
    #expect(LibraryQuery().items(from: [second, tenth]) == [tenth, second])
    let duplicate = archive("Volume 2", date: 10)
    let items = [second, duplicate]
    for sort in LibraryQuery.Sort.allCases {
        let query = LibraryQuery(sort: sort)
        #expect(query.items(from: items) == query.items(from: items.reversed()))
    }
}

@Test func libraryCanSortByRecentlyOpened() {
    var old = archive("Old", date: 100)
    var opened = archive("Opened", date: 10)
    old.lastOpenedAt = Date(timeIntervalSince1970: 200)
    opened.lastOpenedAt = Date(timeIntervalSince1970: 300)
    #expect(LibraryQuery(sort: .recentlyOpened).items(from: [old, opened]) == [opened, old])
}

@Test func libraryActionsExcludeHiddenDeletedAndStaleSelections() {
    let first = archive("First", favorite: true)
    let second = archive("Second")
    let selected: Set<UUID> = [first.id, second.id, UUID()]
    let items = [first, second]
    #expect(LibraryQuery(favoritesOnly: true).selected(from: items, ids: selected) == [first])
    #expect(LibraryQuery(search: "second").selected(from: items, ids: selected) == [second])
    #expect(LibraryQuery().selected(from: [first], ids: selected) == [first])
    #expect(LibraryQuery().selected(from: [], ids: selected).isEmpty)
    #expect(LibraryQuery().selected(from: items, ids: []).isEmpty)
}
