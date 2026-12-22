import UIKit

enum ChatAnimationFrameRate {
    static func range(for view: UIView) -> CAFrameRateRange? {
        guard let screen = view.window?.windowScene?.screen else { return nil }
        let maximum = Float(screen.maximumFramesPerSecond)
        guard maximum > 61 else { return nil }
        return CAFrameRateRange(minimum: maximum, maximum: maximum, preferred: maximum)
    }

    static func request(_ animation: CAAnimation, for view: UIView) {
        guard let range = range(for: view) else { return }
        animation.preferredFrameRateRange = range
    }
}
