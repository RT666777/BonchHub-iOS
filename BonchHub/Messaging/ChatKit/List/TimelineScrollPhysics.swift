import CoreGraphics
import Foundation
import QuartzCore

enum TimelineScrollPhysics {
    static let systemSpringStiffness: CGFloat = 555.027

    static let maxKeyboardReturnSpeed: CGFloat = 2000

    static let fastestPanelSettle: CFTimeInterval = 0.06

    static let springSettlingFactor: CGFloat = 6.64

    static func keyboardReturnStiffness(
        forDistance distance: CGFloat,
        keyboardTravel: CFTimeInterval
    ) -> CGFloat {
        guard keyboardTravel < systemSpringSettlingDuration else {
            return systemSpringStiffness
        }
        let natural = sqrt(systemSpringStiffness)
        let fastest = springSettlingFactor / CGFloat(fastestPanelSettle)
        guard distance > 0.5 else { return fastest * fastest }
        let capped = maxKeyboardReturnSpeed * CGFloat(M_E) / distance
        let omega = min(fastest, max(natural, capped))
        return omega * omega
    }

    static var systemSpringSettlingDuration: CFTimeInterval {
        CFTimeInterval(springSettlingFactor / sqrt(systemSpringStiffness))
    }

    static let springSubstep: CFTimeInterval = 1.0 / 240.0

    static func stableSubstep(forStiffness stiffness: CGFloat) -> CFTimeInterval {
        guard stiffness > 0 else { return springSubstep }
        return CFTimeInterval(0.25 / sqrt(stiffness))
    }

    static let springMaxFrameTime: CFTimeInterval = 1.0 / 30.0

    struct Motion: Equatable {
        var offset: CGFloat
        var velocity: CGFloat
        var startedAt: CFTimeInterval

        static var omega: CGFloat { sqrt(TimelineScrollPhysics.systemSpringStiffness) }

        static let restOffset: CGFloat = 0.1
        static let restVelocity: CGFloat = 2

        init(offset: CGFloat, velocity: CGFloat = 0, startedAt: CFTimeInterval) {
            self.offset = offset
            self.velocity = velocity
            self.startedAt = startedAt
        }

        func offset(at time: CFTimeInterval) -> CGFloat {
            let tau = CGFloat(max(0, time - startedAt))
            let omega = Self.omega
            return (offset + (velocity + omega * offset) * tau) * exp(-omega * tau)
        }

        func velocity(at time: CFTimeInterval) -> CGFloat {
            let tau = CGFloat(max(0, time - startedAt))
            let omega = Self.omega
            return (velocity - omega * (velocity + omega * offset) * tau) * exp(-omega * tau)
        }

        func isSettled(at time: CFTimeInterval) -> Bool {
            abs(offset(at: time)) < Self.restOffset && abs(velocity(at: time)) < Self.restVelocity
        }

        func retargeted(at time: CFTimeInterval, adding shift: CGFloat) -> Motion {
            Motion(offset: offset(at: time) + shift, velocity: velocity(at: time), startedAt: time)
        }
    }

    static let motionSettlingBound: CFTimeInterval = 0.55

    static func makeMotionAnimation(keyPath: String) -> CASpringAnimation {
        let animation = CASpringAnimation(keyPath: keyPath)
        animation.mass = 1
        animation.stiffness = systemSpringStiffness
        animation.damping = 2 * sqrt(systemSpringStiffness)
        animation.initialVelocity = 0
        animation.duration = motionSettlingBound
        return animation
    }

    static let appearanceDuration: CFTimeInterval = 0.3

    struct Spring: Equatable {
        var position: CGFloat
        var velocity: CGFloat
        var target: CGFloat
        var stiffness: CGFloat = TimelineScrollPhysics.systemSpringStiffness

        var damping: CGFloat { 2 * sqrt(stiffness) }

        mutating func advance(by time: CFTimeInterval) {
            let total = min(time, TimelineScrollPhysics.springMaxFrameTime)
            guard total > 0 else { return }

            let substep = min(
                TimelineScrollPhysics.springSubstep,
                TimelineScrollPhysics.stableSubstep(forStiffness: stiffness)
            )
            let count = max(1, Int((total / substep).rounded(.up)))
            let dt = CGFloat(total / CFTimeInterval(count))
            for _ in 0..<count {
                step(dt: dt)
            }
        }

        mutating func step(dt: CGFloat) {
            guard dt > 0 else { return }
            let displacement = position - target
            let acceleration = -stiffness * displacement - damping * velocity
            velocity += acceleration * dt
            position += velocity * dt
        }

        var isSettled: Bool {
            abs(position - target) < 0.5 && abs(velocity) < 10
        }
    }
}
