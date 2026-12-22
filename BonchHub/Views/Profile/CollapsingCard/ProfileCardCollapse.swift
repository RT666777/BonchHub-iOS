import CoreGraphics
import Foundation
import SwiftUI

nonisolated enum ProfileCardCollapse {

    struct Metrics: Equatable {
        var cardHeight: CGFloat
        var cardWidth: CGFloat
        var restingTop: CGFloat
        var barLine: CGFloat
        var islandLine: CGFloat
        var contentBelowTop: CGFloat
        var maxScrolled: CGFloat
        var reduceMotion: Bool = false

        init(
            cardHeight: CGFloat,
            cardWidth: CGFloat,
            restingTop: CGFloat,
            barLine: CGFloat,
            islandLine: CGFloat,
            contentBelowTop: CGFloat? = nil,
            maxScrolled: CGFloat? = nil,
            reduceMotion: Bool = false
        ) {
            self.cardHeight = cardHeight
            self.cardWidth = cardWidth
            self.restingTop = restingTop
            self.barLine = barLine
            self.islandLine = islandLine
            self.contentBelowTop = contentBelowTop ?? (restingTop + cardHeight)
            self.maxScrolled = maxScrolled ?? .greatestFiniteMagnitude
            self.reduceMotion = reduceMotion
        }
    }

    struct Placement: Equatable {
        var top: CGFloat
        var scale: CGFloat
        var alpha: CGFloat
        var elevation: CGFloat

        var isHidden: Bool { alpha <= 0.001 }
    }

    static let miniWidth: CGFloat = 62
    static let collapseFraction: CGFloat = 0.45
    static let dockGap: CGFloat = 8
    static let hysteresis: CGFloat = 14
    static let pullDrag: CGFloat = 2.1
    static let pullOverIsland: CGFloat = 4
    static let escapeVelocityDown: CGFloat = 1800
    static let escapeVelocityUp: CGFloat = 2500
    static let snapSpring = Spring(duration: 0.3, bounce: 0)
    static let snapTakeoverTime: CGFloat = 0.12
    static let contentGap: CGFloat = 16
    static let snapTakeoverMinimum: CGFloat = 100
    static let snapCreepVelocity: CGFloat = 120
    static let snapGlideVelocity: CGFloat = 400

    static func shouldTakeOverSnap(remaining: CGFloat, velocity: CGFloat) -> Bool {
        if abs(velocity) < snapCreepVelocity { return true }
        if remaining * velocity < 0 { return true }
        return abs(remaining) <= max(snapTakeoverMinimum, abs(velocity) * snapTakeoverTime)
    }
    static let minimumMeasuredFrame: TimeInterval = 1.0 / 200.0

    struct SnapDrive: Equatable {
        enum Phase: Equatable { case waiting, driving }

        enum Step: Equatable {
            case wait
            case take(CGFloat)
            case drive(CGFloat)
            case finish(CGFloat)
            case yield
        }

        private(set) var phase: Phase = .waiting
        private(set) var value: CGFloat
        private(set) var velocity: CGFloat
        private var lastOffset: CGFloat
        private var stillFrames = 0
        let edge: Bool
        let reach: CGFloat
        private var releasedFar: Bool?
        private let decelerationRate: CGFloat

        init(
            offset: CGFloat,
            velocity: CGFloat,
            edge: Bool = false,
            reach: CGFloat = .infinity,
            decelerationRate: CGFloat = 0.998
        ) {
            value = offset
            lastOffset = offset
            self.velocity = velocity
            self.edge = edge
            self.reach = reach
            self.decelerationRate = decelerationRate
        }

        mutating func step(offset: CGFloat, target: CGFloat, deltaTime: TimeInterval) -> Step {
            switch phase {
            case .waiting:
                let isStill = abs(offset - lastOffset) < 0.01
                if isStill {
                    stillFrames += 1
                    if stillFrames >= 2 { velocity = 0 }
                } else if deltaTime >= minimumMeasuredFrame {
                    velocity = (offset - lastOffset) / CGFloat(deltaTime)
                    stillFrames = 0
                }
                lastOffset = offset
                if releasedFar == nil { releasedFar = abs(target - offset) > reach }
                if edge, offset <= target + 0.5 { return .yield }

                let arrival = arrivalSpeed(offset: offset, target: target)

                if arrival < snapGlideVelocity {
                    guard releasedFar == true else {
                        return take(offset, target: target, deltaTime: deltaTime, advancing: isStill)
                    }
                    let toward: CGFloat = target >= offset ? 1 : -1
                    let stop = projectedStop(from: offset, velocity: velocity, decelerationRate: decelerationRate)
                    if (target - stop) * toward > reach { return .yield }
                    guard shouldTakeOverSnap(remaining: target - offset, velocity: velocity) else { return .wait }
                    return take(offset, target: target, deltaTime: deltaTime, advancing: isStill)
                }

                if edge { return .wait }

                guard shouldTakeOverSnap(remaining: target - offset, velocity: velocity) else {
                    return .wait
                }
                return take(offset, target: target, deltaTime: deltaTime, advancing: isStill)

            case .driving:
                guard abs(offset - value) < 1 else { return .yield }
                return advance(target: target, deltaTime: deltaTime)
            }
        }

        private mutating func take(
            _ offset: CGFloat,
            target: CGFloat,
            deltaTime: TimeInterval,
            advancing: Bool
        ) -> Step {
            phase = .driving
            value = offset
            guard advancing else { return .take(offset) }
            switch advance(target: target, deltaTime: deltaTime) {
            case let .drive(value): return .take(value)
            case let .finish(value): return .take(value)
            default: return .take(offset)
            }
        }

        private mutating func advance(target: CGFloat, deltaTime: TimeInterval) -> Step {
            snapSpring.update(
                value: &value,
                velocity: &velocity,
                target: target,
                deltaTime: min(deltaTime, 1.0 / 30.0)
            )
            if abs(value - target) < 0.5, abs(velocity) < 20 {
                value = target
                velocity = 0
                lastOffset = target
                return .finish(target)
            }
            lastOffset = value
            return .drive(value)
        }

        private func arrivalSpeed(offset: CGFloat, target: CGFloat) -> CGFloat {
            let remaining = target - offset
            guard abs(remaining) > 0.5, remaining * velocity > 0 else { return 0 }
            let stop = projectedStop(from: offset, velocity: velocity, decelerationRate: decelerationRate)
            let overshoot = (stop - target) * (remaining > 0 ? 1 : -1)
            guard overshoot > 0 else { return 0 }
            let rate = min(0.999, max(0.001, decelerationRate))
            return overshoot * 1000 * (1 - rate) / rate
        }
    }

    static let goneAlpha: CGFloat = 0.15
    static let backAlpha: CGFloat = 0.35
    static let spring = Spring(duration: 0.34, bounce: 0.12)

    struct Stops: Equatable {
        var miniScale: CGFloat
        var miniHeight: CGFloat
        var collapseAt: CGFloat
        var expandAt: CGFloat
        var dockTop: CGFloat
        var holdUntil: CGFloat
        var pullTravel: CGFloat
        var pullRun: CGFloat
        var barLine: CGFloat
        var islandLine: CGFloat
        var hasRoom: Bool

        init(metrics: Metrics) {
            let width = max(1, metrics.cardWidth)
            miniScale = min(0.5, ProfileCardCollapse.miniWidth / width)
            miniHeight = metrics.cardHeight * miniScale

            barLine = metrics.barLine
            islandLine = metrics.islandLine
            dockTop = metrics.islandLine + ProfileCardCollapse.dockGap
            collapseAt = metrics.cardHeight * ProfileCardCollapse.collapseFraction
            expandAt = max(2, collapseAt - ProfileCardCollapse.hysteresis)

            holdUntil = max(
                collapseAt + 1,
                metrics.contentBelowTop - (dockTop + miniHeight + ProfileCardCollapse.contentGap)
            )

            pullTravel = max(1, ProfileCardCollapse.dockGap + miniHeight + ProfileCardCollapse.pullOverIsland)
            pullRun = pullTravel * ProfileCardCollapse.pullDrag

            let cardBottomAtThreshold = metrics.restingTop + metrics.cardHeight - collapseAt
            hasRoom = metrics.cardHeight > 0
                && collapseAt > 20
                && cardBottomAtThreshold > dockTop + miniHeight + 24
                && holdUntil > collapseAt + 20
                && metrics.maxScrolled + 0.5 >= holdUntil
        }

        var vanishAt: CGFloat { holdUntil + pullRun }
    }

    static func placement(scrolled: CGFloat, progress: CGFloat, metrics: Metrics) -> Placement {
        guard metrics.cardHeight > 0 else {
            return Placement(top: metrics.restingTop, scale: 1, alpha: 1, elevation: 0)
        }

        let stops = Stops(metrics: metrics)
        guard !metrics.reduceMotion else {
            return plain(scrolled: scrolled, metrics: metrics)
        }

        let whole = stops.hasRoom
            ? wholePlacement(scrolled: scrolled, metrics: metrics)
            : plain(scrolled: scrolled, metrics: metrics)
        guard progress > 0.0001 else { return whole }

        let mini = miniPlacement(scrolled: scrolled, stops: stops)
        let p = progress
        return Placement(
            top: whole.top + (mini.top - whole.top) * p,
            scale: max(0.02, whole.scale + (mini.scale - whole.scale) * p),
            alpha: min(1, max(0, whole.alpha + (mini.alpha - whole.alpha) * p)),
            elevation: min(1, max(0, p)) * mini.alpha
        )
    }

    private static func wholePlacement(scrolled: CGFloat, metrics: Metrics) -> Placement {
        Placement(top: metrics.restingTop - scrolled, scale: 1, alpha: 1, elevation: 0)
    }

    private static func miniPlacement(scrolled: CGFloat, stops: Stops) -> Placement {
        let u = min(1, max(0, (scrolled - stops.holdUntil) / stops.pullRun))
        let top = stops.dockTop - stops.pullTravel * smoothstep(u)

        let crossing = (top + stops.miniHeight - stops.islandLine) / max(1, stops.miniHeight)
        let fade = smoothstep(crossing)

        return Placement(
            top: top,
            scale: stops.miniScale,
            alpha: fade <= 0.001 ? 0 : fade,
            elevation: 1
        )
    }

    private static func plain(scrolled: CGFloat, metrics: Metrics) -> Placement {
        let top = metrics.restingTop - scrolled
        let bottom = top + metrics.cardHeight
        let fadeRun = max(1, metrics.cardHeight * 0.5)
        let t = min(1, max(0, (metrics.islandLine + fadeRun - bottom) / fadeRun))
        return Placement(top: top, scale: 1, alpha: 1 - t, elevation: 0)
    }

    static func vanishDistance(metrics: Metrics) -> CGFloat {
        guard metrics.cardHeight > 0 else { return .greatestFiniteMagnitude }
        let stops = Stops(metrics: metrics)
        guard stops.hasRoom, !metrics.reduceMotion else {
            return metrics.restingTop - metrics.islandLine + metrics.cardHeight
        }
        return stops.vanishAt
    }

    static func snapTarget(
        current: CGFloat,
        projected: CGFloat,
        velocity: CGFloat,
        isCollapsed: Bool,
        metrics: Metrics
    ) -> CGFloat? {
        let stops = Stops(metrics: metrics)
        guard stops.hasRoom, !metrics.reduceMotion else { return nil }

        guard current >= -0.5, current <= metrics.maxScrolled + 0.5 else { return nil }

        let collapsed = stops.holdUntil

        let crossesBand = min(current, projected) < collapsed
            && max(current, projected) > collapsed
        if crossesBand {
            let goingUp = projected < current
            guard abs(velocity) >= (goingUp ? escapeVelocityUp : escapeVelocityDown) else {
                return collapsed
            }
            guard goingUp else { return nil }
            return 0
        }

        guard projected < collapsed else { return nil }

        let staysCollapsed = projected >= (isCollapsed ? stops.expandAt : stops.collapseAt)
        if staysCollapsed { return collapsed }
        guard max(current, projected) > 1 else { return nil }
        return 0
    }

    static func projectedStop(
        from scrolled: CGFloat,
        velocity: CGFloat,
        decelerationRate: CGFloat
    ) -> CGFloat {
        let rate = min(0.999, max(0, decelerationRate))
        return scrolled + (velocity / 1000) * rate / (1 - rate)
    }

    static func isHeaderGone(wasGone: Bool, alpha: CGFloat) -> Bool {
        wasGone ? alpha < backAlpha : alpha < goneAlpha
    }

    struct Transition: Equatable {
        private(set) var isCollapsed = false
        private(set) var isMinimized = false
        private(set) var progress: CGFloat = 0
        private(set) var velocity: CGFloat = 0

        init() {}

        @discardableResult
        mutating func update(
            scrolled: CGFloat,
            metrics: Metrics,
            deltaTime: TimeInterval,
            forced: Bool? = nil
        ) -> Bool {
            let stops = Stops(metrics: metrics)
            let target: CGFloat
            if metrics.reduceMotion {
                isCollapsed = scrolled > metrics.restingTop + metrics.cardHeight - metrics.barLine
                isMinimized = false
                progress = 0
                velocity = 0
                return false
            } else if !stops.hasRoom {
                isCollapsed = scrolled > metrics.restingTop + metrics.cardHeight - metrics.barLine
                isMinimized = false
                target = 0
            } else {
                isCollapsed = forced ?? (isCollapsed
                    ? scrolled > stops.expandAt
                    : scrolled >= stops.collapseAt)
                isMinimized = isCollapsed
                target = isCollapsed ? 1 : 0
            }

            if deltaTime > 0 {
                spring.update(
                    value: &progress,
                    velocity: &velocity,
                    target: target,
                    deltaTime: min(deltaTime, 1.0 / 30.0)
                )
            }

            if abs(progress - target) < 0.001, abs(velocity) < 0.01 {
                progress = target
                velocity = 0
                return false
            }
            return true
        }
    }

    static func smoothstep(_ t: CGFloat) -> CGFloat {
        let x = min(1, max(0, t))
        return x * x * (3 - 2 * x)
    }
}
