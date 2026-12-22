import UIKit

struct CanvasRenderContext {
    let cgContext: CGContext
    let camera: MapCamera
    let viewportSize: CGSize
    let dirtyRect: CGRect
    let traitCollection: UITraitCollection

    var visibleMapRect: CGRect {
        camera.visibleMapRect(viewportSize: viewportSize)
    }

    func viewPoint(for mapPoint: MapPoint) -> CGPoint {
        camera.point(fromMap: mapPoint, viewportSize: viewportSize)
    }

    var mapToView: CGAffineTransform {
        let origin = viewPoint(for: .zero)
        let rotation = camera.rotationTransform
        let scale = camera.scale
        return CGAffineTransform(
            a: rotation.a * scale,
            b: rotation.b * scale,
            c: rotation.c * scale,
            d: rotation.d * scale,
            tx: origin.x,
            ty: origin.y
        )
    }
}

protocol CanvasRenderer: AnyObject {
    func draw(in context: CanvasRenderContext)

    var hasContent: Bool { get }

    func hasContent(at camera: MapCamera) -> Bool
}

extension CanvasRenderer {
    var hasContent: Bool { true }

    func hasContent(at camera: MapCamera) -> Bool { hasContent }
}
