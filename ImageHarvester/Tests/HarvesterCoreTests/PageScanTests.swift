import Foundation
import Testing

@testable import HarvesterCore

private func scanURL(_ name: String) -> URL { URL(string: "https://example.com/\(name)")! }

private func page(_ url: URL, _ images: [String]) -> CaptureResult {
    CaptureResult(
        url: url, title: url.lastPathComponent,
        images: images.map { CaptureImage(url: scanURL($0)) })
}

@Test func retriedPagesMergeInInputOrderAndKeepSuccessfulPages() async throws {
    let first = scanURL("first")
    let second = scanURL("second")
    let last = scanURL("last")
    let scan = try PageScan("example.com/first example.com/second example.com/last")
    let partial = try await scan.scanning { url in
        guard url == second else { throw HarvesterError.message("Offline") }
        return page(second, ["shared.jpg", "two.jpg"])
    }
    #expect(partial.failures.map(\.id) == [1, 3])
    #expect(partial.failures.first?.message == "Offline")
    #expect(partial.result?.title == "second")
    #expect(partial.result?.images.first?.referer == second)

    let retried = try await partial.scanning(only: first) { url in
        #expect(url == first)
        return page(scanURL("redirected"), ["one.jpg", "shared.jpg"])
    }
    #expect(retried.failures.map(\.url) == [last])
    #expect(retried.result?.title == "redirected · 2 pages")
    let completed = try await retried.scanning { url in
        #expect(url == last)
        return page(url, ["three.jpg"])
    }
    let result = try #require(completed.result)
    #expect(completed.failures.isEmpty)
    #expect(result.sources == [scanURL("redirected"), second, last])
    #expect(result.title == "redirected · 3 pages")
    #expect(result.images.map(\.url.lastPathComponent) == ["one.jpg", "shared.jpg", "two.jpg", "three.jpg"])
    #expect(result.images.map(\.referer) == [scanURL("redirected"), scanURL("redirected"), second, last])
}

@Test func editedAddressesRetryInvalidInputWithoutRefetchingValidPages() async throws {
    let input = "example.com/one,https://example.com/one file:///private example.com/old"
    let partial = try await PageScan(input).scanning { url in
        #expect(url.scheme == "https")
        return page(url, ["\(url.lastPathComponent).png"])
    }
    #expect(partial.result?.sources == [scanURL("one"), scanURL("old")])
    #expect(partial.failures.map(\.id) == [3])
    #expect(partial.failures.first?.url == nil)
    let edited = try PageScan("example.com/one example.com/two", keeping: partial)
    #expect(edited.hasSuccessfulPages)
    let complete = try await edited.scanning { url in
        #expect(url == scanURL("two"))
        return page(url, ["two.png"])
    }
    #expect(complete.failures.isEmpty)
    #expect(complete.result?.sources == [scanURL("one"), scanURL("two")])
    #expect(complete.result?.images.map(\.url.lastPathComponent) == ["one.png", "two.png"])
}

@Test func allPagesCanFailThenRetryWithoutLosingTheirOrder() async throws {
    let names = (1...10).map { "page-\($0)" }
    let input = names.map { scanURL($0).absoluteString }.joined(separator: "\n")
    let failures = try await PageScan(input).scanning { _ in throw URLError(.timedOut) }
    #expect(failures.result == nil)
    #expect(failures.failures.map(\.id) == Array(1...10))
    let complete = try await failures.scanning { page($0, []) }
    #expect(complete.result?.sources == names.map(scanURL))
    #expect(complete.result?.images.isEmpty == true)
    #expect(complete.failures.isEmpty)
}

@Test func cancelledScanCannotPublishStaleResults() async throws {
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await PageScan("example.com/one").scanning { url in
            Issue.record("A cancelled scan should not start another request.")
            return page(url, [])
        }
    }
    await #expect(throws: CancellationError.self) { try await task.value }
}
