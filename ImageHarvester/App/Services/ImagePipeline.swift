import CoreGraphics
import Foundation
import HarvesterCore

struct LoadedImage: Sendable {
    let image: CGImage
    let metadata: ImageMetadata
}

actor ImagePipeline {
    static let shared = ImagePipeline()
    private let client = WebClient()
    private let cache = NSCache<NSURL, NSData>()
    private var requests: [URL: Task<Data, Error>] = [:]
    init() { cache.totalCostLimit = 64 * 1024 * 1024 }

    func remote(_ url: URL, referer: URL?) async throws -> LoadedImage {
        let data: Data
        if let cached = cache.object(forKey: url as NSURL) {
            data = cached as Data
        } else {
            let task = requests[url] ?? Task { try await client.image(url, referer: referer) }
            requests[url] = task
            defer { requests[url] = nil }
            data = try await task.value
            cache.setObject(data as NSData, forKey: url as NSURL, cost: data.count)
        }
        try Task.checkCancellation()
        return try LoadedImage(image: ImageCodec.thumbnail(data), metadata: ImageCodec.metadata(data))
    }

    func cover(_ url: URL) async throws -> CGImage {
        let session = try ArchiveSession(url: url)
        do {
            let data = try await session.data(at: 0)
            await session.close()
            return try ImageCodec.thumbnail(data, maxPixel: 600)
        } catch {
            await session.close()
            throw error
        }
    }

    func page(_ session: ArchiveSession, index: Int) async throws -> CGImage {
        try ImageCodec.thumbnail(await session.data(at: index), maxPixel: 3000)
    }
}
