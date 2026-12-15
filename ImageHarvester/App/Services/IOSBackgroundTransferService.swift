#if os(iOS)
    import Foundation
    import HarvesterCore

    private enum BackgroundTransferEvent: Sendable {
        case finished(taskIdentifier: Int, temporaryURL: URL?)
        case completed(taskIdentifier: Int, message: String?)
    }

    private final class BackgroundTransferDelegate: NSObject, URLSessionDownloadDelegate {
        nonisolated(unsafe) var event: (@Sendable (BackgroundTransferEvent) -> Void)?

        func urlSession(
            _ session: URLSession, downloadTask: URLSessionDownloadTask,
            didFinishDownloadingTo location: URL
        ) {
            let temporary = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension("download")
            do {
                try FileManager.default.copyItem(at: location, to: temporary)
                event?(.finished(taskIdentifier: downloadTask.taskIdentifier, temporaryURL: temporary))
            } catch {
                event?(.finished(taskIdentifier: downloadTask.taskIdentifier, temporaryURL: nil))
            }
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?
        ) {
            event?(
                .completed(
                    taskIdentifier: task.taskIdentifier,
                    message: error?.localizedDescription))
        }
    }

    /// Persistent URLSession background-transfer foundation for iOS.
    /// Archive assembly remains owned by AppStore so the same ZIP validation path is used.
    actor IOSBackgroundTransferService {
        static let shared = IOSBackgroundTransferService()

        private let delegate: BackgroundTransferDelegate
        private let session: URLSession
        private var root: URL?
        private var transfers: [Int: BackgroundImageTransfer] = [:]
        private var completed: [BackgroundImageTransfer] = []
        private var claimedCompleted: Set<UUID> = []
        private var temporaryURLs: [Int: URL] = [:]
        private var continuations: [Int: CheckedContinuation<URL, Error>] = [:]

        private init() {
            let delegate = BackgroundTransferDelegate()
            let configuration = URLSessionConfiguration.background(
                withIdentifier: "com.imageharvester.native.background-transfers")
            configuration.sessionSendsLaunchEvents = true
            configuration.isDiscretionary = false
            configuration.allowsCellularAccess = true
            self.delegate = delegate
            self.session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
            delegate.event = { [weak self] event in
                Task { await self?.handle(event) }
            }
        }

        func configure(root: URL) {
            self.root = root
            loadManifest()
        }

        func enqueue(_ transfer: BackgroundImageTransfer) async throws -> URL {
            var request = URLRequest(url: transfer.url)
            request.setValue("ImageHarvesterNative/0.1", forHTTPHeaderField: "User-Agent")
            if let referer = transfer.referer {
                request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer")
            }
            let task = session.downloadTask(with: request)
            var persisted = transfer
            persisted.taskIdentifier = task.taskIdentifier
            transfers[task.taskIdentifier] = persisted
            saveManifest()
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    continuations[task.taskIdentifier] = continuation
                    task.resume()
                }
            } onCancel: {
                Task { await self.cancel(transferID: transfer.id) }
            }
        }

        func cancel(transferID: UUID) async {
            guard let entry = transfers.first(where: { $0.value.id == transferID }),
                let task = await task(withIdentifier: entry.key)
            else { return }
            task.cancel()
        }

        func pendingTransfers() -> [BackgroundImageTransfer] {
            Array(transfers.values)
        }

        func completedTransfers() -> [BackgroundImageTransfer] {
            completed.filter { !claimedCompleted.contains($0.id) }
        }

        func acknowledgeCompleted(_ ids: Set<UUID>) {
            completed.removeAll { ids.contains($0.id) }
            claimedCompleted.subtract(ids)
            saveManifest()
        }

        private func task(withIdentifier identifier: Int) async -> URLSessionDownloadTask? {
            await withCheckedContinuation { continuation in
                session.getAllTasks { tasks in
                    continuation.resume(
                        returning: tasks.compactMap { $0 as? URLSessionDownloadTask }
                            .first { $0.taskIdentifier == identifier })
                }
            }
        }

        private func handle(_ event: BackgroundTransferEvent) {
            switch event {
            case .finished(let taskIdentifier, let temporaryURL):
                if let temporaryURL { temporaryURLs[taskIdentifier] = temporaryURL }
            case .completed(let taskIdentifier, let message):
                guard let transfer = transfers.removeValue(forKey: taskIdentifier) else { return }
                defer { saveManifest() }
                if let message {
                    continuations.removeValue(forKey: taskIdentifier)?.resume(
                        throwing: HarvesterError.message(message))
                    return
                }
                guard let temporary = temporaryURLs.removeValue(forKey: taskIdentifier) else {
                    continuations.removeValue(forKey: taskIdentifier)?.resume(
                        throwing: HarvesterError.message("The background download did not produce a file."))
                    return
                }
                do {
                    try FileManager.default.createDirectory(
                        at: transfer.destination.deletingLastPathComponent(),
                        withIntermediateDirectories: true)
                    try? FileManager.default.removeItem(at: transfer.destination)
                    try FileManager.default.moveItem(at: temporary, to: transfer.destination)
                    completed.append(transfer)
                    if continuations[taskIdentifier] != nil {
                        claimedCompleted.insert(transfer.id)
                    }
                    continuations.removeValue(forKey: taskIdentifier)?.resume(
                        returning: transfer.destination)
                } catch {
                    continuations.removeValue(forKey: taskIdentifier)?.resume(throwing: error)
                }
            }
        }

        private var manifestURL: URL? {
            root?.appendingPathComponent("background-transfers.json")
        }

        private func loadManifest() {
            guard let manifestURL, let data = try? Data(contentsOf: manifestURL) else { return }
            let decoder = JSONDecoder()
            let active: [BackgroundImageTransfer]
            if let manifest = try? decoder.decode(Manifest.self, from: data) {
                active = manifest.active
                completed = manifest.completed
            } else if let values = try? decoder.decode([BackgroundImageTransfer].self, from: data) {
                active = values
            } else {
                return
            }
            transfers = Dictionary(
                uniqueKeysWithValues: active.compactMap { value in
                    guard let identifier = value.taskIdentifier else { return nil }
                    return (identifier, value)
                })
        }

        private func saveManifest() {
            guard let manifestURL else { return }
            let values = Manifest(active: Array(transfers.values), completed: completed)
            do {
                try JSONEncoder().encode(values).write(to: manifestURL, options: .atomic)
            } catch {
                // The active DownloadRecord remains the source of truth for foreground recovery.
            }
        }

        private struct Manifest: Codable {
            let active: [BackgroundImageTransfer]
            let completed: [BackgroundImageTransfer]
        }
    }
#endif
