import CoreGraphics

nonisolated struct PlanLabelOrientation: Equatable, Sendable {
    private let flippedAngles: Set<Int>

    static let upright = PlanLabelOrientation(flippedAngles: [])

    static let standardAngles: Set<Int> = [0, -90]

    private init(flippedAngles: Set<Int>) {
        self.flippedAngles = flippedAngles
    }

    init(rotation: CGFloat, labelAngles: Set<Int> = standardAngles, current: PlanLabelOrientation? = nil) {
        flippedAngles = labelAngles.union(Self.standardAngles).filter { angle in
            Self.flips(
                textAngle: rotation + CGFloat(angle) * .pi / 180,
                current: current.map { $0.flippedAngles.contains(angle) }
            )
        }
    }

    func flips(labelAngle angle: CGFloat) -> Bool {
        flippedAngles.contains(Self.degrees(angle))
    }

    var flipsHorizontal: Bool { flippedAngles.contains(0) }
    var flipsVertical: Bool { flippedAngles.contains(-90) }

    static func degrees(_ angle: CGFloat) -> Int {
        Int((angle * 180 / .pi).rounded())
    }

    private static let readingBias: CGFloat = .pi / 9

    private static let hysteresis: CGFloat = .pi / 36

    private static func flips(textAngle: CGFloat, current: Bool?) -> Bool {
        let deviation = abs((textAngle + readingBias).remainder(dividingBy: 2 * .pi))
        switch current {
        case false?: return deviation > .pi / 2 + hysteresis
        case true?: return deviation > .pi / 2 - hysteresis
        case nil: return deviation > .pi / 2
        }
    }
}
