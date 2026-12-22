import Foundation
import Combine
import UIKit

@MainActor
final class TeacherDayStatusStore: ObservableObject {
    @Published private(set) var statuses: [Int: TeacherListStatus] = [:]

    private static let freshness: TimeInterval = 15 * 60

    private let calendar = Calendar.currentRu
    private let usesMockData: Bool
    private var schedule: TeacherDaySchedule?
    private var demoTeacherIDs: [Int] = []
    private var fetchedAt: Date?
    private var loadTask: Task<Void, Never>?
    private var clockTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    init() {
        let isPreview = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
        usesMockData = DemoModeStore.isEnabled || isPreview

        if !usesMockData, let cached = TeacherDayStatusCache.load() {
            schedule = cached.schedule
            fetchedAt = cached.savedAt
        }
        recompute()
        observeClockChanges()
    }

    func status(for teacherID: Int) -> TeacherListStatus? {
        statuses[teacherID]
    }

    func load(forceRefresh: Bool = false, demoTeacherIDs: [Int] = []) async {
        if usesMockData {
            if !demoTeacherIDs.isEmpty {
                self.demoTeacherIDs = demoTeacherIDs
            }
            schedule = Self.demoSchedule(for: self.demoTeacherIDs, on: Date(), calendar: calendar)
            recompute()
            return
        }

        guard forceRefresh || needsRefresh(now: Date()) else { return }

        if let loadTask {
            await loadTask.value
            guard forceRefresh else { return }
        }

        let task = Task { await fetch() }
        loadTask = task
        await task.value
        if loadTask == task {
            loadTask = nil
        }
    }

    private func needsRefresh(now: Date) -> Bool {
        guard let schedule, let fetchedAt,
              calendar.isDate(schedule.day, inSameDayAs: now) else { return true }
        return now.timeIntervalSince(fetchedAt) > Self.freshness
    }

    private func fetch() async {
        let day = calendar.startOfDay(for: Date())
        do {
            let response = try await TeacherDirectoryService.shared.fetchTeachersDay(day)
            guard let fresh = TeacherDaySchedule.make(from: response, calendar: calendar),
                  calendar.isDate(fresh.day, inSameDayAs: day) else {
                return
            }
            schedule = fresh
            fetchedAt = Date()
            TeacherDayStatusCache.save(fresh, savedAt: fetchedAt ?? Date())
            recompute()
        } catch {
            guard !error.isCancellation else { return }
            print("[TeacherDayStatusStore] Failed to load teachers day: \(error)")
        }
    }

    private func recompute() {
        let now = Date()
        let slots = currentSlots(now: now)

        var fresh: [Int: TeacherListStatus] = [:]
        for (teacherID, teacherSlots) in slots {
            if let status = TeacherListStatus.make(teacherSlots, now: now, calendar: calendar) {
                fresh[teacherID] = status
            }
        }
        if fresh != statuses {
            statuses = fresh
        }

        let allSlots = slots.values.flatMap { $0 }
        scheduleWakeUp(at: TeacherAvailability.nextChange(after: now, in: allSlots, calendar: calendar))
    }

    private func currentSlots(now: Date) -> [Int: [TeacherDaySlot]] {
        guard let schedule, calendar.isDate(schedule.day, inSameDayAs: now) else { return [:] }
        return schedule.slotsByTeacher
    }

    private func scheduleWakeUp(at date: Date?) {
        clockTask?.cancel()
        guard let date else { return }

        clockTask = Task { [weak self] in
            let delay = max(date.timeIntervalSinceNow, 0) + 0.5
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.clockDidTick()
        }
    }

    private func clockDidTick() {
        let crossedMidnight = schedule.map { !calendar.isDate($0.day, inSameDayAs: Date()) } ?? false
        recompute()
        if crossedMidnight {
            Task { await load() }
        }
    }

    private func observeClockChanges() {
        let center = NotificationCenter.default
        Publishers.Merge(
            center.publisher(for: UIApplication.significantTimeChangeNotification),
            center.publisher(for: UIApplication.willEnterForegroundNotification)
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _ in
            guard let self else { return }
            self.recompute()
            Task { await self.load() }
        }
        .store(in: &cancellables)
    }

    private static func demoSchedule(for teacherIDs: [Int], on now: Date, calendar: Calendar) -> TeacherDaySchedule {
        let day = calendar.startOfDay(for: now)
        var slots: [Int: [TeacherDaySlot]] = [:]
        for teacherID in teacherIDs {
            let today = TeacherLessonsMockStore.lessons(forTeacherID: teacherID)
                .filter { calendar.isDate($0.date, inSameDayAs: day) }
                .map {
                    TeacherDaySlot(
                        date: $0.date,
                        startTime: $0.startTime,
                        endTime: $0.endTime,
                        type: $0.type,
                        rooms: $0.rooms
                    )
                }
            if !today.isEmpty {
                slots[teacherID] = today
            }
        }
        return TeacherDaySchedule(day: day, slotsByTeacher: slots)
    }
}

private enum TeacherDayStatusCache {
    struct Envelope: Codable {
        let savedAt: Date
        let schedule: TeacherDaySchedule
    }

    private static var url: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("teacher_day_status_v1_\(DemoModeStore.cacheNamespace).json")
    }

    static func load() -> Envelope? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Envelope.self, from: data)
    }

    static func save(_ schedule: TeacherDaySchedule, savedAt: Date) {
        guard let url else { return }
        do {
            let data = try JSONEncoder().encode(Envelope(savedAt: savedAt, schedule: schedule))
            try data.write(to: url, options: .atomic)
        } catch {
            print("[TeacherDayStatusCache] Failed to save: \(error)")
        }
    }
}
