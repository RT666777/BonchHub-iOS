import CoreGraphics
import Foundation

nonisolated enum NavigatorEndpointRole: Hashable, Sendable {
    case origin
    case destination

    var title: String {
        switch self {
        case .origin: return "Откуда"
        case .destination: return "Куда"
        }
    }

    var symbolName: String {
        switch self {
        case .origin: return "location.fill"
        case .destination: return "flag.fill"
        }
    }

    var other: NavigatorEndpointRole {
        self == .origin ? .destination : .origin
    }
}

nonisolated enum NavigatorEndpointSource: Hashable, Sendable {
    case place
    case pickedOnMap
    case defaultEntrance
    case currentLesson
}

nonisolated struct NavigatorEndpoint: Hashable, Sendable {
    let node: MapNode
    let source: NavigatorEndpointSource

    var mapPoint: MapPoint { node.point }
    var floor: Floor { node.floor }
}
