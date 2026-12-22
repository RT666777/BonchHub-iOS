import CoreGraphics
import QuartzCore

nonisolated enum RowRevealSpring {
    static let response: CGFloat = 0.42
    static let settleTime: CFTimeInterval = 0.6

    static func progress(at time: CFTimeInterval) -> CGFloat {
        let omega = 2 * .pi / response
        let t = CGFloat(time)
        return 1 - (1 + omega * t) * exp(-omega * t)
    }
}
