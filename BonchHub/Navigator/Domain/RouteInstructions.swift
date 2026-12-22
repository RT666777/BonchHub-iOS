import Foundation

nonisolated enum RouteInstructions {
    static func instruction(for segment: RouteSegment, places: PlaceDirectory) -> String {
        let courtyard = segment.goesOutdoors ? " через внутренний двор" : ""
        switch segment.exit {
        case .stairs(_, let floor):
            return "Дойдите\(courtyard) до лестницы и \(verb(from: segment.floor, to: floor)) на \(floor.rawValue) этаж"
        case .elevator(let shaft, let floor):
            let number = shaft.drop { !$0.isNumber }
            let elevator = number.isEmpty ? "лифта" : "лифта №\(number)"
            return "Дойдите\(courtyard) до \(elevator) и \(verb(from: segment.floor, to: floor)) на \(floor.rawValue) этаж"
        case .arrival:
            guard let last = segment.nodes.last else { return "Вы на месте" }
            let title = places.place(last.id).map(MapPlaceFormatter.title(for:)) ?? MapPlaceFormatter.title(for: last)
            return "Дойдите\(courtyard) до «\(title)»"
        }
    }

    static func distance(of segment: RouteSegment) -> String? {
        guard segment.length > 20 else { return nil }
        return "≈ \(MapMetrics.displayMeters(fromUnits: segment.length)) м"
    }

    static func summary(of route: Route) -> String {
        "≈ \(route.minutes) мин · \(route.walkingMeters) м"
    }

    static func symbolName(for segment: RouteSegment) -> String {
        switch segment.exit {
        case .stairs: return "figure.stairs"
        case .elevator: return "arrow.up.arrow.down"
        case .arrival: return "flag.fill"
        }
    }

    private static func verb(from: Floor, to: Floor) -> String {
        to > from ? "поднимитесь" : "спуститесь"
    }
}
