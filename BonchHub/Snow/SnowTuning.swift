import Foundation

nonisolated enum SnowTuning {
    static let flakeCount = 124
    static let referenceArea: Double = 402 * 874
    static let flakeCountLimit = 230

    static let crystalCount = 6
    static let nearCount = 3
    static let farShare: Double = 0.68

    static func size(_ z: Double) -> Double {
        curve(z, [(0, 1.8), (0.35, 3.0), (0.6, 5.6), (0.78, 16.5), (1, 34)])
    }

    static func fallSpeed(_ z: Double) -> Double {
        curve(z, [(0, 17), (0.35, 28), (0.6, 46), (0.78, 58), (1, 128)])
    }

    static func alpha(_ z: Double) -> Double {
        curve(z, [(0, 0.45), (0.35, 0.7), (0.6, 0.9), (0.78, 0.95), (0.9, 0.24), (1, 0.16)])
    }

    static func softness(_ z: Double) -> Double {
        curve(z, [(0, 0.9), (0.6, 0.5), (0.78, 0.3), (0.9, 1), (1, 1)])
    }

    static func windShare(_ z: Double) -> Double { 0.3 + 0.7 * z }

    static func inertia(_ z: Double) -> Double { 0.28 + 0.55 * z }

    static let groundColumns = 64
    static let groundBase: Double = 4.6
    static let groundLimit: Double = 14
    static let groundSettling: Double = 95

    static func curve(_ x: Double, _ points: [(Double, Double)]) -> Double {
        guard let first = points.first, x > first.0 else { return points.first?.1 ?? 0 }
        for (a, b) in zip(points, points.dropFirst()) where x <= b.0 {
            return a.1 + (b.1 - a.1) * (x - a.0) / (b.0 - a.0)
        }
        return points.last?.1 ?? 0
    }
}
