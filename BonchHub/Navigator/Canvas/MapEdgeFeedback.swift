import QuartzCore
import UIKit

@MainActor
final class MapEdgeFeedback {
    private let generator = UIImpactFeedbackGenerator(style: .soft)

    private var isAgainstEdge = false
    private var lastImpactTime: CFTimeInterval = -.infinity

    private let entryOvershoot: CGFloat = 8
    private let exitOvershoot: CGFloat = 2

    private let entryZoomOvershoot: CGFloat = 0.02
    private let exitZoomOvershoot: CGFloat = 0.005

    private let refractoryInterval: CFTimeInterval = 0.6

    func prepare() {
        generator.prepare()
    }

    func update(stretch: (position: CGFloat, zoom: CGFloat)) {
        let positionOvershoot = stretch.position
        let zoomOvershoot = stretch.zoom

        if isAgainstEdge {
            if positionOvershoot < exitOvershoot, zoomOvershoot < exitZoomOvershoot {
                isAgainstEdge = false
            }
            return
        }

        guard positionOvershoot > entryOvershoot || zoomOvershoot > entryZoomOvershoot else { return }
        isAgainstEdge = true

        let now = CACurrentMediaTime()
        guard now - lastImpactTime >= refractoryInterval else { return }
        lastImpactTime = now
        generator.impactOccurred(intensity: 0.55)
        generator.prepare()
    }

    func reset() {
        isAgainstEdge = false
    }
}
