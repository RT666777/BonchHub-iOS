import UIKit

final class CanvasOverlayLayer: CALayer {
    var renderers: [CanvasRenderer] = [] {
        didSet { refresh() }
    }

    var camera: MapCamera = .default {
        didSet {
            guard camera != oldValue else { return }
            redrawIfNeeded()
        }
    }

    var traits: UITraitCollection = .current {
        didSet { refresh() }
    }

    override init() {
        super.init()
        contentsScale = UIScreen.main.scale
        needsDisplayOnBoundsChange = true
        actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "hidden": NSNull()]
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func refresh() {
        redrawIfNeeded()
    }

    private func redrawIfNeeded() {
        let hasContent = renderers.contains { $0.hasContent(at: camera) }
        isHidden = !hasContent

        guard hasContent else {
            contents = nil
            return
        }
        setNeedsDisplay()
    }

    override func draw(in context: CGContext) {
        let renderContext = CanvasRenderContext(
            cgContext: context,
            camera: camera,
            viewportSize: bounds.size,
            dirtyRect: context.boundingBoxOfClipPath,
            traitCollection: traits
        )
        for renderer in renderers {
            renderer.draw(in: renderContext)
        }
    }
}
