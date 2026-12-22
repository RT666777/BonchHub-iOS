import CoreGraphics
import Foundation

nonisolated enum MapDataError: LocalizedError {
    case resourceMissing(String)
    case unknownNode(MapNodeID)
    case unsupportedVersion(Int)

    var errorDescription: String? {
        switch self {
        case .resourceMissing(let name):
            return "В сборке нет ассета карты «\(name)»."
        case .unknownNode(let id):
            return "Разметка ссылается на несуществующий узел \(id)."
        case .unsupportedVersion(let version):
            return "Схема корпуса в формате v\(version), а приложение понимает только v\(BuildingMapLoader.supportedVersion)."
        }
    }
}

nonisolated enum BuildingMapLoader {
    static let supportedVersion = 3

    static func load(_ campus: Campus, bundle: Bundle = .main) throws -> BuildingMap {
        let resource = campus.graphResource
        guard let url = bundle.url(forResource: resource, withExtension: "json") else {
            throw MapDataError.resourceMissing(resource)
        }
        return try load(from: Data(contentsOf: url))
    }

    static func load(from data: Data) throws -> BuildingMap {
        try JSONDecoder().decode(GraphDTO.self, from: data).makeMap()
    }
}

nonisolated private struct GraphDTO: Decodable {
    struct TransitionDTO: Decodable {
        let kind: String
        let shaft: String
        let from: MapNodeID
        let to: MapNodeID
        let weight: Double
    }

    struct SizeDTO: Decodable {
        let width: CGFloat
        let height: CGFloat
    }

    struct RectDTO: Decodable {
        let x: CGFloat
        let y: CGFloat
        let width: CGFloat
        let height: CGFloat
    }

    let version: Int
    let campus: Campus
    let title: String
    let planSize: SizeDTO
    let contentBounds: RectDTO
    let floors: [Floor]
    let floorChangeWeight: Double
    let entrance: MapNodeID
    let nodes: [MapNode]
    let edges: [[MapNodeID]]
    let outdoorEdges: [[MapNodeID]]
    let transitions: [TransitionDTO]

    func makeMap() throws -> BuildingMap {
        guard version == BuildingMapLoader.supportedVersion else {
            throw MapDataError.unsupportedVersion(version)
        }

        var indexByID: [MapNodeID: Int] = Dictionary(minimumCapacity: nodes.count)
        for (index, node) in nodes.enumerated() { indexByID[node.id] = index }

        func index(_ id: MapNodeID) throws -> Int {
            guard let index = indexByID[id] else { throw MapDataError.unknownNode(id) }
            return index
        }

        var adjacency = [[MapEdge]](repeating: [], count: nodes.count)

        func link(_ a: Int, _ b: Int, weight: Double, kind: MapEdgeKind) {
            adjacency[a].append(MapEdge(target: b, weight: weight, kind: kind))
            adjacency[b].append(MapEdge(target: a, weight: weight, kind: kind))
        }

        for (pairs, kind) in [(edges, MapEdgeKind.walk), (outdoorEdges, .outdoor)] {
            for pair in pairs where pair.count == 2 {
                let a = try index(pair[0])
                let b = try index(pair[1])
                let pa = nodes[a].point
                let pb = nodes[b].point
                link(a, b, weight: Double(hypot(pb.x - pa.x, pb.y - pa.y)), kind: kind)
            }
        }

        for transition in transitions {
            let kind: MapEdgeKind
            switch transition.kind {
            case "stairs": kind = .stairs(shaft: transition.shaft)
            case "elevator": kind = .elevator(shaft: transition.shaft)
            case "boarding": kind = .boarding(shaft: transition.shaft)
            default: continue
            }
            link(try index(transition.from), try index(transition.to), weight: transition.weight, kind: kind)
        }

        return BuildingMap(
            campus: campus,
            title: title,
            planSize: CGSize(width: planSize.width, height: planSize.height),
            contentBounds: CGRect(
                x: contentBounds.x,
                y: contentBounds.y,
                width: contentBounds.width,
                height: contentBounds.height
            ),
            floors: floors,
            floorChangeWeight: floorChangeWeight,
            entranceID: entrance,
            nodes: nodes,
            adjacency: adjacency
        )
    }
}
