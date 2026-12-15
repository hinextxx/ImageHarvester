#if os(macOS)
    import AppKit
    import HarvesterCore
    import SwiftUI

    /// AppKit supplies anchored magnification and native scrolling; SwiftUI owns reader state.
    struct MacReaderCanvas: NSViewRepresentable {
        let images: [CGImage]
        let revision: String
        @Binding var zoom: Double
        let turn: (ReaderPageSwipe.Direction) -> Void

        func makeNSView(context: Context) -> ReaderScrollView { ReaderScrollView() }

        func updateNSView(_ view: ReaderScrollView, context: Context) {
            view.turn = turn
            view.zoomChanged = { zoom = $0 }
            view.setImages(images, revision: revision)
            if abs(view.magnification - zoom) > 0.001 {
                let bounds = view.contentView.bounds
                view.setMagnification(zoom, centeredAt: NSPoint(x: bounds.midX, y: bounds.midY))
            }
        }

        static func dismantleNSView(_ view: ReaderScrollView, coordinator: ()) {
            view.turn = nil
            view.zoomChanged = nil
        }
    }

    final class ReaderScrollView: NSScrollView {
        var turn: ((ReaderPageSwipe.Direction) -> Void)?
        var zoomChanged: ((Double) -> Void)?
        private let spread = ReaderDocumentView()
        private var imageViews: [NSImageView] = []
        private var identities: [ObjectIdentifier] = []
        private var revision = ""
        private var swipe = ReaderPageSwipe()
        private var viewport = CGSize.zero

        init() {
            super.init(frame: .zero)
            drawsBackground = false
            borderType = .noBorder
            hasHorizontalScroller = true
            hasVerticalScroller = true
            scrollerStyle = .overlay
            autohidesScrollers = true
            allowsMagnification = true
            minMagnification = 1
            maxMagnification = 4
            documentView = spread
            setAccessibilityLabel("Reading canvas")
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override var acceptsFirstResponder: Bool { true }
        // Keep key events here instead of forwarding focus to the presentation-only document.
        override func becomeFirstResponder() -> Bool { true }

        func setImages(_ images: [CGImage], revision: String) {
            let ids = images.map { ObjectIdentifier($0) }
            guard ids != identities || revision != self.revision else { return }
            identities = ids
            self.revision = revision
            for image in imageViews { image.removeFromSuperview() }
            imageViews = images.map {
                let view = ReaderPageImageView()
                view.image = NSImage(cgImage: $0, size: .zero)
                view.imageScaling = .scaleProportionallyUpOrDown
                view.imageAlignment = .alignCenter
                view.setAccessibilityLabel("Archive page")
                spread.addSubview(view)
                return view
            }
            layoutPages()
            contentView.scroll(to: .zero)
            reflectScrolledClipView(contentView)
        }

        override func layout() {
            super.layout()
            if viewport != contentView.frame.size { layoutPages() }
        }

        private func layoutPages() {
            viewport = contentView.frame.size
            spread.setFrameSize(viewport)
            let count = max(1, imageViews.count)
            let width = max(1, (viewport.width - 24 - CGFloat(count - 1) * 8) / CGFloat(count))
            for (index, image) in imageViews.enumerated() {
                image.frame = NSRect(
                    x: 12 + CGFloat(index) * (width + 8), y: 12,
                    width: width, height: max(1, viewport.height - 24))
            }
        }

        override func magnify(with event: NSEvent) {
            super.magnify(with: event)
            zoomChanged?(magnification)
        }

        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
            super.mouseDown(with: event)
        }

        override func keyDown(with event: NSEvent) {
            if event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
                magnification <= 1.01, event.keyCode == 123 || event.keyCode == 124
            {
                turn?(event.keyCode == 123 ? .previous : .next)
            } else {
                super.keyDown(with: event)
            }
        }

        override func scrollWheel(with event: NSEvent) {
            guard event.hasPreciseScrollingDeltas,
                !event.phase.isEmpty || !event.momentumPhase.isEmpty
            else {
                super.scrollWheel(with: event)
                return
            }
            let phase: ReaderPageSwipe.Phase =
                event.phase.contains(.began)
                ? .began
                : event.phase.contains(.cancelled)
                    ? .cancelled
                    : event.phase.contains(.ended) ? .ended : .changed
            let atFit = magnification <= 1.01
            if let direction = swipe.update(
                x: event.scrollingDeltaX, y: event.scrollingDeltaY, phase: phase,
                atFit: atFit, momentum: !event.momentumPhase.isEmpty)
            {
                turn?(direction)
            }
            if !atFit { super.scrollWheel(with: event) }
        }
    }
    private final class ReaderDocumentView: NSView {
        override var isFlipped: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if let scroll = enclosingScrollView { window?.makeFirstResponder(scroll) }
        }
    }

    private final class ReaderPageImageView: NSImageView {
        override func mouseDown(with event: NSEvent) {
            if let scroll = enclosingScrollView { window?.makeFirstResponder(scroll) }
        }
    }
#endif
