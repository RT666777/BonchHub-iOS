import CoreGraphics
import ImageIO
import UIKit

nonisolated struct FloorPlanShape {
    let path: CGPath
    let fill: UIColor?
    let stroke: UIColor?
    let strokeWidth: CGFloat
    let usesEvenOddFill: Bool
}

nonisolated struct FloorPlanRoom {
    let id: MapNodeID
    let outline: CGPath?
    let label: PlaceLabel?
    let logo: FloorPlanLogo?
}

nonisolated struct FloorPlanLogo {
    let light: CGImage
    let dark: CGImage
    let center: MapPoint
    let height: CGFloat
}

nonisolated struct FloorPlan {
    let floor: Floor
    let size: CGSize
    let contentBounds: CGRect
    let shapes: [FloorPlanShape]
    let rooms: [FloorPlanRoom]

    func resolved(for traitCollection: UITraitCollection) -> ResolvedFloorPlan {
        let isDark = traitCollection.userInterfaceStyle == .dark

        return ResolvedFloorPlan(
            floor: floor,
            labelColor: FloorPlanPalette.roomLabel.resolvedColor(with: traitCollection).cgColor,
            labelAngles: Set(rooms.compactMap { $0.label.map { PlanLabelOrientation.degrees($0.angle) } }),
            shapes: shapes.map { shape in
                ResolvedFloorPlan.Shape(
                    path: shape.path,
                    boundingBox: shape.path.boundingBoxOfPath,
                    fill: shape.fill?.resolvedColor(with: traitCollection).cgColor,
                    stroke: shape.stroke?.resolvedColor(with: traitCollection).cgColor,
                    strokeWidth: shape.strokeWidth,
                    usesEvenOddFill: shape.usesEvenOddFill
                )
            },
            rooms: rooms.map { room in
                ResolvedFloorPlan.Room(
                    boundingBox: room.outline?.boundingBoxOfPath
                        ?? room.label.map { CGRect(origin: $0.point, size: .zero) } ?? .null,
                    label: room.label,
                    logo: room.logo.map { .init(image: isDark ? $0.dark : $0.light, center: $0.center, height: $0.height) }
                )
            }
        )
    }
}

nonisolated enum FloorPlanLoader {
    static func load(
        _ floor: Floor,
        of campus: Campus,
        places: [MapPlace],
        contentBounds: CGRect,
        bundle: Bundle = .main
    ) throws -> FloorPlan {
        let resource = campus.planResource(for: floor)
        guard let url = bundle.url(forResource: resource, withExtension: "json") else {
            throw MapDataError.resourceMissing(resource)
        }
        let dto = try JSONDecoder().decode(PlanDTO.self, from: Data(contentsOf: url))

        let shapes = try dto.groups.map { group in
            FloorPlanShape(
                path: try SVGPathParser.path(from: group.d),
                fill: group.fill.flatMap(FloorPlanPalette.color(hex:)),
                stroke: group.stroke.flatMap(FloorPlanPalette.color(hex:)),
                strokeWidth: group.strokeWidth,
                usesEvenOddFill: group.evenOdd ?? false
            )
        }

        let rooms = places
            .filter { $0.outline != nil || $0.logo != nil }
            .map { place in
                FloorPlanRoom(
                    id: place.id,
                    outline: place.outline,
                    label: place.label,
                    logo: place.logo.flatMap { logo in
                        guard let light = image(named: logo.lightResource, bundle: bundle),
                              let dark = image(named: logo.darkResource, bundle: bundle) else { return nil }
                        return FloorPlanLogo(
                            light: light,
                            dark: dark,
                            center: place.label?.point ?? place.center,
                            height: (place.label?.size ?? defaultLabelSize) * logo.scale
                        )
                    }
                )
            }

        return FloorPlan(
            floor: floor,
            size: CGSize(width: dto.viewport.width, height: dto.viewport.height),
            contentBounds: contentBounds,
            shapes: shapes,
            rooms: rooms
        )
    }

    private static let defaultLabelSize: CGFloat = 15.4

    private static func image(named name: String, bundle: Bundle) -> CGImage? {
        guard let url = bundle.url(forResource: name, withExtension: "webp"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

nonisolated private struct PlanDTO: Decodable {
    struct Viewport: Decodable {
        let width: CGFloat
        let height: CGFloat
    }

    struct Group: Decodable {
        let fill: String?
        let stroke: String?
        let strokeWidth: CGFloat
        let evenOdd: Bool?
        let d: String
    }

    let viewport: Viewport
    let groups: [Group]
}

nonisolated enum FloorPlanPalette {
    static let background = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(mapRGB: 0x121418)
            : UIColor(mapRGB: 0xE9EDF1)
    }

    static let roomLabel = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(mapRGB: 0xB8BDC4) : UIColor(mapRGB: 0x4A4F57)
    }

    private static let darkCounterparts: [UInt32: UInt32] = [
        0xFFFFFF: 0x1C1F24,
        0xF4F4F4: 0x262A31,
        0xF2F2F2: 0x262A31,
        0xF1F2F2: 0x262A31,
        0xF9FCF7: 0x1A1D21,
        0xDEEDD8: 0x1D2A21,
        0xE8F3F8: 0x1B2A33,
        0xFFE0AF: 0x3A2E1C,
        0x4D4D4D: 0x8E949C,
        0x000000: 0xC9CDD3,
        0x333333: 0xC9CDD3
    ]

    static func color(hex: String) -> UIColor? {
        var text = hex
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        let light = UIColor(mapRGB: value)
        let dark = darkCounterparts[value].map(UIColor.init(mapRGB:)) ?? light.invertedLightness
        return UIColor { traits in traits.userInterfaceStyle == .dark ? dark : light }
    }
}

nonisolated extension UIColor {
    convenience init(mapRGB value: UInt32) {
        self.init(
            red: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }

    fileprivate var invertedLightness: UIColor {
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        guard getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else {
            return self
        }
        return UIColor(
            hue: hue,
            saturation: saturation * 0.75,
            brightness: 0.10 + (1 - brightness) * 0.72,
            alpha: alpha
        )
    }
}
