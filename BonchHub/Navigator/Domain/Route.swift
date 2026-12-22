import CoreGraphics
import Foundation

nonisolated enum RouteSegmentExit: Hashable, Sendable {
    case arrival
    case stairs(shaft: String, to: Floor)
    case elevator(shaft: String, to: Floor)

    var targetFloor: Floor? {
        switch self {
        case .arrival: return nil
        case .stairs(_, let floor), .elevator(_, let floor): return floor
        }
    }
}

nonisolated struct RouteSegment: Hashable, Identifiable, Sendable {
    let floor: Floor
    let nodes: [MapNode]
    let exit: RouteSegmentExit
    let outdoorLegs: IndexSet

    var id: String { "\(floor.rawValue):\(nodes.first?.id.rawValue ?? "")" }

    var points: [MapPoint] { nodes.map(\.point) }

    var length: Double {
        zip(points, points.dropFirst()).reduce(0) { total, pair in
            total + Double(hypot(pair.1.x - pair.0.x, pair.1.y - pair.0.y))
        }
    }

    var goesOutdoors: Bool { !outdoorLegs.isEmpty }
}

nonisolated struct RouteStep: Hashable, Sendable {
    let node: MapNode
    let via: MapEdgeKind?
}

nonisolated struct Route: Hashable, Sendable {
    let nodes: [MapNode]
    let segments: [RouteSegment]
    let cost: Double
    let options: RouteOptions

    var origin: MapNode? { nodes.first }
    var destination: MapNode? { nodes.last }

    var floors: [Floor] { segments.map(\.floor) }

    var walkingLength: Double { segments.reduce(0) { $0 + $1.length } }

    var minutes: Int { MapMetrics.minutes(fromCost: cost) }

    var walkingMeters: Int { MapMetrics.displayMeters(fromUnits: walkingLength) }

    var goesOutdoors: Bool { segments.contains(where: \.goesOutdoors) }

    init(steps: [RouteStep], cost: Double, options: RouteOptions) {
        self.nodes = steps.map(\.node)
        self.cost = cost
        self.options = options

        guard let first = steps.first else {
            segments = []
            return
        }

        var result: [RouteSegment] = []
        var current: [MapNode] = [first.node]
        var outdoor = IndexSet()
        var enteredVertically = false

        for step in steps.dropFirst() {
            guard let previous = current.last else { continue }

            if step.node.floor == previous.floor {
                if step.via == .outdoor { outdoor.insert(current.count - 1) }
                current.append(step.node)
                continue
            }

            let exit: RouteSegmentExit
            switch step.via {
            case .elevator(let shaft)?:
                exit = .elevator(shaft: shaft, to: step.node.floor)
            case .stairs(let shaft)?:
                exit = .stairs(shaft: shaft, to: step.node.floor)
            default:
                exit = .stairs(shaft: "", to: step.node.floor)
            }

            if enteredVertically, current.count == 1, let last = result.popLast() {
                result.append(
                    RouteSegment(floor: last.floor, nodes: last.nodes, exit: exit, outdoorLegs: last.outdoorLegs)
                )
            } else {
                result.append(RouteSegment(floor: previous.floor, nodes: current, exit: exit, outdoorLegs: outdoor))
            }
            current = [step.node]
            outdoor = IndexSet()
            enteredVertically = true
        }

        if let last = current.last {
            result.append(RouteSegment(floor: last.floor, nodes: current, exit: .arrival, outdoorLegs: outdoor))
        }
        segments = result
    }
}

nonisolated enum RoutingFailure: Hashable, Error, Sendable {
    case sameNode
    case unknownEndpoint(MapNodeID)
    case unreachable(from: MapNode, to: MapNode)
}
