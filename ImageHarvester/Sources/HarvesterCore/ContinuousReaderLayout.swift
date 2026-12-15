import Foundation

/// A page-relative position survives image decoding, window resizing and zoom changes.
public struct ContinuousReaderPosition: Equatable, Sendable {
    public var page: Int
    public var fraction: Double

    public init(page: Int, fraction: Double = 0) {
        self.page = max(0, page)
        self.fraction = fraction.isFinite ? min(1, max(0, fraction)) : 0
    }
}

public struct ContinuousReaderLayout: Sendable {
    public let frames: [CGRect]
    public let size: CGSize

    public init(count: Int, width: Double, ratios: [Int: Double]) {
        let width = max(1, width)
        let pageWidth = max(1, width - 32)
        var y = 16.0
        var frames: [CGRect] = []
        for page in 0..<max(0, count) {
            let ratio = ratios[page] ?? 1.4
            let height = pageWidth * (ratio.isFinite && ratio > 0 ? ratio : 1.4)
            frames.append(CGRect(x: 16, y: y, width: pageWidth, height: height))
            y += height + 16
        }
        self.frames = frames
        size = CGSize(width: width, height: y)
    }

    public func position(at offset: Double) -> ContinuousReaderPosition {
        guard !frames.isEmpty else { return ContinuousReaderPosition(page: 0) }
        var lower = 0
        var upper = frames.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if frames[middle].minY <= offset { lower = middle + 1 } else { upper = middle }
        }
        let page = max(0, lower - 1)
        let frame = frames[page]
        return ContinuousReaderPosition(page: page, fraction: (offset - frame.minY) / frame.height)
    }

    public func offset(for position: ContinuousReaderPosition) -> Double {
        guard !frames.isEmpty else { return 0 }
        let frame = frames[min(position.page, frames.count - 1)]
        return frame.minY + frame.height * position.fraction
    }

    public func readingPosition(offset: Double, viewportHeight: Double) -> ContinuousReaderPosition {
        // A short last page cannot reach the top, but reaching the bottom still finishes the book.
        if !frames.isEmpty, offset + viewportHeight >= size.height - 1 {
            return ContinuousReaderPosition(page: frames.count - 1, fraction: 1)
        }
        return position(at: offset)
    }

    /// Decode the viewport plus two neighbors, prioritizing the visible pages.
    public func requestedPages(offset: Double, height: Double) -> [Int] {
        guard !frames.isEmpty else { return [] }
        let first = position(at: offset).page
        let last = position(at: offset + max(0, height)).page
        let visible = Array(first...last)
        let neighbors = (max(0, first - 2)...min(frames.count - 1, last + 2))
            .filter { !visible.contains($0) }
        return visible + neighbors
    }
}
