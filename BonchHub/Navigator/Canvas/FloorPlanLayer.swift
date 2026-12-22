import QuartzCore
import UIKit

final class FloorPlanLayer: CALayer {
    private let baseLayer = CALayer()
    private let detailLayer = CALayer()

    private(set) var baseContent: FloorPlanFrame?
    private(set) var detailContent: FloorPlanFrame?

    var floor: Floor? { detailContent?.floor ?? baseContent?.floor }

    override init() {
        super.init()
        setUp()
    }

    override init(layer: Any) {
        super.init(layer: layer)
        setUp()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setUp() {
        anchorPoint = .zero

        for sublayer in [baseLayer, detailLayer] {
            sublayer.anchorPoint = .zero
            sublayer.magnificationFilter = .linear
            sublayer.minificationFilter = .linear
            sublayer.actions = [
                "contents": NSNull(),
                "bounds": NSNull(),
                "position": NSNull(),
                "transform": NSNull(),
                "hidden": NSNull()
            ]
            addSublayer(sublayer)
        }
    }

    func updateContentsScale(_ scale: CGFloat) {
        guard scale > 0, contentsScale != scale else { return }
        contentsScale = scale
        baseLayer.contentsScale = scale
        detailLayer.contentsScale = scale
    }

    func setBase(_ content: FloorPlanFrame, camera: MapCamera, viewportSize: CGSize) {
        baseContent = content
        baseLayer.contents = content.image
        apply(camera: camera, viewportSize: viewportSize)
    }

    func setDetail(_ content: FloorPlanFrame, camera: MapCamera, viewportSize: CGSize) {
        detailContent = content
        detailLayer.contents = content.image
        apply(camera: camera, viewportSize: viewportSize)
    }

    func clearContent() {
        baseContent = nil
        detailContent = nil
        baseLayer.contents = nil
        detailLayer.contents = nil
    }

    func apply(camera: MapCamera, viewportSize: CGSize) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        place(baseLayer, content: baseContent, camera: camera, viewportSize: viewportSize)
        place(detailLayer, content: detailContent, camera: camera, viewportSize: viewportSize)
        CATransaction.commit()
    }

    private func place(
        _ layer: CALayer,
        content: FloorPlanFrame?,
        camera: MapCamera,
        viewportSize: CGSize
    ) {
        guard let content else {
            layer.isHidden = true
            return
        }
        layer.isHidden = false
        layer.setAffineTransform(camera.rotationTransform)
        layer.bounds = CGRect(
            origin: .zero,
            size: CGSize(
                width: content.mapRect.width * camera.scale,
                height: content.mapRect.height * camera.scale
            )
        )

        let origin = camera.point(fromMap: content.mapRect.origin, viewportSize: viewportSize)
        layer.position = isPixelPerfect(content: content, camera: camera)
            ? snappedToPixelGrid(origin)
            : origin
    }

    private func isPixelPerfect(content: FloorPlanFrame, camera: MapCamera) -> Bool {
        guard content.cameraScale > 0, camera.isAxisAligned else { return false }
        return abs(camera.scale / content.cameraScale - 1) < 0.001
    }

    private func snappedToPixelGrid(_ point: CGPoint) -> CGPoint {
        guard contentsScale > 0 else { return point }
        return CGPoint(
            x: (point.x * contentsScale).rounded() / contentsScale,
            y: (point.y * contentsScale).rounded() / contentsScale
        )
    }
}
