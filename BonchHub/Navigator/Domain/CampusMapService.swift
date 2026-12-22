import Foundation

nonisolated struct NearbyPlace: Hashable, Sendable {
    let place: MapPlace
    let meters: Int
    let isOnSameFloor: Bool
}

@MainActor
final class CampusMapService {
    let map: BuildingMap
    let places: PlaceDirectory
    let searchIndex: MapSearchIndex
    let planner: RoutePlanning
    private let finder: RouteFinder

    private var plans: [Floor: FloorPlan] = [:]

    init(content: CampusContent) {
        self.map = content.map
        self.places = content.places
        self.searchIndex = content.searchIndex
        self.planner = BuildingRoutePlanner(map: content.map)
        self.finder = RouteFinder(map: content.map)
    }

    func plan(for floor: Floor) throws -> FloorPlan {
        if let cached = plans[floor] { return cached }
        let plan = try FloorPlanLoader.load(
            floor,
            of: map.campus,
            places: places.places(on: floor),
            contentBounds: map.contentBounds
        )
        plans[floor] = plan
        return plan
    }

    func walkableNode(at point: MapPoint, on floor: Floor) -> MapNode? {
        map.nearestWalkableNode(to: point, on: floor)
    }

    func nearby(_ place: MapPlace) -> [NearbyPlace] {
        var groups: [(PlaceGroup, (MapNode) -> Bool)] = [
            (.restroom, { if case .restroom = $0.kind { return true } else { return false } }),
            (.food, { [places] node in places.place(node.id)?.group == .food })
        ]
        switch place.node.kind {
        case .elevator, .stairs: break
        default: groups.append((.transit, { if case .elevator = $0.kind { return true } else { return false } }))
        }

        return groups.compactMap { group, matches in
            guard place.group != group,
                  let found = finder.nearest(from: place.id, maximumCost: 6_000, where: matches),
                  let target = places.place(found.node.id) else { return nil }
            return NearbyPlace(
                place: target,
                meters: MapMetrics.displayMeters(fromUnits: found.cost),
                isOnSameFloor: target.floor == place.floor
            )
        }
    }

    func walkingCost(from origin: MapNode, to place: MapPlace) -> Double? {
        planner.planRoute(from: origin, to: place.node, options: RouteOptions()).route?.cost
    }
}
