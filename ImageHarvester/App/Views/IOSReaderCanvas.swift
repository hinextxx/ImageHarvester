#if os(iOS)
    import HarvesterCore
    import SwiftUI
    import UIKit

    /// UIScrollView owns pinch anchoring and panning, instead of custom gesture physics.
    struct IOSReaderCanvas: UIViewRepresentable {
        let images: [CGImage]
        let revision: String
        @Binding var zoom: Double
        let turn: (ReaderPageSwipe.Direction) -> Void

        func makeUIView(context: Context) -> ReaderTouchScrollView { ReaderTouchScrollView() }

        func updateUIView(_ view: ReaderTouchScrollView, context: Context) {
            view.turn = turn
            view.zoomChanged = { zoom = $0 }
            view.setImages(images, revision: revision)
            if !view.isZooming, abs(view.zoomScale - zoom) > 0.001 {
                view.setZoomScale(zoom, animated: false)
            }
        }

        static func dismantleUIView(_ view: ReaderTouchScrollView, coordinator: ()) {
            view.turn = nil
            view.zoomChanged = nil
            view.delegate = nil
        }
    }

    final class ReaderTouchScrollView: UIScrollView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        var turn: ((ReaderPageSwipe.Direction) -> Void)?
        var zoomChanged: ((Double) -> Void)?
        private let spread = UIView()
        private var imageViews: [UIImageView] = []
        private var identities: [ObjectIdentifier] = []
        private var revision = ""
        private var viewport = CGSize.zero
        private var updatingLayout = false

        init() {
            super.init(frame: .zero)
            delegate = self
            minimumZoomScale = 1
            maximumZoomScale = 4
            contentInsetAdjustmentBehavior = .never
            accessibilityLabel = "Reading canvas"
            addSubview(spread)
            for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
                let gesture = UISwipeGestureRecognizer(target: self, action: #selector(swiped))
                gesture.direction = direction
                gesture.delegate = self
                addGestureRecognizer(gesture)
            }
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        func setImages(_ images: [CGImage], revision: String) {
            let ids = images.map { ObjectIdentifier($0) }
            guard identities != ids || self.revision != revision else { return }
            identities = ids
            self.revision = revision
            for image in imageViews { image.removeFromSuperview() }
            imageViews = images.map {
                let view = UIImageView(image: UIImage(cgImage: $0))
                view.contentMode = .scaleAspectFit
                view.isAccessibilityElement = true
                view.accessibilityLabel = "Archive page"
                spread.addSubview(view)
                return view
            }
            layoutPages()
            setContentOffset(.zero, animated: false)
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if viewport != bounds.size { layoutPages() }
        }

        private func layoutPages() {
            guard !updatingLayout else { return }
            updatingLayout = true
            defer { updatingLayout = false }
            let scale = zoomScale
            setZoomScale(1, animated: false)
            viewport = bounds.size
            spread.frame = CGRect(origin: .zero, size: viewport)
            contentSize = viewport
            let count = max(1, imageViews.count)
            let width = max(1, (viewport.width - 24 - CGFloat(count - 1) * 8) / CGFloat(count))
            for (index, image) in imageViews.enumerated() {
                image.frame = CGRect(
                    x: 12 + CGFloat(index) * (width + 8), y: 12,
                    width: width, height: max(1, viewport.height - 24))
            }
            setZoomScale(scale, animated: false)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { spread }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            if isZooming, !updatingLayout { zoomChanged?(min(4, max(1, zoomScale))) }
        }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            if !updatingLayout { zoomChanged?(min(4, max(1, scale))) }
        }

        override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer is UISwipeGestureRecognizer { return zoomScale <= 1.01 }
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // At Fit, the scroll view's pan recognizer must not swallow a page swipe.
            zoomScale <= 1.01 && otherGestureRecognizer === panGestureRecognizer
        }

        @objc private func swiped(_ gesture: UISwipeGestureRecognizer) {
            guard zoomScale <= 1.01 else { return }
            turn?(gesture.direction == .left ? .next : .previous)
        }
    }
#endif
