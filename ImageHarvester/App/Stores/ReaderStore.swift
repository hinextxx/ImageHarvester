import CoreGraphics
import Foundation
import HarvesterCore
import Observation

struct ReaderContent: Sendable {
    let count: Int
    let page: @Sendable (Int) async throws -> CGImage
    let close: @Sendable () async -> Void

    static func archive(_ url: URL) async throws -> ReaderContent {
        let session = try await Task.detached { try ArchiveSession(url: url) }.value
        return ReaderContent(
            count: session.entries.count,
            page: { try await ImagePipeline.shared.page(session, index: $0) },
            close: { await session.close() })
    }
}

typealias ReaderContentLoader = @Sendable (URL) async throws -> ReaderContent

@MainActor @Observable
final class ReaderStore {
    private(set) var images: [CGImage] = []
    private(set) var error: String?
    private(set) var loading = false
    private(set) var isOpen = false
    private(set) var pageCount = 0
    private(set) var continuousImages: [Int: CGImage] = [:]
    private(set) var continuousErrors: [Int: String] = [:]
    private(set) var continuousLoading: Set<Int> = []
    private(set) var continuousRevision = UUID()
    @ObservationIgnored private var content: ReaderContent?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var request = 0
    @ObservationIgnored private var continuousTask: Task<Void, Never>?
    @ObservationIgnored private var requestedPages: [Int] = []
    @ObservationIgnored private var continuousToken = 0

    func open(_ url: URL, using loader: ReaderContentLoader) async {
        endContinuous()
        generation += 1
        request += 1
        let token = generation
        let previous = content
        content = nil
        isOpen = false
        loading = true
        error = nil
        images = []
        continuousImages = [:]
        continuousErrors = [:]
        continuousLoading = []
        continuousRevision = UUID()
        await previous?.close()
        do {
            try Task.checkCancellation()
            let opened = try await loader(url)
            guard !Task.isCancelled, token == generation else {
                await opened.close()
                return
            }
            guard opened.count > 0 else {
                await opened.close()
                throw HarvesterError.message("This archive has no supported image pages.")
            }
            content = opened
            pageCount = opened.count
            isOpen = true
            loading = false
        } catch {
            guard token == generation else { return }
            if Task.isCancelled {
                loading = false
                return
            }
            self.error = error.localizedDescription
            loading = false
        }
    }

    func load(pages: [Int]) async {
        guard let content, isOpen else { return }
        request += 1
        let token = request
        loading = true
        error = nil
        do {
            var result: [CGImage] = []
            for page in pages.prefix(2) {
                try Task.checkCancellation()
                result.append(try await content.page(page))
            }
            try Task.checkCancellation()
            guard token == request else { return }
            images = result
            loading = false
        } catch {
            guard token == request else { return }
            if Task.isCancelled {
                loading = false
                return
            }
            images = []
            self.error = error.localizedDescription
            loading = false
        }
    }

    /// One cancellable queue per reader; stale loads cannot repopulate the cache.
    func requestContinuous(_ pages: [Int], retry: Int? = nil) {
        guard let content, isOpen else { return }
        let pages = pages.filter { (0..<pageCount).contains($0) }
        guard pages != requestedPages || retry != nil else { return }
        requestedPages = pages
        continuousTask?.cancel()
        continuousToken += 1
        let token = continuousToken
        let session = generation
        let retained = Set(pages)
        continuousImages = continuousImages.filter { retained.contains($0.key) }
        continuousErrors = continuousErrors.filter { retained.contains($0.key) }
        continuousLoading = []
        if let retry { continuousErrors[retry] = nil }
        continuousRevision = UUID()
        continuousTask = Task { [weak self] in
            for index in pages {
                guard let self, !Task.isCancelled, session == self.generation,
                    token == self.continuousToken
                else { return }
                if self.continuousImages[index] != nil || self.continuousErrors[index] != nil { continue }
                self.continuousLoading.insert(index)
                do {
                    let image = try await content.page(index)
                    try Task.checkCancellation()
                    guard session == self.generation, token == self.continuousToken else { return }
                    self.continuousImages[index] = image
                } catch is CancellationError {
                    return
                } catch {
                    guard session == self.generation, token == self.continuousToken else { return }
                    self.continuousErrors[index] = error.localizedDescription
                }
                self.continuousLoading.remove(index)
                self.continuousRevision = UUID()
            }
        }
    }

    func retryContinuous(page: Int) {
        requestContinuous(requestedPages, retry: page)
    }

    func endContinuous() {
        continuousTask?.cancel()
        continuousTask = nil
        continuousToken += 1
        requestedPages = []
        continuousImages = [:]
        continuousErrors = [:]
        continuousLoading = []
        continuousRevision = UUID()
    }

    func beginContinuous() {
        request += 1
        images = []
        error = nil
        loading = false
    }

    func close() {
        endContinuous()
        generation += 1
        request += 1
        let opened = content
        content = nil
        isOpen = false
        loading = false
        images = []
        continuousImages = [:]
        continuousErrors = [:]
        continuousLoading = []
        continuousRevision = UUID()
        Task { await opened?.close() }
    }
}
