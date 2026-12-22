import CoreGraphics
import Foundation

nonisolated struct PlaceCategory: Hashable, Sendable {
    let key: String
    let title: String
}

nonisolated struct PlaceLabel: Hashable, Sendable {
    let text: String
    let point: MapPoint
    let size: CGFloat
    let angle: CGFloat
}

nonisolated struct PlaceLogo: Hashable, Sendable {
    let lightResource: String
    let darkResource: String
    let scale: CGFloat
}

nonisolated struct PlaceContacts: Hashable, Sendable {
    var phone: String?
    var email: String?
    var website: URL?
    var telegram: String?

    var isEmpty: Bool { phone == nil && email == nil && website == nil && telegram == nil }
}

nonisolated struct PlacePerson: Hashable, Sendable {
    let name: String
    let position: String?
    let email: String?
    let phones: [String]
    let hours: String?
    let breakTime: String?
    let page: URL?
}

nonisolated struct PlaceInfo: Hashable, Sendable {
    var description: String?
    var aliases: [String] = []
    var hours = PlaceHours(intervals: [])
    var contacts = PlaceContacts()
    var people: [PlacePerson] = []

    var isEmpty: Bool {
        description == nil && hours.isEmpty && contacts.isEmpty && people.isEmpty
    }
}

nonisolated struct MapPlace: Identifiable, @unchecked Sendable {
    let node: MapNode
    let group: PlaceGroup
    let category: PlaceCategory?
    let name: String?
    let wing: Int?
    let outline: CGPath?
    let label: PlaceLabel?
    let logo: PlaceLogo?
    let info: PlaceInfo
    let amenity: Amenity?

    var id: MapNodeID { node.id }
    var floor: Floor { node.floor }
    var anchor: MapPoint { node.point }

    var bounds: CGRect {
        outline?.boundingBoxOfPath ?? CGRect(origin: anchor, size: .zero)
    }

    var center: MapPoint {
        guard outline != nil else { return anchor }
        let rect = bounds
        return MapPoint(x: rect.midX, y: rect.midY)
    }

    var roomNumber: String? {
        guard case .room(_, let number) = node.kind else { return nil }
        return number
    }
}

nonisolated extension MapPlace: Hashable {
    static func == (lhs: MapPlace, rhs: MapPlace) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
