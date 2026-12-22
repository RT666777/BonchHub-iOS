import Foundation

nonisolated enum MapPlaceFormatter {
    static func title(for place: MapPlace) -> String {
        if let name = place.name { return name }
        if let amenity = place.amenity { return amenity.kind.title }
        if case .room = place.node.kind, let number = roomNumberText(for: place) {
            return "Ауд. \(number)"
        }
        return title(for: place.node)
    }

    static func title(for node: MapNode) -> String {
        switch node.kind {
        case .room(let wing, let number):
            return "Ауд. \(roomNumberText(number: number, wing: wing))"
        case .restroom(let kind, _):
            return kind.title
        case .elevator(let shaft):
            let number = shaft.drop { !$0.isNumber }
            return number.isEmpty ? "Лифт" : "Лифт №\(number)"
        case .stairs:
            return "Лестница"
        case .entrance:
            return "Главный вход"
        case .poi:
            return "Помещение"
        case .amenity:
            return "Точка на карте"
        case .waypoint:
            return "Точка на карте"
        }
    }

    static func roomNumberText(for place: MapPlace) -> String? {
        guard case .room(let wing, let number) = place.node.kind else { return nil }
        return place.label?.text ?? roomNumberText(number: number, wing: wing)
    }

    private static func roomNumberText(number: String, wing: Int?) -> String {
        wing.map { "\(number)/\($0)" } ?? number
    }

    static func subtitle(for place: MapPlace) -> String? {
        switch place.node.kind {
        case .restroom, .elevator, .stairs, .entrance, .waypoint:
            return nil
        case .amenity:
            return place.name == nil ? nil : place.amenity?.kind.title
        case .room, .poi:
            break
        }
        let title = title(for: place)
        if let category = place.category, !genericCategoryTitles.contains(category.title),
           category.title.caseInsensitiveCompare(title) != .orderedSame {
            return category.title
        }
        if place.group != .other, place.group.title.caseInsensitiveCompare(title) != .orderedSame {
            return place.group.title
        }
        return nil
    }

    static func location(for place: MapPlace) -> String {
        var parts: [String] = []
        if place.amenity != nil { return place.floor.title }
        if place.name != nil, let number = roomNumberText(for: place) {
            parts.append("Ауд. \(number)")
        }
        parts.append(place.floor.title)
        if let wing = place.wing, place.roomNumber == nil {
            parts.append("корпус \(wing)")
        }
        return parts.joined(separator: " · ")
    }

    static func location(for node: MapNode) -> String {
        var parts = [node.floor.title]
        switch node.kind {
        case .room(let wing?, _): parts.append("корпус \(wing)")
        case .restroom(_, let wing?): parts.append("корпус \(wing)")
        default: break
        }
        return parts.joined(separator: " · ")
    }

    private static let genericCategoryTitles: Set<String> = ["Помещение", "Лестница / Лифт", "Туалет"]
}

nonisolated extension RestroomKind {
    var title: String {
        switch self {
        case .any: return "Туалет"
        case .man: return "Мужской туалет"
        case .woman: return "Женский туалет"
        case .inv: return "Туалет для маломобильных"
        }
    }
}
