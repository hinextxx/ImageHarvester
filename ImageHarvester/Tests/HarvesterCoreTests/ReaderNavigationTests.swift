import Testing

@testable import HarvesterCore

@Test func readerLocationHandlesEmptyAndSinglePageArchives() {
    for count in [-3, 0] {
        let location = ReaderLocation(page: 9, count: count)
        #expect(location.pages.isEmpty)
        #expect(!location.canGoBack && !location.canGoForward)
        #expect(location.label == "No pages")
        #expect(location.index(forPageNumber: 1) == nil)
    }
    let only = ReaderLocation(page: 0, count: 1, mode: .double)
    #expect(only.label == "1 of 1")
    #expect(only.next == 0 && only.previous == 0)
    #expect(!only.canGoBack && !only.canGoForward)
}

@Test func readerPageJumpIsOneBasedAndPreservesSpreadAnchor() {
    let single = ReaderLocation(page: 1, count: 3)
    #expect(single.label == "2 of 3")
    let double = ReaderLocation(page: single.page, count: 3, mode: .double)
    #expect(double.pages == [0, 1])
    #expect(double.label == "1–2 of 3")
    #expect(double.page == 1)
    #expect(double.index(forPageNumber: 2) == 1)
    #expect(double.index(forPageNumber: 0) == nil)
    #expect(double.index(forPageNumber: 4) == nil)
    let backToSingle = ReaderLocation(page: double.page, count: 3)
    #expect(backToSingle.pages == [1])
}

@Test func readerLastOddSpreadNeverAdvancesPastEnd() {
    let first = ReaderLocation(page: 0, count: 3, mode: .double)
    #expect(first.next == 2)
    let last = ReaderLocation(page: first.next, count: 3, mode: .double)
    #expect(last.label == "3 of 3")
    #expect(last.canGoBack && !last.canGoForward)
    #expect(last.next == 2 && last.previous == 0)
    #expect(ReaderLocation(page: 100, count: 3).pages == [2])
    #expect(ReaderLocation(page: -100, count: 3).pages == [0])
}

@Test func trackpadTurnsExactlyOnceAtGestureEnd() {
    var swipe = ReaderPageSwipe()
    #expect(swipe.update(x: -20, y: 0, phase: .began, atFit: true) == nil)
    #expect(swipe.update(x: -80, y: 5, phase: .changed, atFit: true) == nil)
    #expect(swipe.update(x: 0, y: 0, phase: .ended, atFit: true) == .next)
    #expect(swipe.update(x: -90, y: 0, phase: .ended, atFit: true) == nil)
    #expect(swipe.update(x: -90, y: 0, phase: .changed, atFit: true, momentum: true) == nil)
    #expect(swipe.update(x: 80, y: 0, phase: .began, atFit: true) == nil)
    #expect(swipe.update(x: 0, y: 0, phase: .ended, atFit: true) == .previous)
}

@Test func trackpadIgnoresVerticalShortAndCancelledGestures() {
    for (x, y) in [(20.0, 0.0), (80, 100), (80, 60)] {
        var swipe = ReaderPageSwipe()
        #expect(swipe.update(x: x, y: y, phase: .began, atFit: true) == nil)
        #expect(swipe.update(x: 0, y: 0, phase: .ended, atFit: true) == nil)
    }
    var swipe = ReaderPageSwipe()
    #expect(swipe.update(x: 100, y: 0, phase: .began, atFit: true) == nil)
    #expect(swipe.update(x: 0, y: 0, phase: .cancelled, atFit: true) == nil)
    #expect(swipe.update(x: 0, y: 0, phase: .ended, atFit: true) == nil)
}

@Test func trackpadZoomedPanningAndMomentumNeverTurnPages() {
    var swipe = ReaderPageSwipe()
    #expect(swipe.update(x: 100, y: 0, phase: .began, atFit: false) == nil)
    #expect(swipe.update(x: 100, y: 0, phase: .ended, atFit: false) == nil)
    #expect(swipe.update(x: 100, y: 0, phase: .began, atFit: true) == nil)
    #expect(swipe.update(x: 0, y: 0, phase: .changed, atFit: false) == nil)
    #expect(swipe.update(x: 0, y: 0, phase: .ended, atFit: true) == nil)
    #expect(swipe.update(x: 100, y: 0, phase: .began, atFit: true, momentum: true) == nil)
    #expect(swipe.update(x: 0, y: 0, phase: .ended, atFit: true, momentum: true) == nil)
}
