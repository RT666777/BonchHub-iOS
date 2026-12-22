import CoreGraphics

nonisolated enum MapMetrics {
    static let metersPerUnit: CGFloat = 1 / 10.5

    static let walkingMetersPerMinute: Double = 70

    static func units(fromMeters meters: CGFloat) -> CGFloat {
        meters / metersPerUnit
    }

    static func meters(fromUnits units: CGFloat) -> CGFloat {
        units * metersPerUnit
    }

    static func displayMeters(fromUnits units: Double) -> Int {
        let meters = Double(units) * Double(metersPerUnit)
        return max(5, Int((meters / 5).rounded()) * 5)
    }

    static func minutes(fromCost cost: Double) -> Int {
        max(1, Int((cost * Double(metersPerUnit) / walkingMetersPerMinute).rounded()))
    }
}
