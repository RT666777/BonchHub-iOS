import Foundation

nonisolated struct PlaceOverride: Hashable, Sendable {
    let placeID: MapNodeID
    let name: String?
    let group: PlaceGroup?
    let details: String?
    let aliases: [String]?
    let hours: PlaceHours?
    let contacts: PlaceContacts?
    let isHidden: Bool
}

nonisolated struct NavigatorOverlay: Hashable, Sendable {
    let revision: Int
    let kinds: [AmenityKind]
    let amenities: [Amenity]
    let overrides: [MapNodeID: PlaceOverride]

    static let empty = NavigatorOverlay(revision: 0, kinds: [], amenities: [], overrides: [:])

    var isEmpty: Bool { amenities.isEmpty && overrides.isEmpty }

    var featuredKinds: [AmenityKind] {
        kinds.filter(\.isFeatured).sorted { ($0.sort, $0.key) < ($1.sort, $1.key) }
    }
}
