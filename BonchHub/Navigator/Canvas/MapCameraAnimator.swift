import QuartzCore
import UIKit

@MainActor
final class DisplayLinkProxy: NSObject {
    private let handler: (CADisplayLink) -> Void

    init(handler: @escaping (CADisplayLink) -> Void) {
        self.handler = handler
    }

    @objc nonisolated func step(_ link: CADisplayLink) {
        MainActor.assumeIsolated { handler(link) }
    }
}

nonisolated struct MapCameraVelocity: Equatable {
    var center: CGVector
    var logScale: CGFloat
    var rotation: CGFloat

    static let zero = MapCameraVelocity(center: .zero, logScale: 0, rotation: 0)
}

nonisolated struct MapCameraSpin {
    var velocity: CGFloat
    var pivot: MapPoint
}

@MainActor
final class MapCameraAnimator: NSObject {
    var onStep: ((MapCamera) -> Void)?
    var onRest: (() -> Void)?
    var constraints: (() -> MapCameraConstraints?)?
    var onTrack: (() -> MapCamera?)?

    private enum Motion {
        case tracking
        case deceleration(viewVelocity: CGVector, spin: MapCameraSpin?)
        case settle(velocity: MapCameraVelocity, response: CGFloat, damping: CGFloat)
        case flight(target: MapCamera, velocity: MapCameraVelocity, response: CGFloat, damping: CGFloat)
    }

    private var motion: Motion?
    private var camera: MapCamera = .default
    private var link: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0

    var isAnimating: Bool { link != nil }

    var isInFreeMotion: Bool {
        guard let motion else { return false }
        if case .tracking = motion { return false }
        return true
    }

    var isTracking: Bool {
        if case .tracking = motion { return true }
        return false
    }

    var flightTarget: MapCamera? {
        if case .flight(let target, _, _, _) = motion { return target }
        return nil
    }

    private let frictionPerMillisecond: CGFloat = 0.995
    private let restingSpeed: CGFloat = 16

    private let spinFrictionPerMillisecond: CGFloat = 0.992
    private let restingAngularSpeed: CGFloat = 0.06

    private let settleResponse: CGFloat = 0.4
    private let settleDamping: CGFloat = 1

    private let flightResponse: CGFloat = 0.55
    private let flightDamping: CGFloat = 0.86

    func beginTracking(from camera: MapCamera) {
        self.camera = camera
        motion = .tracking
        start()
    }

    func decelerate(from camera: MapCamera, viewVelocity: CGPoint, spin: MapCameraSpin? = nil) {
        self.camera = camera

        let isPanning = hypot(viewVelocity.x, viewVelocity.y) > restingSpeed
        let spin = spin.flatMap { abs($0.velocity) > restingAngularSpeed ? $0 : nil }
        guard isPanning || spin != nil else {
            settle(from: camera)
            return
        }
        let panVelocity = isPanning ? viewVelocity : .zero
        if let constraints = constraints?(), constraints.isBeyondBounds(camera) {
            settle(
                from: camera,
                velocity: velocity(fromView: panVelocity, camera: camera, spin: spin?.velocity ?? 0)
            )
            return
        }

        motion = .deceleration(viewVelocity: CGVector(dx: panVelocity.x, dy: panVelocity.y), spin: spin)
        start()
    }

    func settle(from camera: MapCamera, velocity: MapCameraVelocity = .zero) {
        self.camera = camera

        if velocity == .zero,
           let constraints = constraints?(),
           !constraints.needsSettling(camera),
           constraints.scaleRange.contains(camera.scale) {
            stop()
            onRest?()
            return
        }

        motion = .settle(velocity: velocity, response: settleResponse, damping: settleDamping)
        start()
    }

    func returnToBounds(from camera: MapCamera, viewVelocity: CGPoint = .zero) {
        self.camera = camera
        guard let constraints = constraints?() else {
            stop()
            onRest?()
            return
        }
        motion = .flight(
            target: constraints.settled(camera),
            velocity: velocity(fromView: viewVelocity, camera: camera, spin: 0),
            response: settleResponse,
            damping: settleDamping
        )
        start()
    }

    func fly(from camera: MapCamera, to target: MapCamera) {
        self.camera = camera
        motion = .flight(
            target: target,
            velocity: currentVelocity,
            response: flightResponse,
            damping: flightDamping
        )
        start()
    }

    private var currentVelocity: MapCameraVelocity {
        switch motion {
        case .deceleration(let viewVelocity, let spin):
            return velocity(
                fromView: CGPoint(x: viewVelocity.dx, y: viewVelocity.dy),
                camera: camera,
                spin: spin?.velocity ?? 0
            )
        case .settle(let velocity, _, _), .flight(_, let velocity, _, _):
            return velocity
        case .tracking, nil:
            return .zero
        }
    }

    private func velocity(fromView viewVelocity: CGPoint, camera: MapCamera, spin: CGFloat) -> MapCameraVelocity {
        let offset = camera.mapOffset(fromViewOffset: CGVector(dx: viewVelocity.x, dy: viewVelocity.y))
        return MapCameraVelocity(
            center: CGVector(dx: -offset.dx, dy: -offset.dy),
            logScale: 0,
            rotation: spin
        )
    }

    func stop() {
        link?.invalidate()
        link = nil
        motion = nil
    }

    private func start() {
        guard link == nil else {
            lastTimestamp = CACurrentMediaTime()
            return
        }
        lastTimestamp = CACurrentMediaTime()
        let proxy = DisplayLinkProxy { [weak self] link in
            guard let self else {
                link.invalidate()
                return
            }
            self.step(link)
        }
        let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        let elapsed = min(max(now - lastTimestamp, 0), 1.0 / 30)
        lastTimestamp = now
        guard elapsed > 0, let motion else { return }

        switch motion {
        case .tracking:
            guard let camera = onTrack?() else { return }
            publish(camera)
        case .deceleration(let viewVelocity, let spin):
            stepDeceleration(viewVelocity: viewVelocity, spin: spin, elapsed: CGFloat(elapsed))
        case .settle(let velocity, let response, let damping):
            stepSpring(
                target: nil,
                velocity: velocity,
                response: response,
                damping: damping,
                elapsed: CGFloat(elapsed)
            )
        case .flight(let target, let velocity, let response, let damping):
            stepSpring(
                target: target,
                velocity: velocity,
                response: response,
                damping: damping,
                elapsed: CGFloat(elapsed)
            )
        }
    }

    private func stepDeceleration(viewVelocity: CGVector, spin: MapCameraSpin?, elapsed: CGFloat) {
        let damping = pow(frictionPerMillisecond, elapsed * 1000)
        let decayed = CGVector(dx: viewVelocity.dx * damping, dy: viewVelocity.dy * damping)
        var decayedSpin = spin
        decayedSpin?.velocity *= pow(spinFrictionPerMillisecond, elapsed * 1000)

        var moved = camera.panned(
            byViewTranslation: CGPoint(x: decayed.dx * elapsed, y: decayed.dy * elapsed)
        )
        if let decayedSpin {
            moved = moved.rotated(by: decayedSpin.velocity * elapsed, around: decayedSpin.pivot)
        }
        publish(moved)

        if let constraints = constraints?(), constraints.isBeyondBounds(camera) {
            motion = .settle(
                velocity: velocity(
                    fromView: CGPoint(x: decayed.dx, y: decayed.dy),
                    camera: camera,
                    spin: decayedSpin?.velocity ?? 0
                ),
                response: settleResponse,
                damping: settleDamping
            )
            return
        }

        let isPanning = hypot(decayed.dx, decayed.dy) > restingSpeed
        let isSpinning = abs(decayedSpin?.velocity ?? 0) > restingAngularSpeed
        guard isPanning || isSpinning else {
            finish()
            return
        }
        motion = .deceleration(
            viewVelocity: isPanning ? decayed : .zero,
            spin: isSpinning ? decayedSpin : nil
        )
    }

    private func stepSpring(
        target: MapCamera?,
        velocity: MapCameraVelocity,
        response: CGFloat,
        damping: CGFloat,
        elapsed: CGFloat
    ) {
        let stiffness = pow(2 * .pi / response, 2)
        let friction = 4 * .pi * damping / response

        let limits = constraints?()
        func anchor(of camera: MapCamera) -> MapPoint {
            guard let limits else { return camera.center }
            return camera.mapPoint(fromViewPoint: limits.focusPoint, viewportSize: limits.viewportSize)
        }
        func makeCamera(anchoredAt point: MapPoint, logScale: CGFloat, rotation: CGFloat) -> MapCamera {
            guard let limits else { return MapCamera(center: point, logScale: logScale, rotation: rotation) }
            return MapCamera(
                placing: point,
                at: limits.focusPoint,
                viewportSize: limits.viewportSize,
                scale: exp(logScale),
                rotation: rotation
            )
        }

        var position = camera
        var velocity = velocity

        let substep: CGFloat = 1.0 / 240
        var remaining = elapsed
        while remaining > 0 {
            let dt = min(substep, remaining)
            remaining -= dt

            let goal = target ?? limits?.settled(position) ?? position

            func advance(_ value: CGFloat, _ goal: CGFloat, _ velocity: CGFloat) -> (CGFloat, CGFloat) {
                let acceleration = stiffness * (goal - value) - friction * velocity
                let newVelocity = velocity + acceleration * dt
                return (value + newVelocity * dt, newVelocity)
            }

            let from = anchor(of: position)
            let to = anchor(of: goal)
            let (x, vx) = advance(from.x, to.x, velocity.center.dx)
            let (y, vy) = advance(from.y, to.y, velocity.center.dy)
            let (z, vz) = advance(position.logScale, goal.logScale, velocity.logScale)
            let (r, vr) = advance(position.rotation, goal.rotation, velocity.rotation)

            position = makeCamera(anchoredAt: MapPoint(x: x, y: y), logScale: z, rotation: r)
            velocity = MapCameraVelocity(center: CGVector(dx: vx, dy: vy), logScale: vz, rotation: vr)
        }

        publish(position)

        let goal = target ?? limits?.settled(camera) ?? camera
        let from = anchor(of: camera)
        let to = anchor(of: goal)
        let offset = hypot((to.x - from.x) * camera.scale, (to.y - from.y) * camera.scale)
        let speed = hypot(velocity.center.dx, velocity.center.dy) * camera.scale
        let zoomOffset = abs(goal.logScale - camera.logScale)
        let rotationOffset = abs(goal.rotation - camera.rotation)

        if offset < 0.5, speed < restingSpeed, zoomOffset < 0.002, abs(velocity.logScale) < 0.01,
           rotationOffset < 0.002, abs(velocity.rotation) < 0.01 {
            publish(goal)
            finish()
            return
        }

        switch self.motion {
        case .flight:
            self.motion = .flight(target: goal, velocity: velocity, response: response, damping: damping)
        default:
            self.motion = .settle(velocity: velocity, response: response, damping: damping)
        }
    }

    private func publish(_ camera: MapCamera) {
        self.camera = camera
        onStep?(camera)
    }

    private func finish() {
        if let constraints = constraints?(), constraints.needsSettling(camera) {
            motion = .settle(velocity: .zero, response: settleResponse, damping: settleDamping)
            return
        }
        stop()
        onRest?()
    }
}
