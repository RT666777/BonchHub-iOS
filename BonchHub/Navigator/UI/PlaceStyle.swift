import UIKit

nonisolated enum PlaceStyle {
    static func ink(forColor color: UInt32) -> UIColor {
        let light = OKLCH(rgb: color).with(lightness: 0.56, maximumChroma: 0.14).color
        let dark = OKLCH(rgb: color).with(lightness: 0.74, maximumChroma: 0.13).color
        return UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }

    static func tint(for place: MapPlace) -> UIColor {
        if let amenity = place.amenity { return tint(for: amenity.kind) }
        return place.group.tint
    }

    static func tint(for kind: AmenityKind) -> UIColor { ink(forColor: kind.color) }

    static func symbolName(for place: MapPlace) -> String {
        if let amenity = place.amenity { return amenity.kind.symbolName }
        switch place.node.kind {
        case .restroom(let kind, _):
            switch kind {
            case .man: return "figure.stand"
            case .woman: return "figure.stand.dress"
            case .inv: return "figure.roll"
            case .any: return "toilet.fill"
            }
        case .elevator: return "arrow.up.arrow.down"
        case .stairs: return "stairs"
        case .entrance: return "door.left.hand.open"
        case .room, .poi, .waypoint, .amenity: return place.group.symbolName
        }
    }

    static func symbol(_ name: String, configuration: UIImage.SymbolConfiguration? = nil) -> UIImage? {
        UIImage(systemName: name, withConfiguration: configuration)
            ?? UIImage(systemName: "mappin", withConfiguration: configuration)
    }
}

nonisolated extension PlaceGroup {
    var symbolName: String {
        switch self {
        case .food: return "fork.knife"
        case .restroom: return "toilet.fill"
        case .coworking: return "laptopcomputer"
        case .library: return "books.vertical.fill"
        case .classroom: return "studentdesk"
        case .transit: return "arrow.up.arrow.down"
        case .sport: return "figure.run"
        case .student: return "person.3.fill"
        case .studentOffice: return "person.text.rectangle.fill"
        case .lab: return "flask.fill"
        case .museum: return "building.columns.fill"
        case .department: return "graduationcap.fill"
        case .deanery: return "building.2.fill"
        case .administration: return "briefcase.fill"
        case .entrance: return "door.left.hand.open"
        case .other: return "door.left.hand.closed"
        }
    }

    var tint: UIColor {
        switch self {
        case .food: return .systemOrange
        case .restroom: return .systemTeal
        case .coworking: return .systemBlue
        case .library: return .systemBrown
        case .classroom: return .systemYellow
        case .transit: return .systemIndigo
        case .sport: return .systemRed
        case .student: return .systemPink
        case .studentOffice: return .systemCyan
        case .lab: return .systemPurple
        case .museum: return .systemBrown
        case .department: return .systemPurple
        case .deanery: return .systemGreen
        case .administration: return .systemGray
        case .entrance: return .systemMint
        case .other: return .systemGray
        }
    }
}

nonisolated private struct OKLCH {
    var lightness: Double
    var chroma: Double
    var hue: Double

    init(rgb value: UInt32) {
        func linear(_ component: UInt32) -> Double {
            let c = Double(component & 0xFF) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let r = linear(value >> 16), g = linear(value >> 8), b = linear(value)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let okL = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let okA = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let okB = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        lightness = okL
        chroma = (okA * okA + okB * okB).squareRoot()
        hue = atan2(okB, okA)
    }

    func with(lightness: Double, maximumChroma: Double) -> OKLCH {
        var copy = self
        copy.lightness = lightness
        copy.chroma = min(chroma, maximumChroma)
        return copy
    }

    var color: UIColor {
        let a = chroma * cos(hue), b = chroma * sin(hue)
        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
        func encode(_ c: Double) -> CGFloat {
            let clamped = min(max(c, 0), 1)
            return CGFloat(clamped <= 0.0031308 ? 12.92 * clamped : 1.055 * pow(clamped, 1 / 2.4) - 0.055)
        }
        return UIColor(
            red: encode(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
            green: encode(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
            blue: encode(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s),
            alpha: 1
        )
    }
}
