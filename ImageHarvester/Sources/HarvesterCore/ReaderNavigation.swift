import Foundation

public struct ReaderLocation: Equatable, Sendable {
    public let page: Int
    public let count: Int
    public let mode: ReadingMode
    public let direction: ReadingDirection

    public init(
        page: Int, count: Int, mode: ReadingMode = .single,
        direction: ReadingDirection = .leftToRight
    ) {
        self.page = page
        self.count = max(0, count)
        self.mode = mode
        self.direction = direction
    }

    public var pages: [Int] {
        let pages = mode.pages(start: page, count: count)
        return direction.isRTL && mode != .continuous ? Array(pages.reversed()) : pages
    }
    public var canGoBack: Bool {
        direction.isRTL ? (pages.first ?? 0) < count - 1 : (pages.first ?? 0) > 0
    }
    public var canGoForward: Bool {
        direction.isRTL ? (pages.last ?? 0) > 0 : (pages.last ?? 0) < count - 1
    }
    public var label: String {
        guard let first = pages.first, let last = pages.last else { return "No pages" }
        let lower = min(first, last)
        let upper = max(first, last)
        return lower == upper ? "\(lower + 1) of \(count)" : "\(lower + 1)–\(upper + 1) of \(count)"
    }

    public func index(forPageNumber number: Int) -> Int? {
        guard number >= 1, number <= count else { return nil }
        return number - 1
    }

    public var next: Int {
        direction.isRTL
            ? mode.previous(start: pages.last ?? max(0, count - 1))
            : mode.next(start: pages.first ?? 0, count: count)
    }

    public var previous: Int {
        direction.isRTL
            ? mode.next(start: pages.first ?? 0, count: count)
            : mode.previous(start: pages.first ?? 0)
    }
}

/// Turn once at the end of a horizontal trackpad gesture, never during momentum or zoomed panning.
public struct ReaderPageSwipe: Sendable {
    public enum Phase: Sendable { case began, changed, ended, cancelled }
    public enum Direction: Sendable { case previous, next }
    private var active = false
    private var x = 0.0
    private var y = 0.0

    public init() {}

    public mutating func update(
        x deltaX: Double, y deltaY: Double, phase: Phase, atFit: Bool, momentum: Bool = false
    ) -> Direction? {
        guard atFit, !momentum else {
            reset()
            return nil
        }
        if phase == .began {
            reset()
            active = true
        }
        guard active else { return nil }
        if phase == .cancelled {
            reset()
            return nil
        }
        x += deltaX
        y += deltaY
        guard phase == .ended else { return nil }
        defer { reset() }
        guard abs(x) >= 70, abs(x) > abs(y) * 1.5 else { return nil }
        return x < 0 ? .next : .previous
    }

    private mutating func reset() {
        active = false
        x = 0
        y = 0
    }
}
