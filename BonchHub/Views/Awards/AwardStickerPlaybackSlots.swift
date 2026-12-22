import Foundation

@MainActor
final class AwardStickerPlaybackSlots {
    static let shared = AwardStickerPlaybackSlots(limit: 6)

    nonisolated final class Lease: Sendable {
        private let slots: AwardStickerPlaybackSlots

        fileprivate init(slots: AwardStickerPlaybackSlots) {
            self.slots = slots
        }

        deinit {
            let slots = slots
            Task { @MainActor in slots.release() }
        }
    }

    private let limit: Int
    private var inUse = 0
    private var waiters: [(id: UUID, continuation: CheckedContinuation<Bool, Never>)] = []

    init(limit: Int) {
        self.limit = limit
    }

    func acquire() async -> Lease? {
        await acquireSlot() ? Lease(slots: self) : nil
    }

    private func acquireSlot() async -> Bool {
        guard !Task.isCancelled else { return false }
        if inUse < limit {
            inUse += 1
            return true
        }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                waiters.append((id, continuation))
            }
        } onCancel: {
            Task { @MainActor in self.cancelWaiter(id) }
        }
    }

    private func release() {
        if waiters.isEmpty {
            inUse = max(0, inUse - 1)
        } else {
            waiters.removeFirst().continuation.resume(returning: true)
        }
    }

    private func cancelWaiter(_ id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(returning: false)
    }
}
