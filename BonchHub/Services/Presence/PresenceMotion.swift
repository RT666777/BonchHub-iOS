import SwiftUI
import UIKit

@MainActor
enum PresenceMotion {
    static let duration: TimeInterval = 0.32

    static var isMuted: Bool { UIAccessibility.isReduceMotionEnabled }

    static var swiftUI: Animation? {
        isMuted ? nil : .smooth(duration: duration)
    }

    static func run(
        _ changes: @escaping () -> Void,
        completion: (() -> Void)? = nil
    ) {
        guard !isMuted else {
            changes()
            completion?()
            return
        }

        UIView.animate(
            springDuration: duration,
            bounce: 0,
            initialSpringVelocity: 0,
            delay: 0,
            options: [.allowUserInteraction]
        ) {
            changes()
        } completion: { _ in
            completion?()
        }
    }
}
