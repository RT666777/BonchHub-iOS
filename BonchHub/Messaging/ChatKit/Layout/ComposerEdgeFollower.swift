import UIKit

final class ComposerEdgeFollower {
    private weak var panel: UIView?
    private let onEdgeMoved: () -> Void
    private let travelAnimationKeyPrefix: String

    private var link: CADisplayLink?
    private var startedAt: CFTimeInterval = 0
    private var ticks = 0
    private var isTicking = false

    private var modelChangedAt: CFTimeInterval = -.infinity

    private var ticksSinceModelChange = 0

    private var drawnLayoutTop: CGFloat?

    private static let graceTicks = 4

    private static let maxDuration: CFTimeInterval = 2.0

    init(panel: UIView, travelAnimationKeyPrefix: String, onEdgeMoved: @escaping () -> Void) {
        self.panel = panel
        self.travelAnimationKeyPrefix = travelAnimationKeyPrefix
        self.onEdgeMoved = onEdgeMoved
    }

    deinit {
        link?.invalidate()
    }

    var topEdge: CGFloat {
        guard let panel else { return 0 }
        return resolveDrawnLayoutTop(of: panel) + panel.transform.ty
    }

    func adoptModelLayout() {
        guard let panel else { return }
        drawnLayoutTop = Self.layoutTop(of: panel.layer, in: panel)
        noteModelChanged()
    }

    private func noteModelChanged() {
        modelChangedAt = CACurrentMediaTime()
        ticksSinceModelChange = 0
    }

    private var canReadPresentation: Bool {
        guard isTicking, let link, ticksSinceModelChange >= 2 else { return false }
        return link.timestamp > modelChangedAt
    }

    private func resolveDrawnLayoutTop(of panel: UIView) -> CGFloat {
        let model = Self.layoutTop(of: panel.layer, in: panel)
        guard hasLayoutAnimations(panel) else {
            drawnLayoutTop = model
            return model
        }
        if canReadPresentation, let presented = panel.layer.presentation() {
            let drawn = Self.layoutTop(of: presented, in: panel)
            drawnLayoutTop = drawn
            return drawn
        }
        ensureRunning()
        return drawnLayoutTop ?? model
    }

    private static func layoutTop(of layer: CALayer, in panel: UIView) -> CGFloat {
        layer.position.y - layer.bounds.height * panel.layer.anchorPoint.y
    }

    private func hasLayoutAnimations(_ panel: UIView) -> Bool {
        guard let keys = panel.layer.animationKeys() else { return false }
        return keys.contains { !$0.hasPrefix(travelAnimationKeyPrefix) }
    }

    func panelWillMove() {
        startedAt = CACurrentMediaTime()
        noteModelChanged()
        ticks = 0
        ensureRunning()
    }

    private func ensureRunning() {
        guard link == nil else { return }
        startedAt = CACurrentMediaTime()
        ticks = 0

        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc
    private func tick() {
        guard let panel else {
            stop()
            return
        }

        ticks += 1
        ticksSinceModelChange += 1
        isTicking = true
        defer { isTicking = false }
        onEdgeMoved()

        let arrived = !hasLayoutAnimations(panel)
        let expired = CACurrentMediaTime() - startedAt >= Self.maxDuration
        if (arrived && ticks > Self.graceTicks) || expired {
            onEdgeMoved()
            stop()
        }
    }

    private func stop() {
        link?.invalidate()
        link = nil
    }
}
