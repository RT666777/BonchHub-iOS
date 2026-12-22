import CoreGraphics
import Foundation

nonisolated struct RouteFinder: Sendable {
    private let map: BuildingMap

    init(map: BuildingMap) {
        self.map = map
    }

    func route(
        from origin: MapNodeID,
        to destination: MapNodeID,
        options: RouteOptions = RouteOptions()
    ) -> Result<Route, RoutingFailure> {
        guard let start = map.index(of: origin) else {
            return .failure(.unknownEndpoint(origin))
        }
        guard let goal = map.index(of: destination) else {
            return .failure(.unknownEndpoint(destination))
        }
        guard start != goal else { return .failure(.sameNode) }

        guard let (steps, cost) = search(from: start, to: goal, options: options) else {
            return .failure(.unreachable(from: map.node(start), to: map.node(goal)))
        }
        return .success(Route(steps: steps, cost: cost, options: options))
    }

    func nearest(
        from origin: MapNodeID,
        options: RouteOptions = RouteOptions(),
        maximumCost: Double = .infinity,
        where matches: (MapNode) -> Bool
    ) -> (node: MapNode, cost: Double)? {
        guard let start = map.index(of: origin) else { return nil }
        let count = map.nodes.count
        var costSoFar = [Double](repeating: .infinity, count: count)
        var closed = [Bool](repeating: false, count: count)
        costSoFar[start] = 0
        var frontier = PriorityQueue()
        frontier.push(node: start, priority: 0)

        while let current = frontier.pop() {
            if closed[current] { continue }
            closed[current] = true
            let cost = costSoFar[current]
            if cost > maximumCost { return nil }
            if current != start, matches(map.node(current)) {
                return (map.node(current), cost)
            }
            for edge in map.adjacency[current] where !closed[edge.target] && options.allows(edge.kind) {
                let candidate = cost + edge.weight
                guard candidate < costSoFar[edge.target] else { continue }
                costSoFar[edge.target] = candidate
                frontier.push(node: edge.target, priority: candidate)
            }
        }
        return nil
    }

    private func search(from start: Int, to goal: Int, options: RouteOptions) -> (steps: [RouteStep], cost: Double)? {
        let count = map.nodes.count
        var costSoFar = [Double](repeating: .infinity, count: count)
        var cameFrom = [Int](repeating: -1, count: count)
        var cameVia = [MapEdgeKind?](repeating: nil, count: count)
        var closed = [Bool](repeating: false, count: count)

        costSoFar[start] = 0
        var frontier = PriorityQueue()
        frontier.push(node: start, priority: heuristic(from: start, to: goal))

        while let current = frontier.pop() {
            if current == goal {
                return (reconstruct(to: goal, cameFrom: cameFrom, cameVia: cameVia), costSoFar[goal])
            }
            if closed[current] { continue }
            closed[current] = true

            for edge in map.adjacency[current] where !closed[edge.target] && options.allows(edge.kind) {
                let candidate = costSoFar[current] + edge.weight
                guard candidate < costSoFar[edge.target] else { continue }
                costSoFar[edge.target] = candidate
                cameFrom[edge.target] = current
                cameVia[edge.target] = edge.kind
                frontier.push(
                    node: edge.target,
                    priority: candidate + heuristic(from: edge.target, to: goal)
                )
            }
        }

        return nil
    }

    private func heuristic(from index: Int, to goal: Int) -> Double {
        let a = map.node(index)
        let b = map.node(goal)
        let plane = Double(hypot(b.point.x - a.point.x, b.point.y - a.point.y))
        let floors = abs(a.floor.rawValue - b.floor.rawValue)
        return plane + Double(floors) * map.floorChangeWeight
    }

    private func reconstruct(to goal: Int, cameFrom: [Int], cameVia: [MapEdgeKind?]) -> [RouteStep] {
        var steps = [RouteStep(node: map.node(goal), via: cameVia[goal])]
        var current = goal
        while cameFrom[current] >= 0 {
            current = cameFrom[current]
            steps.append(RouteStep(node: map.node(current), via: cameVia[current]))
        }
        return steps.reversed()
    }
}

nonisolated private struct PriorityQueue {
    private var storage: [(node: Int, priority: Double)] = []

    var isEmpty: Bool { storage.isEmpty }

    mutating func push(node: Int, priority: Double) {
        storage.append((node, priority))
        var child = storage.count - 1
        while child > 0 {
            let parent = (child - 1) / 2
            guard storage[child].priority < storage[parent].priority else { break }
            storage.swapAt(child, parent)
            child = parent
        }
    }

    mutating func pop() -> Int? {
        guard let first = storage.first else { return nil }
        storage.swapAt(0, storage.count - 1)
        storage.removeLast()

        var parent = 0
        while true {
            let left = parent * 2 + 1
            let right = left + 1
            var smallest = parent
            if left < storage.count, storage[left].priority < storage[smallest].priority {
                smallest = left
            }
            if right < storage.count, storage[right].priority < storage[smallest].priority {
                smallest = right
            }
            guard smallest != parent else { break }
            storage.swapAt(parent, smallest)
            parent = smallest
        }

        return first.node
    }
}
