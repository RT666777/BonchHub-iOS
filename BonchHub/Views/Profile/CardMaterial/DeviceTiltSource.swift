import CoreMotion
import Foundation

nonisolated final class DeviceTiltSource: @unchecked Sendable {
    static let shared = DeviceTiltSource()

    typealias Handler = @Sendable (ProfileCardTilt.Rotation, TimeInterval) -> Void

    var isAvailable: Bool { manager.isDeviceMotionAvailable }

    private let manager = CMMotionManager()
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "DeviceTiltSource"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInteractive
        return queue
    }()
    private let lock = NSLock()
    private var handlers: [UUID: Handler] = [:]
    private var lastTimestamp: TimeInterval = 0

    private init() {
        manager.deviceMotionUpdateInterval = 1.0 / 60.0
    }

    func subscribe(_ handler: @escaping Handler) -> UUID? {
        guard isAvailable else { return nil }
        let token = UUID()
        let isFirst = lock.withLock {
            handlers[token] = handler
            return handlers.count == 1
        }
        if isFirst { start() }
        return token
    }

    func unsubscribe(_ token: UUID) {
        let isLast = lock.withLock {
            guard handlers.removeValue(forKey: token) != nil else { return false }
            return handlers.isEmpty
        }
        if isLast { manager.stopDeviceMotionUpdates() }
    }

    private func start() {
        queue.addOperation { [weak self] in self?.lastTimestamp = 0 }
        manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, _ in
            guard let self, let motion else { return }
            let delta = self.lastTimestamp > 0 ? motion.timestamp - self.lastTimestamp : 0
            self.lastTimestamp = motion.timestamp
            let rate = motion.rotationRate
            let rotation = ProfileCardTilt.Rotation(x: rate.x, y: rate.y, z: rate.z)
            let current = self.lock.withLock { Array(self.handlers.values) }
            for handler in current { handler(rotation, delta) }
        }
    }
}
