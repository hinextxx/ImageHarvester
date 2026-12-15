import Foundation
import Testing

@testable import HarvesterCore

@Test func rollNavigationKeepsSinglePageAnchors() {
    let location = ReaderLocation(page: 7, count: 10, mode: .continuous)
    #expect(location.pages == [7])
    #expect(location.next == 8 && location.previous == 6)
    #expect(location.label == "8 of 10")
    #expect(ReaderLocation(page: 20, count: 10, mode: .continuous).pages == [9])
    #expect(ReaderLocation(page: 0, count: 0, mode: .continuous).pages.isEmpty)
}

@Test func continuousPositionRoundTripsWithinTallPage() {
    let layout = ContinuousReaderLayout(count: 10, width: 800, ratios: [3: 6])
    let position = ContinuousReaderPosition(page: 3, fraction: 0.63)
    let restored = layout.position(at: layout.offset(for: position))
    #expect(restored.page == position.page)
    #expect(abs(restored.fraction - position.fraction) < 0.00001)
    #expect(abs(layout.frames[3].height - 4608) < 0.00001)
}

@Test func continuousAnchorSurvivesDecodeAndResize() {
    let placeholder = ContinuousReaderLayout(count: 10, width: 800, ratios: [:])
    let anchor = placeholder.position(at: placeholder.offset(for: .init(page: 6, fraction: 0.4)))
    let decoded = ContinuousReaderLayout(count: 10, width: 500, ratios: [0: 0.5, 1: 2, 6: 3])
    let restored = decoded.position(at: decoded.offset(for: anchor))
    #expect(restored.page == 6)
    #expect(abs(restored.fraction - 0.4) < 0.00001)
}

@Test func continuousLoadingIsViewportBoundedAndVisibleFirst() {
    let layout = ContinuousReaderLayout(count: 1000, width: 800, ratios: [:])
    let offset = layout.offset(for: .init(page: 500))
    #expect(layout.requestedPages(offset: offset, height: 600) == [500, 498, 499, 501, 502])
    #expect(layout.requestedPages(offset: 0, height: 600) == [0, 1, 2])
    let last = layout.requestedPages(offset: layout.offset(for: .init(page: 999)), height: 600)
    #expect(last == [999, 997, 998])
}

@Test func continuousLayoutHandlesEmptyGapsAndInvalidOffsets() {
    let empty = ContinuousReaderLayout(count: 0, width: 0, ratios: [:])
    #expect(empty.requestedPages(offset: 10, height: 10).isEmpty)
    #expect(empty.offset(for: .init(page: 99)) == 0)
    let layout = ContinuousReaderLayout(count: 3, width: 800, ratios: [0: .nan, 1: -1])
    #expect(layout.frames.allSatisfy { $0.height.isFinite && $0.height > 0 })
    #expect(layout.position(at: -100).page == 0)
    #expect(layout.position(at: 99999).page == 2)
    #expect(ContinuousReaderPosition(page: -1, fraction: .nan) == .init(page: 0))
}

@Test func libraryReadingPositionIsBackwardCompatible() throws {
    let item = LibraryItem(title: "Legacy", filename: "legacy.zip", pageCount: 10)
    let data = try JSONEncoder().encode(item)
    #expect(!String(decoding: data, as: UTF8.self).contains("lastScrollFraction"))
    #expect(try JSONDecoder().decode(LibraryItem.self, from: data).lastScrollFraction == nil)
    var roll = item
    roll.lastPage = 6
    roll.lastScrollFraction = 0.42
    let restored = try JSONDecoder().decode(LibraryItem.self, from: JSONEncoder().encode(roll))
    #expect(restored.lastPage == 6 && restored.lastScrollFraction == 0.42)
}

@Test func continuousShortFinalPageReportsCompletion() {
    let layout = ContinuousReaderLayout(count: 3, width: 800, ratios: [2: 0.3])
    let bottom = layout.size.height - 600
    #expect(layout.position(at: bottom).page == 1)
    #expect(layout.readingPosition(offset: bottom, viewportHeight: 600) == .init(page: 2, fraction: 1))
}

@Test func rightToLeftNavigationReversesLogicalTurnsAndSpreads() {
    let location = ReaderLocation(
        page: 6, count: 9, mode: .double, direction: .rightToLeft)
    #expect(location.pages == [7, 6])
    #expect(location.next == 4)
    #expect(location.previous == 8)
    #expect(location.canGoForward)
    #expect(location.canGoBack)
}
