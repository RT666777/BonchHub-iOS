import UIKit
import simd

@MainActor
final class ProfileCardLightSource {
    static let shared = ProfileCardLightSource()

    var rotation: SIMD3<Double> { follower.rotation }

    private let listeners = NSHashTable<AnyObject>.weakObjects()

    private var follower = ProfileCardTilt.LightFollower()
    private var target: SIMD3<Double> = .zero
    private var displayLink: CADisplayLink?
    private var lastTick: CFTimeInterval = 0

    private var motionToken: UUID?
    private var isAppActive = UIApplication.shared.applicationState == .active
    private var observers: [any NSObjectProtocol] = []

    private init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.setAppActive(false) }
        })
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.setAppActive(true) }
        })
    }

    func addListener(_ listener: ProfileCardTiltController) {
        guard !listeners.contains(listener) else { return }
        listeners.add(listener)
        updateRunning()
    }

    func removeListener(_ listener: ProfileCardTiltController) {
        guard listeners.contains(listener) else { return }
        listeners.remove(listener)
        updateRunning()
    }

    private func setAppActive(_ active: Bool) {
        guard isAppActive != active else { return }
        isAppActive = active
        updateRunning()
    }

    private func updateRunning() {
        let needed = listeners.count > 0 && isAppActive
        if needed {
            startMotion()
        } else {
            stopMotion()
            receive(.zero)
        }
    }

    private func startMotion() {
        guard motionToken == nil else { return }
        let filter = MotionFilter()
        motionToken = DeviceTiltSource.shared.subscribe { rotation, delta in
            guard let sample = filter.ingest(rotation, deltaTime: delta) else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { ProfileCardLightSource.shared.receive(sample) }
            }
        }
    }

    private func stopMotion() {
        guard let token = motionToken else { return }
        DeviceTiltSource.shared.unsubscribe(token)
        motionToken = nil
    }

    private func receive(_ rotation: SIMD3<Double>) {
        guard rotation != target || follower.rotation != rotation else { return }
        target = rotation
        startTicking()
    }

    private func startTicking() {
        guard displayLink == nil else { return }
        lastTick = 0
        let link = CADisplayLink(target: TickTarget(self), selector: #selector(TickTarget.tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopTicking() {
        displayLink?.invalidate()
        displayLink = nil
    }

    fileprivate func tick(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        let delta = lastTick > 0 ? max(0, now - lastTick) : now - link.timestamp
        lastTick = now

        let before = follower.rotation
        let isMoving = follower.step(toward: target, deltaTime: delta)
        if follower.rotation != before {
            for case let listener as ProfileCardTiltController in listeners.allObjects {
                listener.lightDidChange()
            }
        }
        if !isMoving { stopTicking() }
    }

    private final class TickTarget: NSObject {
        weak var owner: ProfileCardLightSource?
        init(_ owner: ProfileCardLightSource) { self.owner = owner }

        @objc func tick(_ link: CADisplayLink) {
            guard let owner else { return link.invalidate() }
            owner.tick(link)
        }
    }

}

private nonisolated final class MotionFilter: @unchecked Sendable {
    private var orientation = ProfileCardTilt.Orientation()
    private var sent: SIMD3<Double> = .zero

    func ingest(_ rotation: ProfileCardTilt.Rotation, deltaTime: TimeInterval) -> SIMD3<Double>? {
        orientation.ingest(rotation, deltaTime: deltaTime)
        let vector = orientation.vector
        guard simd_length(vector - sent) >= ProfileCardTilt.lightDeadband else { return nil }
        sent = vector
        return vector
    }
}
