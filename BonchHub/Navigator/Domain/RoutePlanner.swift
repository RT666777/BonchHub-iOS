import Foundation

nonisolated enum RoutePlanningResult: Sendable {
    case route(Route)
    case unavailable(reason: String)

    var route: Route? {
        if case .route(let route) = self { return route }
        return nil
    }
}

protocol RoutePlanning: Sendable {
    func planRoute(from origin: MapNode, to destination: MapNode, options: RouteOptions) -> RoutePlanningResult
}

nonisolated struct BuildingRoutePlanner: RoutePlanning {
    private let finder: RouteFinder

    init(map: BuildingMap) {
        finder = RouteFinder(map: map)
    }

    func planRoute(from origin: MapNode, to destination: MapNode, options: RouteOptions) -> RoutePlanningResult {
        switch finder.route(from: origin.id, to: destination.id, options: options) {
        case .success(let route):
            return .route(route)

        case .failure(.sameNode):
            return .unavailable(reason: "Начало и конец маршрута совпадают.")

        case .failure(.unknownEndpoint):
            return .unavailable(
                reason: "Не удалось найти точку на схеме. Попробуйте выбрать её заново."
            )

        case .failure(.unreachable):
            var limits: [String] = []
            switch options.mode {
            case .optimal: break
            case .stairs: limits.append("только по лестницам")
            case .elevator: limits.append("только на лифте")
            }
            if options.avoidsOutdoor { limits.append("не выходя во двор") }
            let suffix = limits.isEmpty ? "" : " " + limits.joined(separator: " и ")
            return .unavailable(reason: "Сюда не добраться\(suffix). Попробуйте другой режим маршрута.")
        }
    }
}
