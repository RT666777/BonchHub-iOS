import Foundation

nonisolated struct AmenityKind: Hashable, Sendable {
    let key: String
    let title: String
    let pluralTitle: String
    let symbolName: String
    let color: UInt32
    let group: PlaceGroup
    let keywords: [String]
    let isFeatured: Bool
    let sort: Int
}

nonisolated enum AmenityStatus: String, Hashable, Sendable {
    case ok
    case outOfOrder
    case closed

    var title: String? {
        switch self {
        case .ok: return nil
        case .outOfOrder: return "Не работает"
        case .closed: return "Закрыто"
        }
    }

    var isAvailable: Bool { self == .ok }
}

nonisolated struct Amenity: Hashable, Sendable {
    let id: Int
    let kind: AmenityKind
    let floor: Floor
    let point: MapPoint
    let title: String?
    let details: String?
    let status: AmenityStatus
    let statusNote: String?
    let anchor: MapNodeID?
    let hours: PlaceHours

    var nodeID: MapNodeID { Self.nodeID(for: id) }

    static func nodeID(for id: Int) -> MapNodeID { MapNodeID("point:\(id)") }

    static func id(fromNode id: MapNodeID) -> Int? {
        guard id.rawValue.hasPrefix("point:") else { return nil }
        return Int(id.rawValue.dropFirst("point:".count))
    }
}
