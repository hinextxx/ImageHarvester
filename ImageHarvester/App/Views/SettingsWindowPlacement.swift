#if os(macOS)
    import SwiftUI

    /// SwiftUI owns both scenes. Keep weak references so a closed main window can be released.
    @MainActor
    final class SettingsWindowPlacement: NSObject {
        weak var mainWindow: NSWindow?
        private weak var settingsWindow: NSWindow?
        private var hasPositioned = false

        func attach(_ window: NSWindow) {
            guard window !== settingsWindow else { return }
            NotificationCenter.default.removeObserver(self)
            settingsWindow = window
            hasPositioned = false
            let center = NotificationCenter.default
            center.addObserver(
                self, selector: #selector(position), name: NSWindow.didBecomeKeyNotification, object: window)
            center.addObserver(
                self, selector: #selector(closed), name: NSWindow.willCloseNotification, object: window)
            if window.isKeyWindow { position() }
        }

        @objc private func closed() {
            hasPositioned = false
        }

        @objc private func position() {
            guard !hasPositioned, let window = settingsWindow else { return }
            hasPositioned = true
            let main = mainWindow.flatMap { $0.isVisible && !$0.isMiniaturized ? $0 : nil }
            window.centerForPresentation(over: main)
        }
    }

    /// Resolve the actual scene window without relying on its title or a private SwiftUI identifier.
    struct SceneWindowReader: NSViewRepresentable {
        let attach: (NSWindow) -> Void

        func makeNSView(context: Context) -> Reader {
            let view = Reader()
            view.attach = attach
            return view
        }

        func updateNSView(_ nsView: Reader, context: Context) {}

        final class Reader: NSView {
            var attach: ((NSWindow) -> Void)?
            override func viewDidMoveToWindow() {
                super.viewDidMoveToWindow()
                if let window { attach?(window) }
            }
        }
    }
#endif
