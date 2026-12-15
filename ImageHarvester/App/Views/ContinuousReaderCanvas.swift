import CoreGraphics
import HarvesterCore
import SwiftUI

/// The native bridge owns only canvas geometry, not archive state or reader controls.
@MainActor private final class ContinuousCanvasState {
    var geometry = ContinuousReaderLayout(count: 0, width: 1, ratios: [:])
    var ratios: [Int: Double] = [:]
    var revision: UUID?
    var request: UUID?
    var pending: ContinuousReaderPosition?
    var lastPosition: ContinuousReaderPosition?
    var count = 0
    var updating = false
    var scheduled = false

    func update(
        count: Int, images: [Int: CGImage], revision: UUID,
        request: UUID, page: Int, fraction: Double
    ) -> Bool {
        let changed = self.count != count || self.revision != revision
        if self.count != count {
            ratios = [:]
            self.request = nil
            self.count = count
        }
        for (index, image) in images {
            ratios[index] = Double(image.height) / Double(image.width)
        }
        self.revision = revision
        if self.request != request {
            pending = ContinuousReaderPosition(page: page, fraction: fraction)
            self.request = request
        }
        return changed
    }
}

#if os(macOS)
    import AppKit

    struct MacContinuousReaderCanvas: NSViewRepresentable {
        let pageCount: Int
        let images: [Int: CGImage]
        let loading: Set<Int>
        let errors: [Int: String]
        let revision: UUID
        let scrollRequest: UUID
        let initialPage: Int
        let initialFraction: Double
        @Binding var zoom: Double
        let load: ([Int]) -> Void
        let retry: (Int) -> Void
        let pageChanged: (Int, Double) -> Void

        func makeNSView(context: Context) -> MacContinuousReaderScrollView { MacContinuousReaderScrollView() }
        func updateNSView(_ view: MacContinuousReaderScrollView, context: Context) {
            view.loadPages = load
            view.retryPage = retry
            view.pageChanged = pageChanged
            view.zoomChanged = { zoom = $0 }
            view.setState(
                pageCount: pageCount, images: images, loading: loading, errors: errors,
                revision: revision, request: scrollRequest, page: initialPage, fraction: initialFraction)
            if abs(view.magnification - zoom) > 0.001 {
                let bounds = view.contentView.bounds
                view.setMagnification(zoom, centeredAt: NSPoint(x: bounds.midX, y: bounds.midY))
            }
        }
        static func dismantleNSView(_ view: MacContinuousReaderScrollView, coordinator: ()) {
            view.loadPages = nil
            view.retryPage = nil
            view.pageChanged = nil
            view.zoomChanged = nil
        }
    }

    final class MacContinuousReaderScrollView: NSScrollView {
        var loadPages: (([Int]) -> Void)?
        var retryPage: ((Int) -> Void)?
        var pageChanged: ((Int, Double) -> Void)?
        var zoomChanged: ((Double) -> Void)?
        private let document = MacContinuousReaderDocumentView()
        private let state = ContinuousCanvasState()
        private var pageViews: [MacContinuousReaderPageView] = []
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
            documentView = document
            setAccessibilityLabel("Continuous reading canvas")
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override var acceptsFirstResponder: Bool { true }

        func setState(
            pageCount: Int, images: [Int: CGImage], loading: Set<Int>, errors: [Int: String],
            revision: UUID, request: UUID, page: Int, fraction: Double
        ) {
            let changed = state.update(
                count: pageCount, images: images, revision: revision,
                request: request, page: page, fraction: fraction)
            if pageViews.count != pageCount {
                for view in pageViews { view.removeFromSuperview() }
                pageViews = (0..<pageCount).map { index in
                    let view = MacContinuousReaderPageView(index: index)
                    view.retryHandler = { [weak self] in self?.retryPage?(index) }
                    document.addSubview(view)
                    return view
                }
            }
            for view in pageViews {
                view.update(
                    image: images[view.index], loading: loading.contains(view.index),
                    error: errors[view.index])
            }
            if changed || state.pending != nil { layoutPages() }
            scheduleReport()
        }

        override func layout() {
            super.layout()
            if viewport != contentView.frame.size || state.pending != nil { layoutPages() }
        }

        private func layoutPages() {
            guard !state.updating, contentView.frame.width > 0, contentView.frame.height > 0,
                !pageViews.isEmpty
            else { return }
            state.updating = true
            let position = state.pending ?? state.geometry.position(at: contentView.bounds.minY)
            viewport = contentView.frame.size
            state.geometry = ContinuousReaderLayout(
                count: pageViews.count, width: viewport.width, ratios: state.ratios)
            for view in pageViews { view.frame = state.geometry.frames[view.index] }
            document.setFrameSize(
                CGSize(width: viewport.width, height: max(viewport.height, state.geometry.size.height)))
            let y = min(
                state.geometry.offset(for: position),
                max(0, document.frame.height - contentView.bounds.height))
            contentView.scroll(to: NSPoint(x: contentView.bounds.minX, y: y))
            state.pending = nil
            state.updating = false
            reflectScrolledClipView(contentView)
        }

        override func reflectScrolledClipView(_ clipView: NSClipView) {
            super.reflectScrolledClipView(clipView)
            scheduleReport()
        }

        // Defer native callbacks until after SwiftUI's representable update has completed.
        private func scheduleReport() {
            guard !state.updating, !state.scheduled else { return }
            state.scheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.state.scheduled = false
                guard self.state.pending == nil, !self.pageViews.isEmpty else { return }
                let visible = self.contentView.bounds
                let position = self.state.geometry.readingPosition(
                    offset: visible.minY, viewportHeight: visible.height)
                if self.state.lastPosition != position {
                    self.state.lastPosition = position
                    self.pageChanged?(position.page, position.fraction)
                }
                self.loadPages?(
                    self.state.geometry.requestedPages(offset: visible.minY, height: visible.height))
            }
        }

        override func magnify(with event: NSEvent) {
            super.magnify(with: event)
            zoomChanged?(magnification)
        }
    }
    private final class MacContinuousReaderDocumentView: NSView {
        override var isFlipped: Bool { true }
        override func mouseDown(with event: NSEvent) {
            enclosingScrollView?.window?.makeFirstResponder(enclosingScrollView)
        }
    }

    private final class MacContinuousReaderPageView: NSView {
        let index: Int
        private var identity: ObjectIdentifier?
        private let imageView = NSImageView()
        private let spinner = NSProgressIndicator()
        private let status = NSTextField(labelWithString: "")
        private let retryButton = NSButton(title: "Retry", target: nil, action: nil)

        init(index: Int) {
            self.index = index
            super.init(frame: .zero)
            wantsLayer = true
            layer?.cornerRadius = 10
            layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
            imageView.imageScaling = .scaleProportionallyUpOrDown
            imageView.imageAlignment = .alignCenter
            imageView.setAccessibilityLabel("Archive page \(index + 1)")
            addSubview(imageView)
            spinner.style = .spinning
            spinner.controlSize = .regular
            spinner.isDisplayedWhenStopped = false
            addSubview(spinner)
            status.alignment = .center
            status.textColor = .secondaryLabelColor
            status.maximumNumberOfLines = 2
            addSubview(status)
            retryButton.target = self
            retryButton.action = #selector(retry)
            retryButton.isHidden = true
            addSubview(retryButton)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        func update(image: CGImage?, loading: Bool, error: String?) {
            if identity != image.map(ObjectIdentifier.init) {
                imageView.image = image.map { NSImage(cgImage: $0, size: .zero) }
                identity = image.map(ObjectIdentifier.init)
            }
            spinner.isHidden = !loading
            if loading { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
            status.stringValue =
                error.map { "Page \(index + 1)\n\($0)" }
                ?? (image == nil && !loading ? "Page \(index + 1)" : "")
            retryButton.isHidden = error == nil
            needsLayout = true
        }

        override func layout() {
            super.layout()
            imageView.frame = bounds
            spinner.frame = NSRect(x: bounds.midX - 10, y: bounds.midY - 10, width: 20, height: 20)
            status.frame = NSRect(x: 16, y: bounds.midY - 32, width: bounds.width - 32, height: 48)
            retryButton.sizeToFit()
            retryButton.frame.origin = NSPoint(
                x: bounds.midX - retryButton.frame.width / 2, y: status.frame.minY - 42)
        }

        @objc private func retry() { retryHandler?() }
        var retryHandler: (() -> Void)?
    }
#else
    import UIKit

    struct IOSContinuousReaderCanvas: UIViewRepresentable {
        let pageCount: Int
        let images: [Int: CGImage]
        let loading: Set<Int>
        let errors: [Int: String]
        let revision: UUID
        let scrollRequest: UUID
        let initialPage: Int
        let initialFraction: Double
        @Binding var zoom: Double
        let load: ([Int]) -> Void
        let retry: (Int) -> Void
        let pageChanged: (Int, Double) -> Void

        func makeUIView(context: Context) -> IOSContinuousReaderScrollView { IOSContinuousReaderScrollView() }
        func updateUIView(_ view: IOSContinuousReaderScrollView, context: Context) {
            view.loadPages = load
            view.retryPage = retry
            view.pageChanged = pageChanged
            view.zoomChanged = { zoom = $0 }
            view.setState(
                pageCount: pageCount, images: images, loading: loading, errors: errors,
                revision: revision, request: scrollRequest, page: initialPage, fraction: initialFraction)
            if !view.isZooming, abs(view.zoomScale - zoom) > 0.001 {
                view.setZoomScale(zoom, animated: false)
            }
        }
        static func dismantleUIView(_ view: IOSContinuousReaderScrollView, coordinator: ()) {
            view.loadPages = nil
            view.retryPage = nil
            view.pageChanged = nil
            view.zoomChanged = nil
            view.delegate = nil
        }
    }

    final class IOSContinuousReaderScrollView: UIScrollView, UIScrollViewDelegate {
        var loadPages: (([Int]) -> Void)?
        var retryPage: ((Int) -> Void)?
        var pageChanged: ((Int, Double) -> Void)?
        var zoomChanged: ((Double) -> Void)?
        private let document = UIView()
        private let state = ContinuousCanvasState()
        private var pageViews: [IOSContinuousReaderPageView] = []
        private var viewport = CGSize.zero

        init() {
            super.init(frame: .zero)
            delegate = self
            minimumZoomScale = 1
            maximumZoomScale = 4
            showsVerticalScrollIndicator = true
            showsHorizontalScrollIndicator = true
            contentInsetAdjustmentBehavior = .never
            accessibilityLabel = "Continuous reading canvas"
            addSubview(document)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        func setState(
            pageCount: Int, images: [Int: CGImage], loading: Set<Int>, errors: [Int: String],
            revision: UUID, request: UUID, page: Int, fraction: Double
        ) {
            let changed = state.update(
                count: pageCount, images: images, revision: revision,
                request: request, page: page, fraction: fraction)
            if pageViews.count != pageCount {
                for view in pageViews { view.removeFromSuperview() }
                pageViews = (0..<pageCount).map { index in
                    let view = IOSContinuousReaderPageView(index: index)
                    view.retryHandler = { [weak self] in self?.retryPage?(index) }
                    document.addSubview(view)
                    return view
                }
            }
            for view in pageViews {
                view.update(
                    image: images[view.index], loading: loading.contains(view.index),
                    error: errors[view.index])
            }
            if changed || state.pending != nil { layoutPages() }
            scheduleReport()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if viewport != bounds.size || state.pending != nil { layoutPages() }
        }

        private func layoutPages() {
            guard !state.updating, bounds.width > 0, bounds.height > 0, !pageViews.isEmpty else { return }
            state.updating = true
            let position = state.pending ?? state.geometry.position(at: contentOffset.y / zoomScale)
            viewport = bounds.size
            state.geometry = ContinuousReaderLayout(
                count: pageViews.count, width: viewport.width, ratios: state.ratios)
            for view in pageViews { view.frame = state.geometry.frames[view.index] }
            let size = CGSize(width: viewport.width, height: max(viewport.height, state.geometry.size.height))
            // Keep UIKit's zoom transform intact while updating the unscaled document bounds.
            document.bounds = CGRect(origin: .zero, size: size)
            document.center = CGPoint(x: size.width * zoomScale / 2, y: size.height * zoomScale / 2)
            contentSize = CGSize(width: size.width * zoomScale, height: size.height * zoomScale)
            let y = min(
                state.geometry.offset(for: position) * zoomScale, max(0, contentSize.height - bounds.height))
            setContentOffset(CGPoint(x: contentOffset.x, y: y), animated: false)
            state.pending = nil
            state.updating = false
            scheduleReport()
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { document }
        func scrollViewDidZoom(_ scrollView: UIScrollView) { scheduleReport() }
        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            zoomChanged?(min(4, max(1, scale)))
        }
        func scrollViewDidScroll(_ scrollView: UIScrollView) { scheduleReport() }

        private func scheduleReport() {
            guard !state.updating, !state.scheduled else { return }
            state.scheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.state.scheduled = false
                guard self.state.pending == nil, !self.pageViews.isEmpty else { return }
                let y = self.contentOffset.y / self.zoomScale
                let position = self.state.geometry.readingPosition(
                    offset: y, viewportHeight: self.bounds.height / self.zoomScale)
                if self.state.lastPosition != position {
                    self.state.lastPosition = position
                    self.pageChanged?(position.page, position.fraction)
                }
                self.loadPages?(
                    self.state.geometry.requestedPages(offset: y, height: self.bounds.height / self.zoomScale)
                )
            }
        }
    }
    private final class IOSContinuousReaderPageView: UIView {
        let index: Int
        private var identity: ObjectIdentifier?
        private let imageView = UIImageView()
        private let spinner = UIActivityIndicatorView(style: .medium)
        private let status = UILabel()
        private let retryButton = UIButton(type: .system)
        var retryHandler: (() -> Void)?

        init(index: Int) {
            self.index = index
            super.init(frame: .zero)
            backgroundColor = .secondarySystemBackground
            layer.cornerRadius = 10
            clipsToBounds = true
            imageView.contentMode = .scaleAspectFit
            imageView.isAccessibilityElement = true
            imageView.accessibilityLabel = "Archive page \(index + 1)"
            addSubview(imageView)
            addSubview(spinner)
            status.textAlignment = .center
            status.textColor = .secondaryLabel
            status.numberOfLines = 2
            addSubview(status)
            retryButton.setTitle("Retry", for: .normal)
            retryButton.addTarget(self, action: #selector(retry), for: .touchUpInside)
            retryButton.isHidden = true
            addSubview(retryButton)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        func update(image: CGImage?, loading: Bool, error: String?) {
            if identity != image.map(ObjectIdentifier.init) {
                imageView.image = image.map(UIImage.init(cgImage:))
                identity = image.map(ObjectIdentifier.init)
            }
            if loading { spinner.startAnimating() } else { spinner.stopAnimating() }
            status.text =
                error.map { "Page \(index + 1)\n\($0)" }
                ?? (image == nil && !loading ? "Page \(index + 1)" : nil)
            retryButton.isHidden = error == nil
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            imageView.frame = bounds
            spinner.center = CGPoint(x: bounds.midX, y: bounds.midY)
            status.frame = CGRect(x: 16, y: bounds.midY - 32, width: bounds.width - 32, height: 48)
            retryButton.sizeToFit()
            retryButton.center = CGPoint(x: bounds.midX, y: status.frame.minY - 20)
        }

        @objc private func retry() { retryHandler?() }
    }
#endif
