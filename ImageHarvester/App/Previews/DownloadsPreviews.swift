#if DEBUG
    import HarvesterCore
    import SwiftUI

    @MainActor private enum DownloadsPreview {
        static func store(empty: Bool = false) -> AppStore {
            let store = AppStore()
            store.isReady = true
            if !empty {
                store.downloads = [
                    DownloadStatus.downloading, .completed, .completedWithErrors, .cancelled, .interrupted,
                    .failed,
                ].enumerated().map { index, status in
                    var record = DownloadRecord(
                        title: index == 0
                            ? "A collection with a longer title that wraps naturally" : "Collection \(index)",
                        source: URL(string: "https://example.invalid/gallery-\(index)")!, total: 20)
                    record.status = status
                    record.processed = index == 0 ? 7 : 20
                    record.saved = index == 0 ? 6 : 18
                    record.skipped = 1
                    record.failures = 1
                    if status.needsAttention {
                        record.detail =
                            "The server returned HTTP 404 for one image. You can review the page again in Capture."
                    }
                    return record
                }
            }
            return store
        }
    }

    #Preview("Downloads - Active and History") {
        NavigationStack { DownloadsView(store: DownloadsPreview.store()) }
    }

    #Preview("Downloads - Empty") {
        NavigationStack { DownloadsView(store: DownloadsPreview.store(empty: true)) }
    }

    #Preview("Downloads - Larger Text") {
        NavigationStack { DownloadsView(store: DownloadsPreview.store()) }
            .environment(\.dynamicTypeSize, .accessibility3)
    }
#endif
