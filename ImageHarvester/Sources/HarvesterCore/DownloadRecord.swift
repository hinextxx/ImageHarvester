import Foundation

public enum DownloadStatus: String, CaseIterable, Codable, Sendable {
    case downloading = "Downloading"
    case cancelling = "Cancelling"
    case finishing = "Finishing"
    case completed = "Completed"
    case completedWithErrors = "Completed with errors"
    case cancelled = "Cancelled"
    case failed = "Failed"
    case interrupted = "Interrupted"
    case unknown = "Unknown"

    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: value) ?? .unknown
    }

    public var isRunning: Bool { self == .downloading || self == .cancelling || self == .finishing }
    public var needsAttention: Bool {
        self == .completedWithErrors || self == .failed || self == .interrupted || self == .unknown
    }
    public var isCompleted: Bool { self == .completed || self == .completedWithErrors }
}

public enum DownloadImageState: String, Codable, Sendable {
    case pending
    case saved
    case skipped
    case failed
}

public struct DownloadImage: Codable, Equatable, Sendable, Identifiable {
    public let url: URL
    public let referer: URL?
    public var manualChoice: Bool?
    public var state: DownloadImageState
    public var archivePage: Int?
    public var id: URL { url }

    public init(
        url: URL, referer: URL? = nil, manualChoice: Bool? = nil,
        state: DownloadImageState = .pending
    ) {
        self.url = url
        self.referer = referer
        self.manualChoice = manualChoice
        self.state = state
    }

    private enum CodingKeys: String, CodingKey { case url, referer, manualChoice, state, archivePage }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        url = try values.decode(URL.self, forKey: .url)
        referer = try values.decodeIfPresent(URL.self, forKey: .referer)
        manualChoice = try values.decodeIfPresent(Bool.self, forKey: .manualChoice)
        state = try values.decodeIfPresent(DownloadImageState.self, forKey: .state) ?? .pending
        archivePage = try values.decodeIfPresent(Int.self, forKey: .archivePage)
    }
}

public struct BackgroundImageTransfer: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let downloadID: UUID?
    public let url: URL
    public let referer: URL?
    public let destination: URL
    public var taskIdentifier: Int?

    public init(
        id: UUID = UUID(), downloadID: UUID? = nil, url: URL, referer: URL? = nil, destination: URL,
        taskIdentifier: Int? = nil
    ) {
        self.id = id
        self.downloadID = downloadID
        self.url = url
        self.referer = referer
        self.destination = destination
        self.taskIdentifier = taskIdentifier
    }
}

public struct DownloadRecord: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var source: URL
    public var sources: [URL]
    public var total: Int
    public var processed = 0
    public var saved = 0
    public var skipped = 0
    public var failures = 0
    public var status = DownloadStatus.downloading
    public var detail = ""
    public var libraryID: UUID?
    public var createdAt: Date
    public var images: [DownloadImage]
    public var filter: ImageFilter
    public var useTitle: Bool

    public init(
        id: UUID = UUID(), title: String, source: URL, sources: [URL] = [], total: Int,
        createdAt: Date = .now,
        images: [DownloadImage] = [], filter: ImageFilter = ImageFilter(), useTitle: Bool = true
    ) {
        self.id = id
        self.title = title
        self.source = source
        self.sources = sources.isEmpty ? [source] : sources
        self.total = total
        self.createdAt = createdAt
        self.images = images
        self.filter = filter
        self.useTitle = useTitle
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, source, sources, total, processed, saved, skipped, failures, status, detail
        case libraryID, createdAt, images, filter, useTitle
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        title = try values.decode(String.self, forKey: .title)
        source = try values.decode(URL.self, forKey: .source)
        sources = try values.decodeIfPresent([URL].self, forKey: .sources) ?? [source]
        total = try values.decode(Int.self, forKey: .total)
        processed = try values.decodeIfPresent(Int.self, forKey: .processed) ?? 0
        saved = try values.decodeIfPresent(Int.self, forKey: .saved) ?? 0
        skipped = try values.decodeIfPresent(Int.self, forKey: .skipped) ?? 0
        failures = try values.decodeIfPresent(Int.self, forKey: .failures) ?? 0
        status = try values.decodeIfPresent(DownloadStatus.self, forKey: .status) ?? .unknown
        detail = try values.decodeIfPresent(String.self, forKey: .detail) ?? ""
        libraryID = try values.decodeIfPresent(UUID.self, forKey: .libraryID)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        images = try values.decodeIfPresent([DownloadImage].self, forKey: .images) ?? []
        filter = try values.decodeIfPresent(ImageFilter.self, forKey: .filter) ?? ImageFilter()
        useTitle = try values.decodeIfPresent(Bool.self, forKey: .useTitle) ?? true
    }

    public var isRunning: Bool { status.isRunning }
    public var canCancel: Bool { status == .downloading }
    public var canRetry: Bool {
        !images.isEmpty && [.completedWithErrors, .failed, .interrupted, .cancelled].contains(status)
    }
    public var canResume: Bool {
        !images.isEmpty && [.failed, .interrupted, .cancelled].contains(status)
            && images.contains { $0.state == .pending || $0.state == .failed }
    }
    public var progress: Double {
        total > 0 ? min(1, max(0, Double(processed) / Double(total))) : 0
    }

    public mutating func markInterrupted() {
        guard isRunning else { return }
        status = .interrupted
        detail =
            "The app closed before this capture finished. Retry the saved task or capture the page again."
    }
}

public struct DownloadHistoryQuery: Sendable {
    public enum Filter: String, CaseIterable, Sendable {
        case all = "All History"
        case completed = "Completed"
        case needsAttention = "Needs Attention"
        case cancelled = "Cancelled"
    }

    public var search: String
    public var filter: Filter
    public init(search: String = "", filter: Filter = .all) {
        self.search = search
        self.filter = filter
    }

    public func history(from records: [DownloadRecord]) -> [DownloadRecord] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return records.filter { record in
            guard !record.isRunning else { return false }
            let matchesStatus: Bool
            switch filter {
            case .all: matchesStatus = true
            case .completed: matchesStatus = record.status.isCompleted
            case .needsAttention: matchesStatus = record.status.needsAttention
            case .cancelled: matchesStatus = record.status == .cancelled
            }
            return matchesStatus
                && (term.isEmpty || record.title.localizedStandardContains(term)
                    || record.source.absoluteString.localizedStandardContains(term))
        }.sorted {
            if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
            return $0.id.uuidString < $1.id.uuidString
        }
    }

    /// Revalidate a confirmation's snapshot; active tasks can never be cleared.
    public static func removing(_ ids: Set<UUID>, from records: [DownloadRecord]) -> [DownloadRecord] {
        records.filter { $0.isRunning || !ids.contains($0.id) }
    }
}
