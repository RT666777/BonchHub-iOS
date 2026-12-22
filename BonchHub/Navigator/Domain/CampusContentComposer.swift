import CoreGraphics
import Foundation

nonisolated enum CampusContentComposer {
    static let maximumAnchorDistance: CGFloat = 160

    static func compose(
        map: BuildingMap,
        places: PlaceDirectory,
        overlay: NavigatorOverlay
    ) -> CampusContent {
        let overridden = apply(overlay.overrides, to: places)

        var attachments: [BuildingMap.Attachment] = []
        var amenityPlaces: [MapPlace] = []
        attachments.reserveCapacity(overlay.amenities.count)

        for amenity in overlay.amenities {
            guard case .attached(let anchor) = placement(
                of: amenity.point,
                on: amenity.floor,
                anchorHint: amenity.anchor,
                in: map
            ) else { continue }

            let node = MapNode(
                id: amenity.nodeID,
                floor: amenity.floor,
                point: amenity.point,
                kind: .amenity(kind: amenity.kind.key)
            )
            attachments.append(BuildingMap.Attachment(node: node, anchor: anchor.id))
            amenityPlaces.append(place(for: amenity, node: node))
        }

        let composedMap = map.adding(attachments)
        let placed = amenityPlaces.filter { composedMap.index(of: $0.id) != nil }
        let directory = PlaceDirectory(places: overridden + placed)

        return CampusContent(
            map: composedMap,
            places: directory,
            searchIndex: MapSearchIndex(directory: directory),
            overlayRevision: overlay.revision
        )
    }

    static func placement(
        of point: MapPoint,
        on floor: Floor,
        anchorHint: MapNodeID?,
        in map: BuildingMap
    ) -> AmenityPlacement {
        guard map.floors.contains(floor) else { return .unknownFloor }
        guard map.planBounds.contains(point) else { return .outsidePlan }

        if let anchorHint,
           let node = map.node(with: anchorHint),
           node.floor == floor,
           hypot(node.point.x - point.x, node.point.y - point.y) <= maximumAnchorDistance {
            return .attached(node)
        }
        guard let nearest = map.nearestWalkableNode(to: point, on: floor, maximumDistance: maximumAnchorDistance) else {
            return .noCorridorNearby
        }
        return .attached(nearest)
    }

    private static func place(for amenity: Amenity, node: MapNode) -> MapPlace {
        MapPlace(
            node: node,
            group: amenity.kind.group,
            category: nil,
            name: amenity.title,
            wing: nil,
            outline: nil,
            label: nil,
            logo: nil,
            info: PlaceInfo(
                description: amenity.details,
                aliases: [],
                hours: amenity.hours,
                contacts: PlaceContacts(),
                people: []
            ),
            amenity: amenity
        )
    }

    private static func apply(
        _ overrides: [MapNodeID: PlaceOverride],
        to places: PlaceDirectory
    ) -> [MapPlace] {
        guard !overrides.isEmpty else { return places.places }
        return places.places.compactMap { place in
            guard let override = overrides[place.id] else { return place }
            guard !override.isHidden else { return nil }
            return apply(override, to: place)
        }
    }

    private static func apply(_ override: PlaceOverride, to place: MapPlace) -> MapPlace {
        var info = place.info
        if let details = override.details { info.description = details.isEmpty ? nil : details }
        if let aliases = override.aliases { info.aliases = aliases }
        if let hours = override.hours { info.hours = hours }
        if let contacts = override.contacts { info.contacts = contacts }

        return MapPlace(
            node: place.node,
            group: override.group ?? place.group,
            category: place.category,
            name: override.name.map { $0.isEmpty ? nil : $0 } ?? place.name,
            wing: place.wing,
            outline: place.outline,
            label: place.label,
            logo: place.logo,
            info: info,
            amenity: nil
        )
    }
}

nonisolated enum AmenityPlacement: Equatable, Sendable {
    case attached(MapNode)
    case unknownFloor
    case outsidePlan
    case noCorridorNearby

    var anchor: MapNode? {
        if case .attached(let node) = self { return node }
        return nil
    }
}

nonisolated extension BuildingMap {
    var planBounds: CGRect {
        CGRect(origin: .zero, size: planSize)
    }
}
