import Foundation

/// Reuse successful requests across retries, while merging results in the original input order.
public struct PageScan: Sendable {
    public struct Failure: Identifiable, Sendable {
        public let id: Int
        public let url: URL?
        public let message: String
    }

    private enum Outcome: Sendable {
        case success(CaptureResult)
        case failure(String)
    }

    private let requests: [(number: Int, url: URL?)]
    private var outcomes: [URL: Outcome] = [:]

    public init(_ input: String, keeping previous: PageScan? = nil) throws {
        let parts = try PageParser.pageInputs(input)
        var seen = Set<URL>()
        requests = parts.enumerated().compactMap { index, part in
            let url = try? PageParser.normalizedURL(part)
            if let url, !seen.insert(url).inserted { return nil }
            return (index + 1, url)
        }
        if let previous {
            for url in seen {
                if case .success(let page) = previous.outcomes[url] {
                    outcomes[url] = .success(page)
                }
            }
        }
    }

    public var hasSuccessfulPages: Bool {
        outcomes.values.contains { outcome in
            if case .success = outcome { return true }
            return false
        }
    }

    public var failures: [Failure] {
        requests.compactMap { request in
            guard let url = request.url else {
                return Failure(id: request.number, url: nil, message: "Correct the URL above and scan again.")
            }
            guard case .failure(let message) = outcomes[url] else { return nil }
            return Failure(id: request.number, url: url, message: message)
        }
    }

    public var result: CaptureResult? {
        let pages = requests.compactMap { request -> CaptureResult? in
            guard let url = request.url, case .success(let page) = outcomes[url] else { return nil }
            return page
        }
        guard let first = pages.first else { return nil }
        var seen = Set<URL>()
        var images: [CaptureImage] = []
        for page in pages {
            for image in page.images where seen.insert(image.url).inserted {
                images.append(image)
            }
        }
        let title = pages.count == 1 ? first.title : "\(first.title) · \(pages.count) pages"
        return CaptureResult(url: first.url, title: title, images: images, sources: pages.map(\.url))
    }

    public func scanning(
        only target: URL? = nil, load: @escaping @Sendable (URL) async throws -> CaptureResult
    ) async throws -> PageScan {
        try Task.checkCancellation()
        var scan = self
        let pending = requests.compactMap { $0.url }.filter { url in
            if case .success = outcomes[url] { return false }
            return target == nil || target == url
        }
        try await withThrowingTaskGroup(of: (URL, Outcome).self) { group in
            for (index, url) in pending.enumerated() {
                if index >= 4, let (finished, outcome) = try await group.next() {
                    scan.outcomes[finished] = outcome
                }
                try Task.checkCancellation()
                group.addTask {
                    do {
                        return (url, .success(try await load(url)))
                    } catch {
                        try Task.checkCancellation()
                        return (url, .failure(error.localizedDescription))
                    }
                }
            }
            for try await (url, outcome) in group { scan.outcomes[url] = outcome }
        }
        try Task.checkCancellation()
        return scan
    }
}
