#if os(macOS)
    import Combine
    import Foundation
    import Observation
    import Sparkle

    @MainActor @Observable
    final class SoftwareUpdates: NSObject, SPUUpdaterDelegate {
        static let saveReadingPositions = Notification.Name("ImageHarvester.saveReadingPositionsForUpdate")
        static let releases = URL(string: "https://github.com/hinextxx/ImageHarvester/releases")!
        #if arch(arm64)
            private static let channel = "arm64"
        #else
            private static let channel = "amd64"
        #endif

        @ObservationIgnored private let placement = UpdateWindowPlacement()
        @ObservationIgnored private var controller: SPUStandardUpdaterController?
        @ObservationIgnored private weak var store: AppStore?
        @ObservationIgnored private var observations: Set<AnyCancellable> = []
        @ObservationIgnored private var install: (() -> Void)?

        private(set) var isAvailable = false
        private(set) var canCheck = false
        private(set) var checksDaily = false
        private(set) var downloadsAutomatically = false
        private(set) var lastChecked: Date?
        private(set) var restartPending = false
        private(set) var isPreparing = false
        private(set) var saveFailed = false

        func start(store: AppStore) {
            #if !DEBUG
                let bundle = Bundle.main
                guard controller == nil, bundle.bundleIdentifier == "com.imageharvester.native",
                    let key = bundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String,
                    Data(base64Encoded: key)?.count == 32,
                    let feed = bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String,
                    let url = URL(string: feed), url.scheme == "https", url.host != nil
                else { return }

                let controller = SPUStandardUpdaterController(
                    startingUpdater: false, updaterDelegate: self, userDriverDelegate: placement)
                let updater = controller.updater
                do { try updater.start() } catch { return }
                self.controller = controller
                self.store = store
                lastChecked = updater.lastUpdateCheckDate
                // Sparkle persists preferences and may change them in its own dialogs.
                updater.publisher(for: \.canCheckForUpdates)
                    .sink { [weak self] in self?.canCheck = $0 }.store(in: &observations)
                updater.publisher(for: \.automaticallyChecksForUpdates)
                    .sink { [weak self] in self?.checksDaily = $0 }.store(in: &observations)
                updater.publisher(for: \.automaticallyDownloadsUpdates)
                    .sink { [weak self] in self?.downloadsAutomatically = $0 }.store(in: &observations)
                isAvailable = true
            #endif
        }

        func setDailyChecks(_ enabled: Bool) {
            guard let updater = controller?.updater else { return }
            if !enabled { updater.automaticallyDownloadsUpdates = false }
            updater.automaticallyChecksForUpdates = enabled
        }

        func setAutomaticDownloads(_ enabled: Bool) {
            guard checksDaily else { return }
            controller?.updater.automaticallyDownloadsUpdates = enabled
        }

        func check() {
            guard canCheck, !restartPending else { return }
            placement.beginCheck()
            controller?.updater.checkForUpdates()
        }

        func allowedChannels(for updater: SPUUpdater) -> Set<String> { [Self.channel] }

        func feedURLString(for updater: SPUUpdater) -> String? {
            // Use the feed embedded in this slice even if defaults contain a stale override.
            Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String
        }

        func updater(
            _ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?
        ) {
            lastChecked = updater.lastUpdateCheckDate
            install = nil
            restartPending = false
            saveFailed = false
        }

        func updater(
            _ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
            untilInvokingBlock installHandler: @escaping () -> Void
        ) -> Bool {
            // If work is in flight, let the user confirm the restart when it finishes.
            install = installHandler
            restartPending = true
            restartIfIdle()
            return true
        }

        func restartIfIdle() {
            guard let store, !store.isBusyForUpdate, install != nil, !isPreparing else { return }
            isPreparing = true
            saveFailed = false
            // Reader windows normally save their positions on disappearance, too late for relaunch.
            NotificationCenter.default.post(name: Self.saveReadingPositions, object: nil)
            Task { @MainActor in
                defer { isPreparing = false }
                do {
                    try await store.flushLibraryForUpdate()
                } catch {
                    saveFailed = true
                    return
                }
                guard !store.isBusyForUpdate, let install else { return }
                self.install = nil
                restartPending = false
                install()
            }
        }
    }
#endif
