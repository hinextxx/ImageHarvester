import Foundation

public actor WebClient {
    private let session: URLSession
    public init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 90
        config.httpMaximumConnectionsPerHost = 4
        session = URLSession(configuration: config)
    }

    public func page(_ input: String, titleSelector: String = "") async throws -> CaptureResult {
        let url = try PageParser.normalizedURL(input)
        let (data, resolved, response) = try await fetch(url, limit: 8 * 1024 * 1024)
        guard
            let html = PageParser.decodeHTML(
                data, contentType: response.value(forHTTPHeaderField: "Content-Type")
            )
        else { throw HarvesterError.message("This page's text encoding is not supported yet.") }
        return try PageParser.parse(html: html, url: resolved, titleSelector: titleSelector)
    }

    public func image(_ url: URL, referer: URL?, maxAttempts: Int = 3) async throws -> Data {
        let attempts = max(1, maxAttempts)
        for attempt in 0..<attempts {
            do {
                return try await fetch(url, referer: referer, limit: ImageCodec.maximumBytes).0
            } catch {
                try Task.checkCancellation()
                guard attempt + 1 < attempts, isRetryable(error) else { throw error }
                let delay = UInt64(250_000 * (1 << min(attempt, 8)))
                try await Task.sleep(nanoseconds: delay)
            }
        }
        throw CancellationError()
    }

    private func fetch(
        _ url: URL, referer: URL? = nil, limit: Int
    ) async throws -> (Data, URL, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.setValue("ImageHarvesterNative/0.1", forHTTPHeaderField: "User-Agent")
        if let referer { request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer") }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw HarvesterError.message("The server returned an invalid response.")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw WebClientError.http(http.statusCode)
        }
        guard response.expectedContentLength <= limit else {
            throw HarvesterError.message("The response exceeds the \(limit / 1_048_576) MB safety limit.")
        }
        var data = Data()
        data.reserveCapacity(min(max(0, Int(response.expectedContentLength)), limit))
        for try await byte in bytes {
            if data.count % 65_536 == 0 { try Task.checkCancellation() }
            guard data.count < limit else { throw HarvesterError.message("The response is too large.") }
            data.append(byte)
        }
        return (data, response.url ?? url, http)
    }

    private func isRetryable(_ error: Error) -> Bool {
        if error is URLError { return true }
        guard let error = error as? WebClientError else { return false }
        return error.statusCode == 408 || error.statusCode == 429 || error.statusCode >= 500
    }

    private enum WebClientError: LocalizedError {
        case http(Int)
        var statusCode: Int {
            if case .http(let code) = self { return code }
            return 0
        }
        var errorDescription: String? {
            if case .http(let code) = self { return "The server returned HTTP \(code)." }
            return nil
        }
    }
}
