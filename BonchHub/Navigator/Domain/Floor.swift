import Foundation

nonisolated enum Floor: Int, CaseIterable, Codable, Comparable, Hashable {
    case first = 1, second, third, fourth, fifth, sixth, seventh

    static func < (lhs: Floor, rhs: Floor) -> Bool { lhs.rawValue < rhs.rawValue }

    var shortTitle: String { String(rawValue) }

    var title: String { "\(rawValue) этаж" }
}
