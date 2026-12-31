import Foundation

public enum HarvesterError: LocalizedError, Sendable {
    case message(String)
    public var errorDescription: String? {
        switch self {
        case .message(let text): text
        }
    }
}

public struct ImageMetadata: Codable, Sendable, Equatable {
    public var width: Int
    public var height: Int
    public var format: String
    public init(width: Int, height: Int, format: String) {
        self.width = width
        self.height = height
        self.format = format
    }
}

public struct CaptureImage: Identifiable, Sendable, Equatable {
    public var id: URL { url }
    public let url: URL
    public let referer: URL?
    public init(url: URL, referer: URL? = nil) {
        self.url = url
        self.referer = referer
    }
}

public struct CaptureResult: Sendable {
    public let url: URL
    public let title: String
    public let images: [CaptureImage]
    public let sources: [URL]

    public init(url: URL, title: String, images: [CaptureImage], sources: [URL] = []) {
        self.url = url
        self.title = title
        self.images = images.map { image in
            image.referer == nil ? CaptureImage(url: image.url, referer: url) : image
        }
        self.sources = sources.isEmpty ? [url] : sources
    }
}

public struct ImageFilter: Codable, Sendable, Equatable {
    public static let formats = ["JPEG", "PNG", "GIF", "WEBP", "HEIC", "AVIF", "TIFF", "BMP"]
    public var minimumWidth: Int = 0
    public var minimumHeight: Int = 0
    public var formats: Set<String> = Set(Self.formats)
    public init() {}
    public func accepts(_ metadata: ImageMetadata) -> Bool {
        metadata.width >= max(0, minimumWidth) && metadata.height >= max(0, minimumHeight)
            && formats.contains(metadata.format)
    }
    public func keeps(_ metadata: ImageMetadata?, manualChoice: Bool? = nil) -> Bool {
        manualChoice ?? metadata.map(accepts) ?? true
    }
}

public struct LibraryItem: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var title: String
    public private(set) var filename: String
    public let source: URL?
    public private(set) var pageCount: Int
    public let createdAt: Date
    public var lastPage: Int
    public var lastScrollFraction: Double?
    public var lastOpenedAt: Date?
    public var lastReadingDirection: ReadingDirection = .leftToRight
    private var savedReadingStatus: ReadingStatus?
    public var bookmarks: Set<Int>
    public var favorite: Bool
    public init(
        id: UUID = UUID(), title: String, filename: String, source: URL? = nil,
        pageCount: Int, createdAt: Date = .now, lastPage: Int = 0,
        lastScrollFraction: Double? = nil, lastOpenedAt: Date? = nil,
        bookmarks: Set<Int> = [], favorite: Bool = false
    ) {
        self.id = id
        self.title = title
        self.filename = filename
        self.source = source
        self.pageCount = pageCount
        self.createdAt = createdAt
        self.lastPage = lastPage
        self.lastScrollFraction = lastScrollFraction
        self.lastOpenedAt = lastOpenedAt
        self.bookmarks = bookmarks
        self.favorite = favorite
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, filename, source, pageCount, createdAt, lastPage, lastScrollFraction
        case lastOpenedAt, lastReadingDirection, savedReadingStatus, bookmarks, favorite
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        title = try values.decode(String.self, forKey: .title)
        filename = try values.decode(String.self, forKey: .filename)
        source = try values.decodeIfPresent(URL.self, forKey: .source)
        pageCount = try values.decode(Int.self, forKey: .pageCount)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        lastPage = try values.decode(Int.self, forKey: .lastPage)
        lastScrollFraction = try values.decodeIfPresent(Double.self, forKey: .lastScrollFraction)
        lastOpenedAt = try values.decodeIfPresent(Date.self, forKey: .lastOpenedAt)
        lastReadingDirection =
            try values.decodeIfPresent(ReadingDirection.self, forKey: .lastReadingDirection) ?? .leftToRight
        savedReadingStatus = try values.decodeIfPresent(ReadingStatus.self, forKey: .savedReadingStatus)
        bookmarks = try values.decodeIfPresent(Set<Int>.self, forKey: .bookmarks) ?? []
        favorite = try values.decodeIfPresent(Bool.self, forKey: .favorite) ?? false
    }
}

public enum ArchiveTitle {
    public static func filename(for title: String, id: UUID, useTitle: Bool) -> String {
        var stem = "Capture"
        if useTitle, let title = normalized(title) {
            let reserved = CharacterSet(charactersIn: "/\\:").union(.controlCharacters)
            let cleaned = title.components(separatedBy: reserved).joined(separator: "-")
                .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            // Bound UTF-8 bytes as well as characters for CJK titles and combined emoji.
            var prefix = ""
            for character in cleaned.prefix(60) {
                guard prefix.utf8.count + character.utf8.count <= 232 else { break }
                prefix.append(character)
            }
            if !prefix.isEmpty { stem = prefix }
        }
        return "\(stem)-\(id.uuidString.prefix(8)).zip"
    }

    public static func normalized(_ value: String) -> String? {
        let title = value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return title.isEmpty ? nil : title
    }
}

public enum ReadingStatus: String, CaseIterable, Codable, Sendable {
    case unread = "Unread"
    case reading = "Reading"
    case read = "Read"
}

extension LibraryItem {
    public var readingStatus: ReadingStatus {
        if let savedReadingStatus { return savedReadingStatus }
        // Previous libraries only recorded the position and the last time an archive was opened.
        guard lastOpenedAt != nil || lastPage > 0 || lastScrollFraction != nil else { return .unread }
        return lastPage == pageCount - 1 && (lastScrollFraction ?? 1) >= 1 ? .read : .reading
    }

    public var percentRead: Int {
        switch readingStatus {
        case .unread: return 0
        case .read: return 100
        case .reading:
            let index = lastReadingDirection.isRTL ? pageCount - 1 - lastPage : lastPage
            let fraction = (Double(index) + (lastScrollFraction ?? 1)) / Double(max(1, pageCount))
            return min(99, max(1, Int(fraction * 100)))
        }
    }

    mutating func replacePages(filename: String, count: Int, mapping: [Int]) {
        let status = readingStatus
        if status != .unread || lastOpenedAt != nil || lastPage != 0 || lastScrollFraction != nil {
            lastPage = mapping[lastPage]
        }
        bookmarks = Set(bookmarks.map { mapping[$0] })
        pageCount = count
        self.filename = filename
        savedReadingStatus = status
    }

    // Manual labels never move the saved position or clear bookmarks.
    public mutating func markRead(_ read: Bool) {
        savedReadingStatus = read ? .read : .unread
    }

    public mutating func markOpened(at date: Date) {
        if readingStatus != .read { savedReadingStatus = .reading }
        lastOpenedAt = date
    }

    public mutating func savePosition(_ location: ReaderLocation, scrollFraction: Double?) {
        guard pageCount > 0, location.count > 0 else { return }
        let wasRead = readingStatus == .read
        lastPage = min(max(0, location.page), pageCount - 1)
        lastReadingDirection = location.direction
        lastScrollFraction = scrollFraction.map { min(1, max(0, $0)) }
        let finished =
            location.mode == .continuous
            ? lastPage == pageCount - 1 && lastScrollFraction == 1
            : !location.canGoForward
        savedReadingStatus = wasRead || finished ? .read : .reading
    }
}

public enum ReadingMode: String, CaseIterable, Codable, Sendable {
    case single = "Single"
    case double = "Double"
    case continuous = "Roll"
    public var step: Int { self == .double ? 2 : 1 }
    public func pages(start: Int, count: Int) -> [Int] {
        guard count > 0 else { return [] }
        let clamped = min(max(start, 0), count - 1)
        if self == .continuous { return [clamped] }
        let aligned = clamped / step * step
        return Array(aligned..<min(aligned + step, count))
    }
    public func next(start: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min((max(0, start) / step + 1) * step, (count - 1) / step * step)
    }
    public func previous(start: Int) -> Int { max(0, (start / step - 1) * step) }
}

public enum ReadingDirection: String, CaseIterable, Codable, Sendable {
    case leftToRight = "Left to Right"
    case rightToLeft = "Right to Left"

    public var isRTL: Bool { self == .rightToLeft }
}
