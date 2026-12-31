#if os(macOS)
    import AppKit

    extension NSWindow {
        func centerForPresentation(over host: NSWindow?) {
            guard let screen = host?.screen ?? NSScreen.main ?? self.screen else { return }
            let visible = screen.visibleFrame
            let frame = host?.frame ?? visible
            let size = self.frame.size
            let origin = Self.origin(for: size, over: frame, within: visible)
            setFrameOrigin(origin)

            // SwiftUI and Sparkle can adjust the initial size after the window becomes key. Correct only the
            // initial layout, without moving a dialog the user has dragged or refocused.
            DispatchQueue.main.async { [weak window = self] in
                guard let window, window.isVisible, window.frame.origin == origin,
                    window.frame.size != size
                else { return }
                window.setFrameOrigin(Self.origin(for: window.frame.size, over: frame, within: visible))
            }
        }

        private static func origin(for size: NSSize, over frame: NSRect, within visible: NSRect) -> NSPoint {
            let x = frame.midX - size.width / 2
            let y = frame.midY - size.height / 2
            return NSPoint(
                x: max(visible.minX, min(x.rounded(), visible.maxX - size.width)),
                y: max(visible.minY, min(y.rounded(), visible.maxY - size.height)))
        }
    }
#endif
