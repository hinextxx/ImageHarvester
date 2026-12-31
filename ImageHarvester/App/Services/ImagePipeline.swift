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

    func remote(_ url: URL, referer: URL?, maxPixel: Int = 600) async throws -> LoadedImage {
        let data: Data
        let cached = cache.object(forKey: url as NSURL)
        if let cached {
            data = cached as Data
        } else {
            let task = requests[url] ?? Task { try await client.image(url, referer: referer) }
            requests[url] = task
            defer { requests[url] = nil }
            data = try await task.value
        }
        try Task.checkCancellation()
        // A successful HTTP response can still contain an error page. Keep retries useful.
        let result = try LoadedImage(
            image: ImageCodec.thumbnail(data, maxPixel: maxPixel), metadata: ImageCodec.metadata(data))
        if cached == nil { cache.setObject(data as NSData, forKey: url as NSURL, cost: data.count) }
        return result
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
