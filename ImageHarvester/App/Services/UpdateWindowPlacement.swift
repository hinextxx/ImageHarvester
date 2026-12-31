#if os(macOS)
    import AppKit
    import Sparkle

    /// Sparkle creates its own windows outside the SwiftUI scene hierarchy.
    @MainActor
    final class UpdateWindowPlacement: NSObject, @preconcurrency SPUStandardUserDriverDelegate {
        private weak var anchor: NSWindow?
        private let placed = NSHashTable<NSWindow>.weakObjects()
        private let framework = Bundle(for: SPUStandardUpdaterController.self)
        private var showingAlert = false

        override init() {
            super.init()
            for event in [NSWindow.didBecomeKeyNotification, NSWindow.didChangeOcclusionStateNotification] {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(windowShown), name: event, object: nil)
            }
        }

        func beginCheck() {
            anchor = presentingWindow()
        }

        func standardUserDriverWillFinishUpdateSession() {
            anchor = nil
        }

        // Sparkle uses a synchronous NSAlert for "up to date" and error messages.
        func standardUserDriverWillShowModalAlert() {
            showingAlert = true
            RunLoop.main.perform(inModes: [.modalPanel]) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.showingAlert, let alert = NSApp.modalWindow else { return }
                    self.center(alert)
                }
            }
        }

        func standardUserDriverDidShowModalAlert() {
            showingAlert = false
        }

        @objc private func windowShown(_ notification: Notification) {
            guard let window = notification.object as? NSWindow, window.isVisible,
                let controller = window.windowController, Bundle(for: type(of: controller)) == framework
            else { return }
            center(window)
        }

        private func presentingWindow(excluding dialog: NSWindow? = nil) -> NSWindow? {
            // Background checks may start with neither a key nor a main window.
            let preferred = [anchor, NSApp.keyWindow, NSApp.mainWindow].compactMap { $0 }
            return (preferred + NSApp.orderedWindows).first { candidate in
                guard candidate !== dialog, candidate.isVisible, !candidate.isMiniaturized,
                    candidate.canBecomeMain, !placed.contains(candidate)
                else { return false }
                guard let controller = candidate.windowController else { return true }
                return Bundle(for: type(of: controller)) != framework
            }
        }

        private func center(_ window: NSWindow) {
            guard !placed.contains(window) else { return }
            let host = presentingWindow(excluding: window)
            placed.add(window)
            window.centerForPresentation(over: host)
        }
    }
#endif
