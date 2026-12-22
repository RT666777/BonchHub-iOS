import Combine
import Foundation

@MainActor
final class SemesterScheduleStore: ObservableObject {
    static let shared = SemesterScheduleStore()

    @Published private(set) var schedule: SemesterSchedule?

    static let refreshAfter: TimeInterval = 30 * 60

    static let notCollectedRecheckAfter: TimeInterval = 60

    private let cache = SemesterSnapshotCache<SemesterScheduleResponse>(filePrefix: "semester_schedule")
    private let service = ScheduleService()

    private var owner: Owner?
    private(set) var fetchedAt: Date?
    private var loadTask: Task<Void, Never>?

    private struct Owner: Equatable {
        let groupId: Int
        let namespace: String
    }

    private init() {}

    func load(groupId: Int, now: Date = Date()) {
        let owner = Owner(groupId: groupId, namespace: DemoModeStore.cacheNamespace)

        if self.owner != owner {
            self.owner = owner
            loadTask?.cancel()
            loadTask = nil
            schedule = nil
            fetchedAt = nil

            if let cached = cache.load(forGroup: groupId, at: now) {
                adopt(cached.value, fetchedAt: cached.savedAt)
            }
        }

        let isStale = fetchedAt.map { now.timeIntervalSince($0) >= Self.refreshAfter } ?? true
        let hasEnded = schedule?.hasEnded(at: now) ?? false
        guard isStale || hasEnded else { return }

        refresh(owner)
    }

    func recheckIfNotCollected(weekContaining date: Date, now: Date = Date()) {
        guard let owner, let schedule,
              schedule.state(forWeekContaining: date) == .notCollected else { return }

        if let fetchedAt, now.timeIntervalSince(fetchedAt) < Self.notCollectedRecheckAfter {
            return
        }

        refresh(owner)
    }

    private func refresh(_ owner: Owner) {
        guard loadTask == nil else { return }

        loadTask = Task { [service, cache] in
            defer {
                if self.owner == owner {
                    loadTask = nil
                }
            }

            do {
                let response = try await service.fetchSemesterSchedule(groupId: owner.groupId)
                guard !Task.isCancelled, self.owner == owner else { return }

                let now = Date()
                cache.save(response, forGroup: owner.groupId, at: now)
                adopt(response, fetchedAt: now)
            } catch {
                guard !error.isCancellation else { return }
                print("[SemesterSchedule] Снимок семестра не загрузился: \(error)")
            }
        }
    }

    private func adopt(_ response: SemesterScheduleResponse, fetchedAt: Date) {
        guard response.groupId == owner?.groupId else { return }
        schedule = SemesterSchedule(response: response)
        self.fetchedAt = fetchedAt
        CalendarSyncService.shared.scheduleUpdate()
    }
}
