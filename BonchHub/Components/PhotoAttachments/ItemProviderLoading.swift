import Foundation

nonisolated enum ItemProviderLoading {
    static let stallTimeout: TimeInterval = 20

    static func load<T: Sendable>(
        stalled: T,
        _ start: (_ finish: @escaping @Sendable (T) -> Void) -> Progress
    ) async -> T {
        await withCheckedContinuation { continuation in
            let gate = LoadGate(continuation: continuation)
            let progress = start { gate.finish($0) }
            gate.watch(progress, stalledValue: stalled, timeout: stallTimeout)
        }
    }
}

nonisolated private final class LoadGate<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?
    private var timer: DispatchSourceTimer?
    private var progress: Progress?
    private var lastCompleted: Int64 = -1
    private var lastChange = Date()

    init(continuation: CheckedContinuation<T, Never>) {
        self.continuation = continuation
    }

    func finish(_ value: T) {
        lock.lock()
        let pending = continuation
        continuation = nil
        let watchdog = timer
        timer = nil
        progress = nil
        lock.unlock()
        watchdog?.cancel()
        pending?.resume(returning: value)
    }

    func watch(_ progress: Progress, stalledValue: T, timeout: TimeInterval) {
        lock.lock()
        guard continuation != nil else {
            lock.unlock()
            return
        }
        self.progress = progress
        lastCompleted = progress.completedUnitCount
        lastChange = Date()
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        self.timer = timer
        lock.unlock()

        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in
            self?.check(stalledValue: stalledValue, timeout: timeout)
        }
        timer.resume()
    }

    private func check(stalledValue: T, timeout: TimeInterval) {
        lock.lock()
        guard continuation != nil, let progress else {
            lock.unlock()
            return
        }
        if progress.isFinished {
            lastChange = Date()
            lock.unlock()
            return
        }
        let completed = progress.completedUnitCount
        if completed != lastCompleted {
            lastCompleted = completed
            lastChange = Date()
            lock.unlock()
            return
        }
        let isStalled = Date().timeIntervalSince(lastChange) >= timeout
        lock.unlock()
        guard isStalled else { return }
        progress.cancel()
        finish(stalledValue)
    }
}
