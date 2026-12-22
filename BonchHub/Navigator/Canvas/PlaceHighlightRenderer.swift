import UIKit

final class PlaceHighlightRenderer: CanvasRenderer {
    struct Marker {
        let place: MapPlace
        let tint: UIColor
        let symbolName: String
    }

    var visibleFloor: Floor = .first

    var selectedPlace: MapPlace?

    var markers: [Marker] = [] {
        didSet { symbolCache.removeAll(keepingCapacity: true) }
    }

    private var symbolCache: [String: UIImage] = [:]

    private static let markerRadius: CGFloat = 13

    var hasContent: Bool {
        (selectedPlace?.floor == visibleFloor) || markers.contains { $0.place.floor == visibleFloor }
    }

    func draw(in context: CanvasRenderContext) {
        let cgContext = context.cgContext

        for marker in markers where marker.place.floor == visibleFloor && marker.place.id != selectedPlace?.id {
            drawMarker(marker, in: context)
        }

        guard let selected = selectedPlace, selected.floor == visibleFloor else { return }
        let accent = UIColor.tintColor.resolvedColor(with: context.traitCollection)

        if let outline = selected.outline {
            var transform = context.mapToView
            guard let path = outline.copy(using: &transform) else { return }
            cgContext.saveGState()
            cgContext.addPath(path)
            cgContext.setFillColor(accent.withAlphaComponent(0.2).cgColor)
            cgContext.fillPath()
            cgContext.addPath(path)
            cgContext.setStrokeColor(accent.cgColor)
            cgContext.setLineWidth(2.5)
            cgContext.setLineJoin(.round)
            cgContext.strokePath()
            cgContext.restoreGState()
        }
    }

    private func drawMarker(_ marker: Marker, in context: CanvasRenderContext) {
        let center = context.viewPoint(for: marker.place.center)
        let radius = Self.markerRadius
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        guard rect.insetBy(dx: -4, dy: -4).intersects(CGRect(origin: .zero, size: context.viewportSize)) else { return }

        let cgContext = context.cgContext
        let tint = marker.tint.resolvedColor(with: context.traitCollection)
        cgContext.saveGState()
        cgContext.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: UIColor.black.withAlphaComponent(0.25).cgColor)
        cgContext.setFillColor(tint.cgColor)
        cgContext.fillEllipse(in: rect)
        cgContext.restoreGState()

        cgContext.setStrokeColor(UIColor.white.withAlphaComponent(0.9).cgColor)
        cgContext.setLineWidth(1.5)
        cgContext.strokeEllipse(in: rect.insetBy(dx: 0.75, dy: 0.75))

        guard let image = symbol(marker.symbolName) else { return }
        let size = image.size
        UIGraphicsPushContext(cgContext)
        image.draw(in: CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height))
        UIGraphicsPopContext()
    }

    private func symbol(_ name: String) -> UIImage? {
        if let cached = symbolCache[name] { return cached }
        let configuration = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        let image = PlaceStyle.symbol(name, configuration: configuration)?
            .withTintColor(.white, renderingMode: .alwaysOriginal)
        symbolCache[name] = image
        return image
    }
}
