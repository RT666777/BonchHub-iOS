import UIKit

final class AmenityRenderer: CanvasRenderer {
    struct Marker {
        let place: MapPlace
        let tint: UIColor
        let symbolName: String
        let isAvailable: Bool

        init(place: MapPlace) {
            self.place = place
            self.tint = PlaceStyle.tint(for: place)
            self.symbolName = PlaceStyle.symbolName(for: place)
            self.isAvailable = place.amenity?.status.isAvailable ?? true
        }
    }

    static let fadeInScale: CGFloat = 0.5
    static let fullyVisibleScale: CGFloat = 0.72

    var visibleFloor: Floor = .first

    var markers: [Marker] = [] {
        didSet { markersByFloor = Dictionary(grouping: markers, by: \.place.floor) }
    }

    var suppressedIDs: Set<MapNodeID> = []

    private var markersByFloor: [Floor: [Marker]] = [:]
    private var symbolCache: [String: UIImage] = [:]

    private static let markerRadius: CGFloat = 11

    var hasContent: Bool {
        !(markersByFloor[visibleFloor] ?? []).isEmpty
    }

    func hasContent(at camera: MapCamera) -> Bool {
        hasContent && camera.scale > Self.fadeInScale
    }

    func draw(in context: CanvasRenderContext) {
        let alpha = opacity(at: context.camera.scale)
        guard alpha > 0.01 else { return }

        let visible = CGRect(origin: .zero, size: context.viewportSize)
        for marker in markersByFloor[visibleFloor] ?? [] where !suppressedIDs.contains(marker.place.id) {
            draw(marker, alpha: alpha, viewport: visible, in: context)
        }
    }

    private func opacity(at scale: CGFloat) -> CGFloat {
        let span = Self.fullyVisibleScale - Self.fadeInScale
        guard span > 0 else { return scale >= Self.fullyVisibleScale ? 1 : 0 }
        return min(max((scale - Self.fadeInScale) / span, 0), 1)
    }

    private func draw(_ marker: Marker, alpha: CGFloat, viewport: CGRect, in context: CanvasRenderContext) {
        let center = context.viewPoint(for: marker.place.anchor)
        let radius = Self.markerRadius
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        guard rect.insetBy(dx: -4, dy: -4).intersects(viewport) else { return }

        let cgContext = context.cgContext
        let tint = (marker.isAvailable ? marker.tint : UIColor.systemGray)
            .resolvedColor(with: context.traitCollection)

        cgContext.saveGState()
        cgContext.setAlpha(alpha)
        cgContext.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: UIColor.black.withAlphaComponent(0.2).cgColor)
        cgContext.setFillColor(tint.cgColor)
        cgContext.fillEllipse(in: rect)
        cgContext.restoreGState()

        cgContext.saveGState()
        cgContext.setAlpha(alpha)
        cgContext.setStrokeColor(UIColor.white.withAlphaComponent(0.9).cgColor)
        cgContext.setLineWidth(1.5)
        cgContext.strokeEllipse(in: rect.insetBy(dx: 0.75, dy: 0.75))

        if let image = symbol(marker.symbolName) {
            let size = image.size
            UIGraphicsPushContext(cgContext)
            image.draw(
                in: CGRect(
                    x: center.x - size.width / 2,
                    y: center.y - size.height / 2,
                    width: size.width,
                    height: size.height
                )
            )
            UIGraphicsPopContext()
        }
        cgContext.restoreGState()
    }

    private func symbol(_ name: String) -> UIImage? {
        if let cached = symbolCache[name] { return cached }
        let configuration = UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        let image = PlaceStyle.symbol(name, configuration: configuration)?
            .withTintColor(.white, renderingMode: .alwaysOriginal)
        symbolCache[name] = image
        return image
    }
}
