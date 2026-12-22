import CoreGraphics
import Foundation

nonisolated struct MapNodeID: Hashable, Codable, CustomStringConvertible, Sendable {
    let rawValue: String

    init(_ rawValue: String) { self.rawValue = rawValue }

    init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    var description: String { rawValue }
}

nonisolated enum RestroomKind: String, Codable, Hashable, Sendable {
    case any
    case man
    case woman
    case inv
}

nonisolated enum NodeKind: Hashable, Sendable {
    case waypoint
    case room(wing: Int?, number: String)
    case restroom(kind: RestroomKind, wing: Int?)
    case elevator(shaft: String)
    case stairs(shaft: String)
    case entrance
    case poi
    case amenity(kind: String)
}

nonisolated struct MapNode: Identifiable, Hashable, Sendable {
    let id: MapNodeID
    let floor: Floor
    let point: MapPoint
    let kind: NodeKind

    var isAddressable: Bool {
        if case .waypoint = kind { return false }
        return true
    }
}

nonisolated extension MapNode: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, floor, x, y, kind, wing, number, shaft, restroom
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(MapNodeID.self, forKey: .id)
        floor = try container.decode(Floor.self, forKey: .floor)
        point = MapPoint(
            x: try container.decode(CGFloat.self, forKey: .x),
            y: try container.decode(CGFloat.self, forKey: .y)
        )

        switch try container.decode(String.self, forKey: .kind) {
        case "room":
            kind = .room(
                wing: try container.decodeIfPresent(Int.self, forKey: .wing),
                number: try container.decode(String.self, forKey: .number)
            )
        case "restroom":
            kind = .restroom(
                kind: try container.decodeIfPresent(RestroomKind.self, forKey: .restroom) ?? .any,
                wing: try container.decodeIfPresent(Int.self, forKey: .wing)
            )
        case "elevator":
            kind = .elevator(shaft: try container.decode(String.self, forKey: .shaft))
        case "stairs":
            kind = .stairs(shaft: try container.decode(String.self, forKey: .shaft))
        case "entrance":
            kind = .entrance
        case "poi":
            kind = .poi
        default:
            kind = .waypoint
        }
    }
}
