import Foundation
import Testing

@testable import HarvesterCore

private let opened = Date(timeIntervalSince1970: 100)

@Test func archiveTitleRequiresTextAndNormalizesWhitespace() {
    #expect(ArchiveTitle.normalized("\t \n　") == nil)
    #expect(ArchiveTitle.normalized("  Café\n春日\tAlbum  ") == "Café 春日 Album")
}

@Test func libraryStatusIsInferredForLegacyArchives() throws {
    let data = Data(
        """
        {"id":"00000000-0000-0000-0000-000000000001","title":"Archive","filename":"legacy.zip",
         "pageCount":4,"createdAt":0,"lastPage":0}
        """.utf8)
    var item = try JSONDecoder().decode(LibraryItem.self, from: data)
    #expect(item.readingStatus == .unread)
    #expect(item.percentRead == 0)
    #expect(item.lastReadingDirection == .leftToRight)
    item.lastOpenedAt = opened
    #expect(item.readingStatus == .reading)
    item.lastOpenedAt = nil
    item.lastPage = 2
    #expect(item.readingStatus == .reading)
    #expect(item.percentRead == 75)
    item.lastPage = 3
    #expect(item.readingStatus == .read)
    item.lastScrollFraction = 0.5
    #expect(item.readingStatus == .reading)
    item.lastScrollFraction = 1
    #expect(item.readingStatus == .read)
}

@Test func libraryStatusFiltersComposeAndExcludeHiddenSelections() {
    let unread = LibraryItem(title: "Sea", filename: "a.zip", pageCount: 4, favorite: true)
    var reading = LibraryItem(title: "Sea II", filename: "b.zip", pageCount: 4, favorite: true)
    reading.markOpened(at: opened)
    var read = LibraryItem(title: "Sky", filename: "c.zip", pageCount: 1)
    read.markRead(true)
    let items = [unread, reading, read]
    let query = LibraryQuery(search: "sea", favoritesOnly: true, readingStatus: .reading)
    #expect(query.items(from: items) == [reading])
    #expect(query.selected(from: items, ids: [unread.id, reading.id, read.id]) == [reading])
    #expect(LibraryQuery(readingStatus: .unread).items(from: items) == [unread])
    #expect(LibraryQuery(readingStatus: .read).items(from: items) == [read])
    #expect(LibraryQuery(favoritesOnly: true, readingStatus: .read).items(from: items).isEmpty)
}

@Test func libraryManualReadStateAndRenamingPreservePositionAndBookmarks() throws {
    var item = LibraryItem(
        title: "Original", filename: "a.zip", pageCount: 4,
        lastPage: 2, lastScrollFraction: 0.3, lastOpenedAt: opened, bookmarks: [1, 3], favorite: true)
    item.title = try #require(ArchiveTitle.normalized("  Revised  "))
    item.markRead(true)
    let decoded = try JSONDecoder().decode(LibraryItem.self, from: JSONEncoder().encode(item))
    #expect(decoded.readingStatus == .read && decoded.percentRead == 100)
    #expect(decoded.title == "Revised" && decoded.filename == "a.zip" && decoded.id == item.id)
    item.markRead(false)
    var unread = try JSONDecoder().decode(LibraryItem.self, from: JSONEncoder().encode(item))
    #expect(unread.readingStatus == .unread && unread.percentRead == 0)
    #expect(unread.favorite && unread.bookmarks == [1, 3])
    #expect(unread.lastPage == 2 && unread.lastScrollFraction == 0.3)
    #expect(unread.lastOpenedAt == opened)
    unread.markOpened(at: opened.addingTimeInterval(1))
    #expect(unread.readingStatus == .reading)
}

@Test func completionRespectsReaderLayoutAndDirection() throws {
    var item = LibraryItem(title: "Pairs", filename: "pairs.zip", pageCount: 4)
    item.savePosition(.init(page: 2, count: 4, mode: .double), scrollFraction: nil)
    #expect(item.readingStatus == .read)
    item.savePosition(.init(page: 0, count: 4), scrollFraction: nil)
    #expect(item.readingStatus == .read)
    item.markRead(false)
    item.markOpened(at: opened)
    item.savePosition(.init(page: 3, count: 4, mode: .continuous), scrollFraction: 0.2)
    #expect(item.readingStatus == .reading && item.percentRead == 80)
    item.savePosition(.init(page: 3, count: 4, mode: .continuous), scrollFraction: 1)
    #expect(item.readingStatus == .read)
    item.markRead(false)
    item.markOpened(at: opened)
    item.savePosition(.init(page: 3, count: 4, direction: .rightToLeft), scrollFraction: nil)
    #expect(item.readingStatus == .reading && item.percentRead == 25)
    let decoded = try JSONDecoder().decode(LibraryItem.self, from: JSONEncoder().encode(item))
    #expect(decoded.lastReadingDirection == .rightToLeft)
    item.savePosition(.init(page: 1, count: 4, mode: .double, direction: .rightToLeft), scrollFraction: nil)
    #expect(item.readingStatus == .read)
}

@Test func customCaptureTitlesProduceSafeZIPNames() {
    let id = UUID(uuidString: "ABCDEF12-0000-0000-0000-000000000000")!
    #expect(ArchiveTitle.filename(for: ".A/B:C", id: id, useTitle: true) == "A-B-C-ABCDEF12.zip")
    #expect(ArchiveTitle.filename(for: "Edited", id: id, useTitle: false) == "Capture-ABCDEF12.zip")
    let long = ArchiveTitle.filename(for: String(repeating: "👨‍👧‍👦", count: 60), id: id, useTitle: true)
    #expect(long.utf8.count <= 255 && long.hasSuffix("-ABCDEF12.zip"))
}
