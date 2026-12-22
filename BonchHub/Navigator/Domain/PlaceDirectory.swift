import CoreGraphics
import Foundation

nonisolated struct PlaceDirectory: @unchecked Sendable {
    let places: [MapPlace]
    let amenityKinds: [AmenityKind]
    private let indexByID: [MapNodeID: Int]
    private let placesByFloor: [Floor: [MapPlace]]

    init(places: [MapPlace]) {
        self.places = places
        indexByID = Dictionary(uniqueKeysWithValues: places.enumerated().map { ($0.element.id, $0.offset) })
        placesByFloor = Dictionary(grouping: places, by: \.floor)

        var kindsByKey: [String: AmenityKind] = [:]
        for place in places {
            guard let kind = place.amenity?.kind else { continue }
            kindsByKey[kind.key] = kind
        }
        amenityKinds = kindsByKey.values.sorted { ($0.sort, $0.key) < ($1.sort, $1.key) }
    }

    func place(_ id: MapNodeID) -> MapPlace? {
        indexByID[id].map { places[$0] }
    }

    func places(on floor: Floor) -> [MapPlace] {
        placesByFloor[floor] ?? []
    }

    func places(in groups: Set<PlaceGroup>) -> [MapPlace] {
        places.filter { groups.contains($0.group) }
    }

    func hitTest(at point: MapPoint, on floor: Floor, tolerance: CGFloat) -> MapPlace? {
        let candidates = places(on: floor)

        func nearestWithoutOutline(within limit: CGFloat) -> MapPlace? {
            var nearest: (place: MapPlace, distance: CGFloat)?
            for place in candidates where place.outline == nil {
                let distance = hypot(place.anchor.x - point.x, place.anchor.y - point.y)
                if distance <= limit, distance < (nearest?.distance ?? .greatestFiniteMagnitude) {
                    nearest = (place, distance)
                }
            }
            return nearest?.place
        }

        if let direct = nearestWithoutOutline(within: tolerance * Self.directHitFraction) { return direct }

        var best: (place: MapPlace, area: CGFloat)?
        for place in candidates {
            guard let outline = place.outline else { continue }
            let rect = outline.boundingBoxOfPath
            guard rect.contains(point), outline.contains(point) else { continue }
            let area = rect.width * rect.height
            if area < (best?.area ?? .greatestFiniteMagnitude) { best = (place, area) }
        }
        if let best { return best.place }

        return nearestWithoutOutline(within: tolerance)
    }

    private static let directHitFraction: CGFloat = 0.55

    func landmark(for place: MapPlace) -> MapPlace? {
        let limit: CGFloat = 220
        var nearest: (place: MapPlace, distance: CGFloat)?
        for candidate in places(on: place.floor) where candidate.id != place.id {
            guard candidate.roomNumber != nil else { continue }
            let distance = hypot(candidate.anchor.x - place.anchor.x, candidate.anchor.y - place.anchor.y)
            guard distance <= limit, distance < (nearest?.distance ?? .greatestFiniteMagnitude) else { continue }
            nearest = (candidate, distance)
        }
        return nearest?.place
    }

    var popular: [MapPlace] {
        let order: [(group: PlaceGroup, limit: Int)] = [
            (.food, 3), (.coworking, 2), (.library, 2), (.studentOffice, 2),
            (.student, 2), (.deanery, 2), (.sport, 1), (.museum, 1)
        ]
        var result: [MapPlace] = []
        for (group, limit) in order {
            var seenNames: Set<String> = []
            let picked = places
                .filter { $0.group == group && $0.name != nil }
                .sorted { ($0.floor, $0.id.rawValue) < ($1.floor, $1.id.rawValue) }
                .filter { seenNames.insert($0.name ?? "").inserted }
                .prefix(limit)
            result.append(contentsOf: picked)
        }
        return result
    }
}
