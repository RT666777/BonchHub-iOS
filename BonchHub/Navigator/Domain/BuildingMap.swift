import CoreGraphics
import Foundation

nonisolated enum MapEdgeKind: Hashable, Sendable {
    case walk
    case outdoor
    case stairs(shaft: String)
    case elevator(shaft: String)
    case boarding(shaft: String)

    var isVertical: Bool {
        switch self {
        case .stairs, .elevator: return true
        case .walk, .outdoor, .boarding: return false
        }
    }

    var usesElevator: Bool {
        switch self {
        case .elevator, .boarding: return true
        case .walk, .outdoor, .stairs: return false
        }
    }
}

nonisolated struct MapEdge: Sendable {
    let target: Int
    let weight: Double
    let kind: MapEdgeKind
}

nonisolated struct BuildingMap: Sendable {
    let campus: Campus
    let title: String
    let planSize: CGSize
    let contentBounds: CGRect
    let floors: [Floor]
    let floorChangeWeight: Double
    let entranceID: MapNodeID
    let hasElevators: Bool
    let hasOutdoorPaths: Bool

    let nodes: [MapNode]
    let adjacency: [[MapEdge]]

    private let indexByID: [MapNodeID: Int]

    init(
        campus: Campus,
        title: String,
        planSize: CGSize,
        contentBounds: CGRect,
        floors: [Floor],
        floorChangeWeight: Double,
        entranceID: MapNodeID,
        nodes: [MapNode],
        adjacency: [[MapEdge]]
    ) {
        self.campus = campus
        self.title = title
        self.planSize = planSize
        self.contentBounds = contentBounds
        self.floors = floors
        self.floorChangeWeight = floorChangeWeight
        self.entranceID = entranceID
        self.nodes = nodes
        self.adjacency = adjacency
        self.hasElevators = adjacency.contains { $0.contains { $0.kind.usesElevator } }
        self.hasOutdoorPaths = adjacency.contains { $0.contains { $0.kind == .outdoor } }
        self.indexByID = Dictionary(
            uniqueKeysWithValues: nodes.enumerated().map { ($0.element.id, $0.offset) }
        )
    }

    func index(of id: MapNodeID) -> Int? { indexByID[id] }

    func node(_ index: Int) -> MapNode { nodes[index] }

    func node(with id: MapNodeID) -> MapNode? {
        indexByID[id].map { nodes[$0] }
    }

    var entrance: MapNode? { node(with: entranceID) }

    var addressableNodes: [MapNode] {
        nodes.filter(\.isAddressable)
    }

    nonisolated struct Attachment: Sendable {
        let node: MapNode
        let anchor: MapNodeID
    }

    func adding(_ attachments: [Attachment]) -> BuildingMap {
        guard !attachments.isEmpty else { return self }

        var newNodes = nodes
        var newAdjacency = adjacency
        var indexByNewID: [MapNodeID: Int] = [:]

        for attachment in attachments {
            guard indexByID[attachment.node.id] == nil, indexByNewID[attachment.node.id] == nil,
                  let anchorIndex = indexByID[attachment.anchor],
                  nodes[anchorIndex].floor == attachment.node.floor else { continue }

            let index = newNodes.count
            let anchorPoint = nodes[anchorIndex].point
            let point = attachment.node.point
            let weight = Double(hypot(point.x - anchorPoint.x, point.y - anchorPoint.y))

            newNodes.append(attachment.node)
            newAdjacency.append([MapEdge(target: anchorIndex, weight: weight, kind: .walk)])
            newAdjacency[anchorIndex].append(MapEdge(target: index, weight: weight, kind: .walk))
            indexByNewID[attachment.node.id] = index
        }

        guard newNodes.count != nodes.count else { return self }

        return BuildingMap(
            campus: campus,
            title: title,
            planSize: planSize,
            contentBounds: contentBounds,
            floors: floors,
            floorChangeWeight: floorChangeWeight,
            entranceID: entranceID,
            nodes: newNodes,
            adjacency: newAdjacency
        )
    }

    func nearestWalkableNode(
        to point: MapPoint,
        on floor: Floor,
        maximumDistance: CGFloat = 90
    ) -> MapNode? {
        var best: (index: Int, distance: CGFloat)?
        for index in nodes.indices where nodes[index].floor == floor {
            guard adjacency[index].contains(where: { $0.kind == .walk }) else { continue }
            let candidate = nodes[index].point
            let distance = hypot(candidate.x - point.x, candidate.y - point.y)
            if distance <= maximumDistance, distance < (best?.distance ?? .greatestFiniteMagnitude) {
                best = (index, distance)
            }
        }
        return best.map { nodes[$0.index] }
    }
}
