import Foundation
import HarvesterCore
import Observation

private struct DownloadFetchResult: Sendable {
    let index: Int
    let image: DownloadImage
    let data: Data?
    let error: String?
}

#if os(iOS)
    private struct BackgroundFetchResult: Sendable {
        let index: Int
        let image: DownloadImage
        let transferID: UUID
        let file: URL?
        let error: String?
    }
#endif

@MainActor @Observable
final class AppStore {
    var workspace: Workspace = .library {
        didSet { if oldValue != workspace { readerItem = nil } }
    }
    var items: [LibraryItem] = []
    var downloads: [DownloadRecord] = []
    var error: String?
    var preferencesError: String?
    var startupError: String?
    var isReady = false
    private var isStarting = false
    var captureFocusRequest = UUID()
    var isImporting = false
    var importPresented = false
    var readerItem: LibraryItem?
    var captureURL = "" {
        didSet {
            if captureURL != oldValue && isParsing {
                parseTask?.cancel()
                isParsing = false
            }
        }
    }
    private var pageScan: PageScan?
    private var scannedInput = ""
    private var scannedSelector = ""
    var captureFailures: [PageScan.Failure] { pageScan?.failures ?? [] }
    var hasEditedAddresses: Bool { scannedInput != captureURL }
    var capture: CaptureResult?
    var customCaptureTitle: String?
    var captureRevision = UUID() {
        didSet { customCaptureTitle = nil }
    }
    var isParsing = false
    var preferences = Preferences()
    var filter: ImageFilter {
        get { preferences.filter }
        set {
            guard newValue != preferences.filter else { return }
            preferences.filter = newValue
            savePreferences()
        }
    }
    var metadata: [URL: ImageMetadata] = [:]
    var overrides: [URL: Bool] = [:]
    var hideExcluded = false
    var root: URL?
    @ObservationIgnored private var repository: LibraryRepository?
    @ObservationIgnored private let web = WebClient()
    @ObservationIgnored private var parseTask: Task<Void, Never>?
    @ObservationIgnored private var downloadTask: Task<Void, Never>?
    @ObservationIgnored private var originalDuringRepair: DownloadRecord?
    @ObservationIgnored private var activeDownloadID: UUID?
    @ObservationIgnored private var persistenceTask: Task<Void, Error>?
    #if os(iOS)
        @ObservationIgnored private let backgroundTransfers = IOSBackgroundTransferService.shared
        @ObservationIgnored private var backgroundMonitorTask: Task<Void, Never>?
    #endif
    #if os(macOS)
        let updates = SoftwareUpdates()
        var isBusyForUpdate: Bool {
            isImporting || importPresented || hasDownload || downloadTask != nil
        }

        func flushLibraryForUpdate() async throws {
            // Save a fresh snapshot on each attempt, including retries after disk errors.
            var save = persist()
            while true {
                try await save.value
                guard let latest = persistenceTask, latest != save else { return }
                save = latest
            }
        }
    #endif
    var hasDownload: Bool { downloads.contains(where: \.isRunning) }
    var kept: [CaptureImage] { capture?.images.filter { keep($0.url) } ?? [] }

    func start() async {
        guard !isReady, !isStarting else { return }
        isStarting = true
        startupError = nil
        defer { isStarting = false }
        do {
            let args = ProcessInfo.processInfo.arguments
            let dataRoot: URL
            if let index = args.firstIndex(of: "--data-directory"), args.indices.contains(index + 1) {
                dataRoot = URL(fileURLWithPath: args[index + 1], isDirectory: true)
            } else {
                dataRoot = try FileManager.default.url(
                    for: .applicationSupportDirectory, in: .userDomainMask,
                    appropriateFor: nil, create: true
                )
                .appendingPathComponent("ImageHarvesterNative", isDirectory: true)
            }
            let repo = try LibraryRepository(root: dataRoot)
            let loaded = try await repo.load()
            guard loaded.allSatisfy({ $0.filename == URL(fileURLWithPath: $0.filename).lastPathComponent })
            else {
                throw HarvesterError.message("The native library index contains an invalid path.")
            }
            var loadedDownloads: [DownloadRecord] = []
            let history = dataRoot.appendingPathComponent("downloads.json")
            var historyChanged = false
            if FileManager.default.fileExists(atPath: history.path) {
                loadedDownloads = try JSONDecoder().decode(
                    [DownloadRecord].self, from: Data(contentsOf: history))
                #if !os(iOS)
                    for index in loadedDownloads.indices where loadedDownloads[index].isRunning {
                        loadedDownloads[index].markInterrupted()
                        historyChanged = true
                    }
                #endif
            }
            loadedDownloads = try await repo.recoverRepair(library: loaded, history: loadedDownloads)
            var loadedPreferences = Preferences()
            let settings = dataRoot.appendingPathComponent("preferences.json")
            if FileManager.default.fileExists(atPath: settings.path) {
                loadedPreferences = try JSONDecoder().decode(
                    Preferences.self, from: Data(contentsOf: settings))
            }
            // Publish only a complete snapshot, so a failed load can be retried safely.
            root = dataRoot
            repository = repo
            items = loaded
            downloads = loadedDownloads
            preferences = loadedPreferences
            isReady = true
            #if os(macOS)
                updates.start(store: self)
            #endif
            #if os(iOS)
                await backgroundTransfers.configure(root: dataRoot)
                let pendingTransfers = await backgroundTransfers.pendingTransfers()
                let completedTransfers = await backgroundTransfers.completedTransfers()
                let activeDownloadIDs = Set(
                    (pendingTransfers + completedTransfers).compactMap(\.downloadID))
                for index in downloads.indices {
                    if activeDownloadIDs.contains(downloads[index].id),
                        downloads[index].status == .interrupted,
                        downloads[index].images.contains(where: {
                            $0.state == .pending || $0.state == .failed
                        })
                    {
                        downloads[index].status = .downloading
                        downloads[index].detail = "Resuming the background download…"
                        historyChanged = true
                        continue
                    }
                    if downloads[index].isRunning && !activeDownloadIDs.contains(downloads[index].id) {
                        downloads[index].markInterrupted()
                        historyChanged = true
                    }
                }
                backgroundMonitorTask?.cancel()
                backgroundMonitorTask = Task { [weak self] in
                    await self?.monitorBackgroundTransfers()
                }
                if historyChanged {
                    saveHistory()
                }
            #else
                if historyChanged {
                    try? JSONEncoder().encode(loadedDownloads).write(to: history, options: .atomic)
                }
            #endif
        } catch { startupError = "Could not open the native library: \(error.localizedDescription)" }
    }

    func fileURL(_ item: LibraryItem) -> URL? { root?.appendingPathComponent(item.filename) }
    func keep(_ url: URL) -> Bool {
        filter.keeps(metadata[url], manualChoice: overrides[url])
    }
    func keepAll(_ included: Bool) {
        guard let capture else { return }
        overrides = Dictionary(uniqueKeysWithValues: capture.images.map { ($0.url, included) })
    }
    func reapplyFilters() { overrides = [:] }
    func savePreferences() {
        guard isReady, let root else { return }
        do {
            try JSONEncoder().encode(preferences).write(
                to: root.appendingPathComponent("preferences.json"), options: .atomic)
            preferencesError = nil
        } catch { preferencesError = "Could not save settings: \(error.localizedDescription)" }
    }
    func showCapture() {
        workspace = .capture
        captureFocusRequest = UUID()
    }
    func parse() {
        guard isReady else { return }
        do {
            let correcting =
                captureURL != scannedInput && preferences.titleSelector == scannedSelector
                && !captureFailures.isEmpty
            let scan = try PageScan(captureURL, keeping: correcting ? pageScan : nil)
            runScan(scan, selector: preferences.titleSelector, preservingChoices: scan.hasSuccessfulPages)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func retryFailedPages(_ url: URL? = nil) {
        guard isReady, !isParsing, !hasEditedAddresses, let pageScan else { return }
        runScan(pageScan, selector: scannedSelector, preservingChoices: true, only: url)
    }

    private func runScan(
        _ scan: PageScan, selector: String, preservingChoices: Bool, only url: URL? = nil
    ) {
        parseTask?.cancel()
        isParsing = true
        let web = self.web
        parseTask = Task {
            do {
                let scanned = try await scan.scanning(only: url) { address in
                    try await web.page(address.absoluteString, titleSelector: selector)
                }
                try Task.checkCancellation()
                pageScan = scanned
                scannedInput = captureURL
                scannedSelector = selector
                capture = scanned.result
                if preservingChoices {
                    let urls = Set(capture?.images.map(\.url) ?? [])
                    metadata = metadata.filter { urls.contains($0.key) }
                    overrides = overrides.filter { urls.contains($0.key) }
                } else {
                    metadata = [:]
                    overrides = [:]
                    captureRevision = UUID()
                }
                isParsing = false
            } catch {
                guard !Task.isCancelled else { return }
                isParsing = false
                self.error = error.localizedDescription
            }
        }
    }

    func importArchives(_ urls: [URL]) async {
        guard isReady, let root else { return }
        isImporting = true
        defer { isImporting = false }
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let id = UUID()
            let filename = id.uuidString + ".zip"
            let target = root.appendingPathComponent(filename)
            do {
                let count = try await Task.detached {
                    let session = try ArchiveSession(url: url)
                    let count = session.entries.count
                    await session.close()
                    try FileManager.default.copyItem(at: url, to: target)
                    return count
                }.value
                let item = LibraryItem(
                    id: id, title: url.deletingPathExtension().lastPathComponent,
                    filename: filename, pageCount: count)
                items.insert(item, at: 0)
                do { try await persist().value } catch {
                    items.removeAll { $0.id == id }
                    throw error
                }
            } catch {
                try? FileManager.default.removeItem(at: target)
                self.error = "Import failed: \(error.localizedDescription)"
            }
        }
    }

    func setFavorite(_ favorite: Bool, ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        for index in items.indices where ids.contains(items[index].id) {
            items[index].favorite = favorite
        }
        persistReportingErrors()
    }

    func renameArchive(_ id: UUID, to value: String) {
        guard let title = ArchiveTitle.normalized(value),
            let index = items.firstIndex(where: { $0.id == id }), items[index].title != title
        else { return }
        items[index].title = title
        persistReportingErrors()
    }

    func setRead(_ read: Bool, ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        for index in items.indices where ids.contains(items[index].id) {
            items[index].markRead(read)
        }
        persistReportingErrors()
    }

    func savePage(_ id: UUID, location: ReaderLocation, scrollFraction: Double?, readingURL: URL) {
        // A repaired archive can replace the file while its previous reader is closing.
        guard let index = items.firstIndex(where: { $0.id == id }), fileURL(items[index]) == readingURL
        else { return }
        var item = items[index]
        item.savePosition(location, scrollFraction: scrollFraction)
        guard item != items[index] else { return }
        items[index] = item
        persistReportingErrors()
    }

    func markOpened(_ id: UUID, readingURL: URL) {
        guard let index = items.firstIndex(where: { $0.id == id }), fileURL(items[index]) == readingURL
        else { return }
        items[index].markOpened(at: .now)
        persistReportingErrors()
    }

    func toggleBookmark(_ id: UUID, page: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let clamped = min(max(0, page), max(0, items[index].pageCount - 1))
        if items[index].bookmarks.contains(clamped) {
            items[index].bookmarks.remove(clamped)
        } else {
            items[index].bookmarks.insert(clamped)
        }
        persistReportingErrors()
    }
    func remove(ids: Set<UUID>) async {
        guard isReady else { return }
        // Remove only the app-owned copy; imported originals are never touched.
        var failures: [String] = []
        for item in items.filter({ ids.contains($0.id) }) {
            guard let url = fileURL(item) else { continue }
            do {
                do {
                    try FileManager.default.removeItem(at: url)
                } catch let error as CocoaError where error.code == .fileNoSuchFile {
                    // A missing app copy can still be removed from the index.
                }
                items.removeAll { $0.id == item.id }
            } catch { failures.append("\(item.title): \(error.localizedDescription)") }
        }
        do { try await persist().value } catch { failures.append(error.localizedDescription) }
        if !failures.isEmpty { self.error = failures.joined(separator: "\n") }
    }
    private func persist() -> Task<Void, Error> {
        let snapshot = items
        let previous = persistenceTask
        let repository = repository
        let task = Task<Void, Error> {
            _ = try? await previous?.value
            try await repository?.save(snapshot)
        }
        persistenceTask = task
        return task
    }
    private func persistReportingErrors() {
        let save = persist()
        Task {
            do { try await save.value } catch {
                self.error = "Could not save library changes: \(error.localizedDescription)"
            }
        }
    }
    private func saveHistory() {
        guard let root else { return }
        do {
            var records = downloads
            if let previous = originalDuringRepair,
                let i = records.firstIndex(where: { $0.id == previous.id })
            {
                records[i] = previous
            }
            try JSONEncoder().encode(records).write(
                to: root.appendingPathComponent("downloads.json"), options: .atomic)
        } catch { self.error = "Could not save download history: \(error.localizedDescription)" }
    }
    func removeHistory(_ ids: Set<UUID>) {
        let remaining = DownloadHistoryQuery.removing(ids, from: downloads)
        guard remaining.count != downloads.count else { return }
        downloads = remaining
        saveHistory()
    }
    func cancelDownload(_ id: UUID) {
        guard activeDownloadID == id, let record = downloads.first(where: { $0.id == id }),
            record.canCancel
        else { return }
        update(id) { $0.status = .cancelling }
        downloadTask?.cancel()
    }

    func prepareCapture(from record: DownloadRecord) {
        parseTask?.cancel()
        isParsing = false
        captureURL = record.source.absoluteString
        if record.sources.count > 1 {
            captureURL = record.sources.map(\.absoluteString).joined(separator: "\n")
        }
        pageScan = nil
        scannedInput = ""
        scannedSelector = ""
        capture = nil
        metadata = [:]
        overrides = [:]
        captureRevision = UUID()
        showCapture()
    }

    func download() {
        guard !hasDownload, isReady, let capture, let root, !kept.isEmpty else { return }
        let images = kept
        let snapshot = filter
        let manualChoices = overrides
        let useTitle = preferences.useTitle
        let descriptors = images.map {
            DownloadImage(
                url: $0.url, referer: $0.referer, manualChoice: manualChoices[$0.url])
        }
        let record = DownloadRecord(
            title: customCaptureTitle ?? capture.title, source: capture.url, sources: capture.sources,
            total: images.count,
            images: descriptors, filter: snapshot, useTitle: useTitle)
        startPlatformDownload(record, root: root)
    }

    func repairDownload(_ id: UUID) {
        guard isReady, !hasDownload, let root, let previous = downloads.first(where: { $0.id == id }),
            previous.canRepair, let item = items.first(where: { $0.id == previous.libraryID }),
            let source = fileURL(item)
        else { return }
        let target = root.appendingPathComponent(
            ArchiveTitle.filename(for: item.title, id: UUID(), useTitle: previous.useTitle))
        originalDuringRepair = previous
        activeDownloadID = id
        update(id) {
            $0.status = .downloading
            $0.processed = 0
            $0.detail = "Retrying failed images and restoring the original page order…"
        }
        let web = self.web
        // Keep the previous record on disk until the replacement has been verified and committed.
        downloadTask = Task {
            defer {
                originalDuringRepair = nil
                activeDownloadID = nil
                downloadTask = nil
            }
            var staged = false
            do {
                let repair = try await ArchiveRepair.prepare(
                    record: previous, source: source, destination: target,
                    fetch: { image in
                        try await web.image(image.url, referer: image.referer ?? previous.source)
                    },
                    progress: { [weak self] count in
                        await self?.repairProgress(id, count: count)
                    })
                staged = true
                try Task.checkCancellation()
                update(id) { $0.status = .finishing }
                guard repair.record.saved > previous.saved else {
                    try? FileManager.default.removeItem(at: target)
                    update(id) { $0 = repair.record }
                    originalDuringRepair = nil
                    saveHistory()
                    return
                }
                #if os(macOS)
                    NotificationCenter.default.post(name: SoftwareUpdates.saveReadingPositions, object: nil)
                #endif
                // Drain all earlier saves before atomically publishing the new library snapshot.
                while let pending = persistenceTask {
                    try await pending.value
                    if pending == persistenceTask { break }
                }
                guard
                    let index = items.firstIndex(where: { $0.id == item.id && $0.filename == item.filename }),
                    let historyIndex = downloads.firstIndex(where: { $0.id == id }),
                    FileManager.default.fileExists(atPath: source.path)
                else { throw HarvesterError.message("The original archive is no longer available.") }
                var library = items
                library[index] = try repair.applying(to: items[index], filename: target.lastPathComponent)
                var history = downloads
                history[historyIndex] = repair.record
                try LibraryRepository.commitRepair(
                    root: root, library: library, history: history, repaired: repair.record)
                items = library
                downloads = history
                if !library.contains(where: { $0.filename == item.filename }) {
                    try? FileManager.default.removeItem(at: source)
                }
            } catch {
                if staged { try? FileManager.default.removeItem(at: target) }
                update(id) {
                    $0 = previous
                    $0.detail =
                        Task.isCancelled
                        ? "Repair cancelled. The original archive is unchanged."
                        : "Could not repair this archive. \(error.localizedDescription)"
                }
                originalDuringRepair = nil
                saveHistory()
            }
        }
    }

    private func repairProgress(_ id: UUID, count: Int) {
        update(id) { $0.processed = count }
    }

    func retryDownload(_ previous: DownloadRecord) {
        guard !hasDownload, isReady, let root, previous.canRetry else { return }
        let record = DownloadRecord(
            title: previous.title, source: previous.source, sources: previous.sources,
            total: previous.images.count,
            images: previous.images.map {
                DownloadImage(url: $0.url, referer: $0.referer, manualChoice: $0.manualChoice)
            }, filter: previous.filter, useTitle: previous.useTitle)
        startPlatformDownload(record, root: root)
    }

    func resumeDownload(_ previous: DownloadRecord) {
        guard !hasDownload, isReady, let root, previous.canResume else { return }
        var record = previous
        record.status = .downloading
        record.detail = "Resuming the saved download…"
        let completed = record.images.filter { $0.state == .saved || $0.state == .skipped }
        record.processed = completed.count
        record.saved = completed.filter { $0.state == .saved }.count
        record.skipped = completed.filter { $0.state == .skipped }.count
        record.failures = 0
        startPlatformDownload(record, root: root, resume: true)
    }

    private func startPlatformDownload(
        _ record: DownloadRecord, root: URL, resume: Bool = false
    ) {
        #if os(iOS)
            startBackgroundDownload(record, root: root, resume: resume)
        #else
            startDownload(record, root: root, resume: resume)
        #endif
    }

    private func startDownload(_ record: DownloadRecord, root: URL, resume: Bool = false) {
        if let index = downloads.firstIndex(where: { $0.id == record.id }) {
            downloads[index] = record
        } else {
            downloads.insert(record, at: 0)
        }
        saveHistory()
        workspace = .downloads
        let partial = root.appendingPathComponent(record.id.uuidString + ".partial")
        let checkpoint = root.appendingPathComponent(record.id.uuidString + ".checkpoint")
        activeDownloadID = record.id
        downloadTask = Task {
            defer {
                activeDownloadID = nil
                downloadTask = nil
            }
            var writer: ArchiveWriter?
            var durableRecord = record
            do {
                let archive: ArchiveWriter
                do {
                    archive = try ArchiveWriter(url: partial, resume: resume)
                } catch  where resume {
                    if FileManager.default.fileExists(atPath: checkpoint.path) {
                        try? FileManager.default.removeItem(at: partial)
                        do {
                            try FileManager.default.copyItem(at: checkpoint, to: partial)
                            archive = try ArchiveWriter(url: partial, resume: true)
                        } catch {
                            try? FileManager.default.removeItem(at: partial)
                            try? FileManager.default.removeItem(at: checkpoint)
                            archive = try ArchiveWriter(url: partial)
                            durableRecord.images = durableRecord.images.map {
                                DownloadImage(
                                    url: $0.url, referer: $0.referer, manualChoice: $0.manualChoice)
                            }
                            durableRecord.processed = 0
                            durableRecord.saved = 0
                            durableRecord.skipped = 0
                            durableRecord.failures = 0
                            update(record.id) { $0 = durableRecord }
                        }
                    } else {
                        try? FileManager.default.removeItem(at: partial)
                        archive = try ArchiveWriter(url: partial)
                        durableRecord.images = durableRecord.images.map {
                            DownloadImage(
                                url: $0.url, referer: $0.referer, manualChoice: $0.manualChoice)
                        }
                        durableRecord.processed = 0
                        durableRecord.saved = 0
                        durableRecord.skipped = 0
                        durableRecord.failures = 0
                        update(record.id) { $0 = durableRecord }
                    }
                }
                writer = archive
                let pending = durableRecord.images.enumerated().filter {
                    $0.element.state == .pending || $0.element.state == .failed
                }
                for offset in stride(from: 0, to: pending.count, by: 3) {
                    try Task.checkCancellation()
                    let end = min(offset + 3, pending.count)
                    let batch = Array(pending[offset..<end]).map {
                        ($0.offset, $0.element)
                    }
                    let results = await fetchBatch(batch, referer: durableRecord.source)
                    try Task.checkCancellation()
                    for result in results {
                        if let data = result.data {
                            do {
                                let saved = try await archive.append(
                                    data, filter: durableRecord.filter,
                                    manualChoice: result.image.manualChoice)
                                update(record.id) {
                                    if saved {
                                        $0.images[result.index].archivePage = $0.saved
                                        $0.saved += 1
                                        $0.images[result.index].state = .saved
                                    } else {
                                        $0.skipped += 1
                                        $0.images[result.index].state = .skipped
                                    }
                                    $0.processed += 1
                                }
                            } catch is CancellationError {
                                throw CancellationError()
                            } catch {
                                update(record.id) {
                                    $0.failures += 1
                                    $0.detail = error.localizedDescription
                                    $0.images[result.index].state = .failed
                                    $0.processed += 1
                                }
                            }
                        } else if let error = result.error {
                            update(record.id) {
                                $0.failures += 1
                                $0.detail = error
                                $0.images[result.index].state = .failed
                                $0.processed += 1
                            }
                        }
                    }
                    try await archive.checkpoint(to: checkpoint)
                    saveHistory()
                }
                try Task.checkCancellation()
                update(record.id) { $0.status = .finishing }
                let count = await archive.finish()
                guard count > 0 else {
                    throw HarvesterError.message(
                        "No images were saved. Check the filters and failed requests.")
                }
                try Task.checkCancellation()
                let filename = ArchiveTitle.filename(
                    for: record.title, id: record.id, useTitle: record.useTitle)
                let destination = root.appendingPathComponent(filename)
                try FileManager.default.moveItem(at: partial, to: destination)
                try? FileManager.default.removeItem(at: checkpoint)
                let item = LibraryItem(
                    title: record.title, filename: filename, source: record.source, pageCount: count)
                items.insert(item, at: 0)
                do { try await persist().value } catch {
                    items.removeAll { $0.id == item.id }
                    try? FileManager.default.removeItem(at: destination)
                    throw error
                }
                update(record.id) {
                    $0.status = $0.failures == 0 ? .completed : .completedWithErrors
                    $0.libraryID = item.id
                }
            } catch {
                if let writer { _ = await writer.finish() }
                update(record.id) {
                    $0.status = Task.isCancelled ? .cancelled : .failed
                    $0.detail =
                        Task.isCancelled
                        ? "The partial archive was kept. Resume this download to continue."
                        : "The partial archive was kept. Resume or retry this download. \(error.localizedDescription)"
                }
            }
            saveHistory()
        }
    }

    private func fetchBatch(
        _ batch: [(Int, DownloadImage)], referer: URL
    ) async -> [DownloadFetchResult] {
        let web = self.web
        return await withTaskGroup(of: DownloadFetchResult.self) { group in
            for (index, image) in batch {
                group.addTask {
                    do {
                        let data = try await web.image(image.url, referer: image.referer ?? referer)
                        return DownloadFetchResult(
                            index: index, image: image, data: data, error: nil)
                    } catch is CancellationError {
                        return DownloadFetchResult(
                            index: index, image: image, data: nil, error: nil)
                    } catch {
                        return DownloadFetchResult(
                            index: index, image: image, data: nil,
                            error: error.localizedDescription)
                    }
                }
            }
            var results: [DownloadFetchResult] = []
            for await result in group { results.append(result) }
            return results.sorted { $0.index < $1.index }
        }
    }
    private func update(_ id: UUID, _ body: (inout DownloadRecord) -> Void) {
        guard let index = downloads.firstIndex(where: { $0.id == id }) else { return }
        body(&downloads[index])
    }

    #if os(iOS)
        private func startBackgroundDownload(
            _ record: DownloadRecord, root: URL, resume: Bool = false
        ) {
            if let index = downloads.firstIndex(where: { $0.id == record.id }) {
                downloads[index] = record
            } else {
                downloads.insert(record, at: 0)
            }
            saveHistory()
            workspace = .downloads
            let partial = root.appendingPathComponent(record.id.uuidString + ".partial")
            let checkpoint = root.appendingPathComponent(record.id.uuidString + ".checkpoint")
            let transferRoot = root.appendingPathComponent(
                "background-transfers", isDirectory: true
            )
            .appendingPathComponent(record.id.uuidString, isDirectory: true)
            activeDownloadID = record.id
            downloadTask = Task {
                defer {
                    activeDownloadID = nil
                    downloadTask = nil
                }
                var writer: ArchiveWriter?
                var durableRecord = record
                do {
                    try FileManager.default.createDirectory(
                        at: transferRoot, withIntermediateDirectories: true)
                    let archive: ArchiveWriter
                    do {
                        archive = try ArchiveWriter(url: partial, resume: resume)
                    } catch  where resume {
                        if FileManager.default.fileExists(atPath: checkpoint.path) {
                            try? FileManager.default.removeItem(at: partial)
                            try FileManager.default.copyItem(at: checkpoint, to: partial)
                            archive = try ArchiveWriter(url: partial, resume: true)
                        } else {
                            try? FileManager.default.removeItem(at: partial)
                            archive = try ArchiveWriter(url: partial)
                            durableRecord.images = durableRecord.images.map {
                                DownloadImage(
                                    url: $0.url, referer: $0.referer, manualChoice: $0.manualChoice)
                            }
                            durableRecord.processed = 0
                            durableRecord.saved = 0
                            durableRecord.skipped = 0
                            durableRecord.failures = 0
                            update(record.id) { $0 = durableRecord }
                        }
                    }
                    writer = archive
                    let pending = durableRecord.images.enumerated().filter {
                        $0.element.state == .pending || $0.element.state == .failed
                    }
                    for offset in stride(from: 0, to: pending.count, by: 3) {
                        try Task.checkCancellation()
                        let end = min(offset + 3, pending.count)
                        let batch = Array(pending[offset..<end]).map { ($0.offset, $0.element) }
                        let results = await fetchBackgroundBatch(
                            batch, recordID: durableRecord.id, root: transferRoot)
                        try Task.checkCancellation()
                        for result in results {
                            if let file = result.file {
                                do {
                                    let data = try Data(contentsOf: file)
                                    let saved = try await archive.append(
                                        data, filter: durableRecord.filter,
                                        manualChoice: result.image.manualChoice)
                                    update(record.id) {
                                        if saved {
                                            $0.images[result.index].archivePage = $0.saved
                                            $0.saved += 1
                                            $0.images[result.index].state = .saved
                                        } else {
                                            $0.skipped += 1
                                            $0.images[result.index].state = .skipped
                                        }
                                        $0.processed += 1
                                    }
                                } catch is CancellationError {
                                    throw CancellationError()
                                } catch {
                                    update(record.id) {
                                        $0.failures += 1
                                        $0.detail = error.localizedDescription
                                        $0.images[result.index].state = .failed
                                        $0.processed += 1
                                    }
                                }
                                try? FileManager.default.removeItem(at: file)
                            } else if let error = result.error {
                                update(record.id) {
                                    $0.failures += 1
                                    $0.detail = error
                                    $0.images[result.index].state = .failed
                                    $0.processed += 1
                                }
                            }
                            await backgroundTransfers.acknowledgeCompleted([result.transferID])
                        }
                        try await archive.checkpoint(to: checkpoint)
                        saveHistory()
                    }
                    try Task.checkCancellation()
                    update(record.id) { $0.status = .finishing }
                    let count = await archive.finish()
                    guard count > 0 else {
                        throw HarvesterError.message(
                            "No images were saved. Check the filters and failed requests.")
                    }
                    let filename = ArchiveTitle.filename(
                        for: durableRecord.title, id: durableRecord.id, useTitle: durableRecord.useTitle)
                    let destination = root.appendingPathComponent(filename)
                    try FileManager.default.moveItem(at: partial, to: destination)
                    try? FileManager.default.removeItem(at: checkpoint)
                    let item = LibraryItem(
                        title: record.title, filename: filename, source: record.source,
                        pageCount: count)
                    items.insert(item, at: 0)
                    do { try await persist().value } catch {
                        items.removeAll { $0.id == item.id }
                        try? FileManager.default.removeItem(at: destination)
                        throw error
                    }
                    update(record.id) {
                        $0.status = $0.failures == 0 ? .completed : .completedWithErrors
                        $0.libraryID = item.id
                    }
                } catch {
                    if let writer { _ = await writer.finish() }
                    update(record.id) {
                        $0.status = Task.isCancelled ? .cancelled : .failed
                        $0.detail =
                            Task.isCancelled
                            ? "The background download was cancelled. Resume this download to continue."
                            : "The background download failed. Resume or retry this download. \(error.localizedDescription)"
                    }
                }
                saveHistory()
            }
        }

        private func monitorBackgroundTransfers() async {
            while !Task.isCancelled {
                await reconcileBackgroundTransfers()
                try? await Task.sleep(for: .seconds(1))
            }
        }

        private func reconcileBackgroundTransfers() async {
            let completed = await backgroundTransfers.completedTransfers()
            for transfer in completed {
                await reconcileBackgroundTransfer(transfer)
            }
        }

        private func reconcileBackgroundTransfer(_ transfer: BackgroundImageTransfer) async {
            guard let downloadID = transfer.downloadID,
                let record = downloads.first(where: { $0.id == downloadID }),
                let imageIndex = record.images.firstIndex(where: { $0.url == transfer.url }),
                let root
            else {
                await backgroundTransfers.acknowledgeCompleted([transfer.id])
                return
            }
            if record.images[imageIndex].state == .saved || record.images[imageIndex].state == .skipped {
                try? FileManager.default.removeItem(at: transfer.destination)
                await backgroundTransfers.acknowledgeCompleted([transfer.id])
                return
            }
            let partial = root.appendingPathComponent(downloadID.uuidString + ".partial")
            let checkpoint = root.appendingPathComponent(downloadID.uuidString + ".checkpoint")
            var handledImage = false
            do {
                let archive: ArchiveWriter
                do {
                    archive = try ArchiveWriter(url: partial, resume: true)
                } catch {
                    if FileManager.default.fileExists(atPath: checkpoint.path) {
                        try? FileManager.default.removeItem(at: partial)
                        try FileManager.default.copyItem(at: checkpoint, to: partial)
                        archive = try ArchiveWriter(url: partial, resume: true)
                    } else {
                        archive = try ArchiveWriter(url: partial)
                    }
                }
                let data = try Data(contentsOf: transfer.destination)
                let saved = try await archive.append(
                    data, filter: record.filter,
                    manualChoice: record.images[imageIndex].manualChoice)
                update(downloadID) {
                    if saved {
                        $0.images[imageIndex].archivePage = $0.saved
                        $0.saved += 1
                        $0.images[imageIndex].state = .saved
                    } else {
                        $0.skipped += 1
                        $0.images[imageIndex].state = .skipped
                    }
                    $0.processed += 1
                }
                handledImage = true
                try await archive.checkpoint(to: checkpoint)
                let count = await archive.finish()
                try? FileManager.default.removeItem(at: transfer.destination)
                await backgroundTransfers.acknowledgeCompleted([transfer.id])
                saveHistory()
                guard let updated = downloads.first(where: { $0.id == downloadID }),
                    updated.images.allSatisfy({ $0.state == .saved || $0.state == .skipped })
                else { return }
                guard count > 0 else {
                    update(downloadID) {
                        $0.status = .failed
                        $0.detail = "No images were saved. Check the filters and failed requests."
                    }
                    saveHistory()
                    return
                }
                let filename = ArchiveTitle.filename(
                    for: updated.title, id: updated.id, useTitle: updated.useTitle)
                let destination = root.appendingPathComponent(filename)
                try FileManager.default.moveItem(at: partial, to: destination)
                try? FileManager.default.removeItem(at: checkpoint)
                let item = LibraryItem(
                    title: updated.title, filename: filename, source: updated.source, pageCount: count)
                items.insert(item, at: 0)
                do { try await persist().value } catch {
                    items.removeAll { $0.id == item.id }
                    try? FileManager.default.removeItem(at: destination)
                    throw error
                }
                update(downloadID) {
                    $0.status = $0.failures == 0 ? .completed : .completedWithErrors
                    $0.libraryID = item.id
                }
                saveHistory()
            } catch {
                try? FileManager.default.removeItem(at: transfer.destination)
                await backgroundTransfers.acknowledgeCompleted([transfer.id])
                update(downloadID) {
                    if !handledImage {
                        $0.failures += 1
                        $0.processed += 1
                        if let imageIndex = $0.images.firstIndex(where: { $0.url == transfer.url }) {
                            $0.images[imageIndex].state = .failed
                        }
                    }
                    $0.status = .failed
                    $0.detail =
                        "The background download could not be assembled. Resume or retry this download. \(error.localizedDescription)"
                }
                saveHistory()
            }
        }

        private func fetchBackgroundBatch(
            _ batch: [(Int, DownloadImage)], recordID: UUID, root: URL
        ) async -> [BackgroundFetchResult] {
            let service = backgroundTransfers
            return await withTaskGroup(of: BackgroundFetchResult.self) { group in
                for (index, image) in batch {
                    let transfer = BackgroundImageTransfer(
                        downloadID: recordID, url: image.url, referer: image.referer,
                        destination: root.appendingPathComponent(UUID().uuidString + ".download"))
                    group.addTask {
                        do {
                            let file = try await service.enqueue(transfer)
                            return BackgroundFetchResult(
                                index: index, image: image, transferID: transfer.id, file: file, error: nil)
                        } catch is CancellationError {
                            return BackgroundFetchResult(
                                index: index, image: image, transferID: transfer.id, file: nil, error: nil)
                        } catch {
                            return BackgroundFetchResult(
                                index: index, image: image, transferID: transfer.id, file: nil,
                                error: error.localizedDescription)
                        }
                    }
                }
                var results: [BackgroundFetchResult] = []
                for await result in group { results.append(result) }
                return results.sorted { $0.index < $1.index }
            }
        }
    #endif
}
