import CoreGraphics
import Foundation
import SwiftUI
import simd

nonisolated enum ProfileCardTilt {

    static let maxTilt: CGFloat = 22
    static let reducedMaxTilt: CGFloat = 11
    static let ceilingTilt: CGFloat = 34
    static let reducedCeilingTilt: CGFloat = 17
    static let pressDepth: CGFloat = 12
    static let thickness: CGFloat = 5.75
    static let perspectiveDistance: CGFloat = 1500
    static let tapDuration: TimeInterval = 0.35
    static let tapSlop: CGFloat = 10

    static let pressShadowOpacity: CGFloat = 0.16
    static let pressShadowRadius: CGFloat = 16
    static let pressShadowShift: CGFloat = 7

    static let returnSpring = Spring(response: 0.5, dampingRatio: 0.72)
    static let calmReturnSpring = Spring(response: 0.5, dampingRatio: 1)
    static let pressSpring = Spring(response: 0.13, dampingRatio: 1)

    static let visibleTilt: CGFloat = 0.001

    struct Pose: Equatable {
        var tilt: CGPoint = .zero
        var press: CGFloat = 0

        static let rest = Pose()

        func scaled(by strength: CGFloat) -> Pose {
            Pose(tilt: CGPoint(x: tilt.x * strength, y: tilt.y * strength), press: press * strength)
        }

        var tiltAmount: CGFloat {
            min(1, hypot(tilt.x, tilt.y) / ProfileCardTilt.maxTilt)
        }

        var isTilted: Bool { tiltAmount > ProfileCardTilt.visibleTilt }

        var shadowOffset: CGSize {
            let shift = ProfileCardTilt.pressShadowShift / ProfileCardTilt.maxTilt
            return CGSize(
                width: -tilt.x * shift,
                height: ProfileCardTilt.pressShadowShift * tiltAmount - tilt.y * shift
            )
        }

        var shadowOpacity: CGFloat {
            ProfileCardTilt.pressShadowOpacity * tiltAmount
        }
    }

    static func normalized(_ point: CGPoint, in size: CGSize) -> CGPoint {
        guard size.width > 0, size.height > 0 else { return .zero }
        return CGPoint(
            x: (point.x - size.width / 2) / (size.width / 2),
            y: (point.y - size.height / 2) / (size.height / 2)
        )
    }

    static func pressPose(touch: CGPoint, size: CGSize, reduceMotion: Bool = false) -> Pose {
        let n = normalized(touch, in: size)
        let reach = hypot(n.x, n.y)
        guard reach > 0 else { return Pose(tilt: .zero, press: 1) }
        let edge = reduceMotion ? reducedMaxTilt : maxTilt
        let ceiling = reduceMotion ? reducedCeilingTilt : ceilingTilt
        let inside = edge * min(reach, 1)
        let past = max(abs(n.x), abs(n.y)) - 1
        let degrees = overdrag(inside, past: past, edge: edge, ceiling: ceiling)
        return Pose(tilt: CGPoint(x: n.x / reach * degrees, y: n.y / reach * degrees), press: 1)
    }

    static func overdrag(_ inside: CGFloat, past: CGFloat, edge: CGFloat, ceiling: CGFloat) -> CGFloat {
        guard past > 0, ceiling > inside else { return inside }
        let spare = ceiling - inside
        return inside + spare * (1 - exp(-past * edge / spare))
    }

    static func visibleEdge(degrees: CGFloat, distance: CGFloat) -> CGFloat {
        thickness * (sin(degrees * .pi / 180) - distance / perspectiveDistance)
    }

    struct Lamp: Equatable {
        var azimuth: Double
        var elevation: Double
        var size: Double
        var power: Double

        var direction: SIMD3<Double> {
            let a = azimuth * .pi / 180, e = elevation * .pi / 180
            return SIMD3(sin(a) * cos(e), sin(e), cos(a) * cos(e))
        }
    }

    static let room: [Lamp] = [
        Lamp(azimuth: -17, elevation: 13, size: 5, power: 1),
        Lamp(azimuth: 3, elevation: 19, size: 5, power: 0.8),
        Lamp(azimuth: 17, elevation: 15, size: 2.2, power: 0.95),
        Lamp(azimuth: 21, elevation: -1, size: 4.5, power: 0.85),
        Lamp(azimuth: 14, elevation: -16, size: 4, power: 0.7),
        Lamp(azimuth: -4, elevation: -19, size: 5.5, power: 0.7),
        Lamp(azimuth: -22, elevation: -9, size: 4.5, power: 0.75),
    ]

    static let lampCount = 7

    static let reflectionDistance: Double = 800

    struct Light: Equatable {
        var eye: SIMD3<Float>
        var up: SIMD3<Float>
        var lamps: [SIMD3<Float>]
        var direction: CGPoint
        var vivid: CGFloat

        static let rest = ProfileCardTilt.light(rotation: .zero)
    }

    static func light(rotation: SIMD3<Double>) -> Light {
        let inverse = quaternion(rotation).inverse
        func local(_ v: SIMD3<Double>) -> SIMD3<Float> { SIMD3<Float>(inverse.act(v)) }
        let lamps = room.map { local($0.direction) }
        let key = lamps[0]
        let flat = hypot(CGFloat(key.x), CGFloat(key.y))
        let direction = flat > 0.001
            ? CGPoint(x: CGFloat(key.x) / flat, y: -CGFloat(key.y) / flat)
            : restLightDirection
        let angle = CGFloat(simd_length(rotation))
        return Light(
            eye: local(SIMD3(0, 0, reflectionDistance)),
            up: local(SIMD3(0, 1, 0)),
            lamps: lamps,
            direction: direction,
            vivid: smoothstep(angle / vividAngle)
        )
    }

    static func light(angles: CGPoint) -> Light {
        light(rotation: rotation(tilt: angles))
    }

    static func rotation(tilt: CGPoint) -> SIMD3<Double> {
        SIMD3(Double(tilt.y), Double(tilt.x), 0)
    }

    static func combine(device: SIMD3<Double>, tilt: CGPoint) -> SIMD3<Double> {
        rotationVector(quaternion(device) * quaternion(rotation(tilt: tilt)))
    }

    static func quaternion(_ vector: SIMD3<Double>) -> simd_quatd {
        let degrees = simd_length(vector)
        guard degrees > 1e-9 else { return simd_quatd(ix: 0, iy: 0, iz: 0, r: 1) }
        return simd_quatd(angle: degrees * .pi / 180, axis: vector / degrees)
    }

    static func rotationVector(_ q: simd_quatd) -> SIMD3<Double> {
        let q = q.real < 0 ? -q : q
        let s = simd_length(q.imag)
        guard s > 1e-12 else { return .zero }
        let angle = 2 * atan2(s, q.real)
        return q.imag / s * (angle * 180 / .pi)
    }

    static let restLightDirection = CGPoint(x: -0.55, y: -0.83)
    static let vividAngle: CGFloat = 9

    static func smoothstep(_ t: CGFloat) -> CGFloat {
        let x = min(1, max(0, t))
        return x * x * (3 - 2 * x)
    }

    struct Rotation: Equatable {
        var x: Double
        var y: Double
        var z: Double
    }

    struct Orientation: Equatable {
        private(set) var rotation = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
        private var speed: Double = 0
        private var stillTime: TimeInterval = 0
        private var recentering = false

        init() {}

        var vector: SIMD3<Double> { ProfileCardTilt.rotationVector(rotation) }

        mutating func ingest(_ rate: Rotation, deltaTime: TimeInterval) {
            let dt = min(max(deltaTime, 0), 0.1)
            guard dt > 0 else { return }
            let omega = SIMD3(rate.x, rate.y, rate.z)
            let magnitude = simd_length(omega)
            if magnitude > 1e-9 {
                rotation = simd_normalize(rotation * simd_quatd(angle: magnitude * dt, axis: omega / magnitude))
            }

            speed += (magnitude - speed) * (1 - exp(-dt / 0.25))
            let still = speed < ProfileCardTilt.stillSpeed
            stillTime = still ? stillTime + dt : 0
            let angle = simd_length(vector)
            if !recentering, stillTime >= ProfileCardTilt.recenterDelay, angle > ProfileCardTilt.recenterAngle {
                recentering = true
            }
            guard recentering else { return }
            if !still {
                recentering = false
                return
            }
            let identity = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
            rotation = simd_slerp(rotation, identity, 1 - exp(-dt / ProfileCardTilt.recenterGlide))
            if simd_length(vector) < 0.2 {
                rotation = identity
                recentering = false
            }
        }
    }

    static let stillSpeed: Double = 0.12
    static let recenterDelay: TimeInterval = 2
    static let recenterAngle: Double = 30
    static let recenterGlide: TimeInterval = 0.6

    static let lightDeadband: Double = 0.08

    static let lightSpring = Spring(response: 0.18, dampingRatio: 1)

    struct LightFollower: Equatable {
        private(set) var rotation: SIMD3<Double> = .zero
        private(set) var velocity: SIMD3<Double> = .zero

        init() {}

        @discardableResult
        mutating func step(toward target: SIMD3<Double>, deltaTime: TimeInterval) -> Bool {
            let dt = min(max(deltaTime, 0), 1.0 / 30.0)
            if dt > 0 {
                for i in 0..<3 {
                    var value = rotation[i], speed = velocity[i]
                    lightSpring.update(value: &value, velocity: &speed, target: target[i], deltaTime: dt)
                    rotation[i] = value
                    velocity[i] = speed
                }
            }
            if simd_reduce_max(simd_abs(rotation - target)) < 0.01, simd_reduce_max(simd_abs(velocity)) < 0.05 {
                rotation = target
                velocity = .zero
                return false
            }
            return true
        }

        mutating func reset() {
            rotation = .zero
            velocity = .zero
        }
    }

    struct Motion: Equatable {
        private(set) var pose = Pose.rest
        private(set) var velocity = Pose.rest

        init() {}

        @discardableResult
        mutating func step(toward target: Pose, spring: Spring, deltaTime: TimeInterval) -> Bool {
            let dt = min(max(deltaTime, 0), 1.0 / 30.0)
            if dt > 0 {
                spring.update(value: &pose.tilt.x, velocity: &velocity.tilt.x, target: target.tilt.x, deltaTime: dt)
                spring.update(value: &pose.tilt.y, velocity: &velocity.tilt.y, target: target.tilt.y, deltaTime: dt)
                spring.update(value: &pose.press, velocity: &velocity.press, target: target.press, deltaTime: dt)
            }
            if isSettled(at: target) {
                pose = target
                velocity = .rest
                return false
            }
            return true
        }

        mutating func reset() {
            pose = .rest
            velocity = .rest
        }

        private func isSettled(at target: Pose) -> Bool {
            let close = abs(pose.tilt.x - target.tilt.x) < 0.01
                && abs(pose.tilt.y - target.tilt.y) < 0.01
                && abs(pose.press - target.press) < 0.001
            let still = abs(velocity.tilt.x) < 0.05 && abs(velocity.tilt.y) < 0.05
                && abs(velocity.press) < 0.005
            return close && still
        }
    }
}
