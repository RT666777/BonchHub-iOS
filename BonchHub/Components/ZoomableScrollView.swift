import SwiftUI
import UIKit

final class ZoomingImageScrollView: UIScrollView, UIScrollViewDelegate {
    var onSingleTap: (() -> Void)?
    var onZoomedChange: ((Bool) -> Void)?

    var image: UIImage? {
        get { imageView.image }
        set {
            guard newValue !== imageView.image else { return }
            imageView.image = newValue
            setNeedsLayout()
        }
    }

    private let imageView = UIImageView()
    private var laidOutFitSize: CGSize = .zero
    private var laidOutBoundsSize: CGSize = .zero
    private(set) var isZoomed = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = 5
        bouncesZoom = true
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        decelerationRate = .fast
        backgroundColor = .clear

        imageView.contentMode = .scaleAspectFit
        addSubview(imageView)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)

        let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap))
        singleTap.require(toFail: doubleTap)
        addGestureRecognizer(singleTap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }

        let fitSize = FullScreenImageGeometry.fitSize(for: imageView.image?.size ?? .zero, in: bounds.size)
        guard bounds.size != laidOutBoundsSize || !fitSize.isClose(to: laidOutFitSize) else { return }
        laidOutBoundsSize = bounds.size
        laidOutFitSize = fitSize

        zoomScale = minimumZoomScale
        imageView.frame = CGRect(origin: .zero, size: fitSize)
        contentSize = fitSize
        let insets = centeringInsets()
        contentInset = insets
        contentOffset = CGPoint(x: -insets.left, y: -insets.top)
    }

    private func centeringInsets() -> UIEdgeInsets {
        let x = max((bounds.width - contentSize.width) / 2, 0)
        let y = max((bounds.height - contentSize.height) / 2, 0)
        return UIEdgeInsets(top: y, left: x, bottom: y, right: x)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        imageView
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        let insets = centeringInsets()
        if contentInset != insets {
            contentInset = insets
        }

        let zoomed = zoomScale > minimumZoomScale + 0.05
        guard zoomed != isZoomed else { return }
        isZoomed = zoomed
        DispatchQueue.main.async { [weak self] in
            self?.onZoomedChange?(zoomed)
        }
    }

    @objc private func handleSingleTap() {
        onSingleTap?()
    }

    @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        if zoomScale > minimumZoomScale {
            setZoomScale(minimumZoomScale, animated: true)
            return
        }
        let scale: CGFloat = 3
        let point = recognizer.location(in: imageView)
        let size = CGSize(width: bounds.width / scale, height: bounds.height / scale)
        zoom(
            to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height),
            animated: true
        )
    }
}

private extension CGSize {
    func isClose(to other: CGSize) -> Bool {
        abs(width - other.width) < 0.5 && abs(height - other.height) < 0.5
    }
}

struct ZoomableImageScrollView: UIViewRepresentable {
    let image: UIImage
    @Binding var isZoomed: Bool
    var onSingleTap: (() -> Void)?

    func makeUIView(context: Context) -> ZoomingImageScrollView {
        ZoomingImageScrollView()
    }

    func updateUIView(_ uiView: ZoomingImageScrollView, context: Context) {
        uiView.image = image
        uiView.onSingleTap = onSingleTap
        let isZoomed = $isZoomed
        uiView.onZoomedChange = { zoomed in
            if isZoomed.wrappedValue != zoomed { isZoomed.wrappedValue = zoomed }
        }
    }

    static func dismantleUIView(_ uiView: ZoomingImageScrollView, coordinator: ()) {
        guard uiView.isZoomed, let onZoomedChange = uiView.onZoomedChange else { return }
        DispatchQueue.main.async { onZoomedChange(false) }
    }
}
