import CoreGraphics
import Foundation

nonisolated struct NavigatorOverlayDTO: Codable, Sendable {
    struct Kind: Codable, Sendable {
        let key: String
        let title: String
        let pluralTitle: String?
        let symbol: String
        let color: String?
        let group: String?
        let keywords: [String]?
        let featured: Bool?
        let sort: Int?
    }

    struct Point: Codable, Sendable {
        let id: Int
        let kind: String
        let floor: Int
        let x: CGFloat
        let y: CGFloat
        let title: String?
        let description: String?
        let status: String?
        let statusNote: String?
        let anchor: String?
        let hours: [WireHours]?
    }

    struct Place: Codable, Sendable {
        let id: String
        let name: String?
        let group: String?
        let description: String?
        let aliases: [String]?
        let hours: [WireHours]?
        let contacts: WireContacts?
        let hidden: Bool?
    }

    let version: Int
    let campus: String?
    let revision: Int
    let updatedAt: Double?
    let kinds: [Kind]
    let points: [Point]
    let places: [Place]
}

nonisolated struct WireHours: Codable, Sendable {
    let kind: String
    let from: String
    let to: String
    let weekdays: [Int]?
}

nonisolated struct WireContacts: Codable, Sendable {
    let phone: String?
    let email: String?
    let website: String?
    let telegram: String?
}

nonisolated enum PlaceInfoWire {
    static func hours(_ wire: [WireHours]?) -> PlaceHours {
        PlaceHours(intervals: (wire ?? []).compactMap { entry in
            guard let kind = PlaceHours.Interval.Kind(rawValue: entry.kind),
                  let start = PlaceHours.Interval.minutes(from: entry.from),
                  let end = PlaceHours.Interval.minutes(from: entry.to), end > start else { return nil }
            return PlaceHours.Interval(kind: kind, start: start, end: end, weekdays: entry.weekdays.map(Set.init))
        })
    }

    static func contacts(_ wire: WireContacts?) -> PlaceContacts {
        PlaceContacts(
            phone: wire?.phone,
            email: wire?.email,
            website: wire?.website.flatMap(URL.init(string:)),
            telegram: wire?.telegram
        )
    }
}

nonisolated enum NavigatorOverlayWire {
    static let supportedVersion = 1

    enum Failure: LocalizedError {
        case unsupportedVersion(Int)

        var errorDescription: String? {
            switch self {
            case .unsupportedVersion(let version):
                return "Оверлей навигатора в формате v\(version), а приложение понимает v\(NavigatorOverlayWire.supportedVersion)."
            }
        }
    }

    static func decode(_ data: Data) throws -> (overlay: NavigatorOverlay, document: NavigatorOverlayDTO) {
        let document = try JSONDecoder().decode(NavigatorOverlayDTO.self, from: data)
        return (try overlay(from: document), document)
    }

    static func overlay(from document: NavigatorOverlayDTO) throws -> NavigatorOverlay {
        guard document.version == supportedVersion else {
            throw Failure.unsupportedVersion(document.version)
        }

        let kinds = document.kinds.map(kind(from:))
        let kindsByKey = Dictionary(kinds.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })

        let amenities = document.points.compactMap { point -> Amenity? in
            guard let kind = kindsByKey[point.kind], let floor = Floor(rawValue: point.floor) else { return nil }
            return Amenity(
                id: point.id,
                kind: kind,
                floor: floor,
                point: MapPoint(x: point.x, y: point.y),
                title: point.title,
                details: point.description,
                status: point.status.flatMap(AmenityStatus.init(rawValue:)) ?? .ok,
                statusNote: point.statusNote,
                anchor: point.anchor.map(MapNodeID.init),
                hours: PlaceInfoWire.hours(point.hours)
            )
        }

        let overrides = document.places.reduce(into: [MapNodeID: PlaceOverride]()) { result, place in
            let id = MapNodeID(place.id)
            result[id] = PlaceOverride(
                placeID: id,
                name: place.name,
                group: place.group.flatMap(PlaceGroup.init(rawValue:)),
                details: place.description,
                aliases: place.aliases,
                hours: place.hours.map(PlaceInfoWire.hours),
                contacts: place.contacts.map(PlaceInfoWire.contacts),
                isHidden: place.hidden ?? false
            )
        }

        return NavigatorOverlay(
            revision: document.revision,
            kinds: kinds,
            amenities: amenities,
            overrides: overrides
        )
    }

    private static func kind(from wire: NavigatorOverlayDTO.Kind) -> AmenityKind {
        AmenityKind(
            key: wire.key,
            title: wire.title,
            pluralTitle: wire.pluralTitle ?? wire.title,
            symbolName: wire.symbol,
            color: color(from: wire.color) ?? 0x94A3B8,
            group: wire.group.flatMap(PlaceGroup.init(rawValue:)) ?? .other,
            keywords: wire.keywords ?? [],
            isFeatured: wire.featured ?? false,
            sort: wire.sort ?? 100
        )
    }

    private static func color(from text: String?) -> UInt32? {
        guard var text else { return nil }
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6 else { return nil }
        return UInt32(text, radix: 16)
    }
}
