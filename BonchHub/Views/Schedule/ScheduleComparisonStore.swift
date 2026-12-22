import Foundation
import Combine

@MainActor
final class ScheduleComparisonStore: ObservableObject {
    static let limit = 3
    static let storageKey = "comparedGroups"
    static let hiddenStorageKey = "comparedGroupsHidden"

    enum WeekState: Equatable {
        case loading
        case loaded([Date: [Lesson]])
        case failed
    }

    @Published private(set) var groups: [GroupResponse] = []
    @Published private(set) var weekStates: [String: WeekState] = [:]
    @Published private(set) var hiddenGroupIDs: Set<String> = []

    var isActive: Bool { !groups.isEmpty }
    var visibleGroups: [GroupResponse] { groups.filter { !hiddenGroupIDs.contains($0.group_id) } }
    var isFull: Bool { groups.count >= Self.limit }
    var failedGroups: [GroupResponse] { groups.filter { weekStates[$0.group_id] == .failed } }

    func contains(_ groupID: String) -> Bool {
        groups.contains { $0.group_id == groupID }
    }

    private let repository = ScheduleRepository()
    private let calendar = Calendar.currentRu
    private var weekStart: Date?
    private var tasks: [String: Task<Void, Never>] = [:]

    private static let freshness: TimeInterval = 15 * 60

    private struct MemoryEntry {
        let days: [Date: [Lesson]]
        let fetchedAt: Date
    }

    private var memory: [String: MemoryEntry] = [:]

    init() {
        restore()
    }

    func restore() {
        cancelAll()
        memory = [:]
        weekStates = [:]

        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode([GroupResponse].self, from: data) {
            groups = Array(saved.prefix(Self.limit))
        } else {
            groups = []
        }
        let hidden = UserDefaults.standard.stringArray(forKey: Self.hiddenStorageKey) ?? []
        hiddenGroupIDs = Set(hidden).intersection(groups.map(\.group_id))
        refresh()
    }

    func add(_ group: GroupResponse) {
        guard !contains(group.group_id), !isFull else { return }
        groups.append(group)
        persist()
        refresh()
    }

    func remove(_ groupID: String) {
        guard contains(groupID) else { return }
        groups.removeAll { $0.group_id == groupID }
        hiddenGroupIDs.remove(groupID)
        tasks[groupID]?.cancel()
        tasks[groupID] = nil
        weekStates[groupID] = nil
        persist()
    }

    func clear() {
        guard isActive else { return }
        cancelAll()
        groups = []
        hiddenGroupIDs = []
        weekStates = [:]
        persist()
    }

    func toggleVisibility(_ groupID: String) {
        guard contains(groupID) else { return }
        if hiddenGroupIDs.contains(groupID) {
            hiddenGroupIDs.remove(groupID)
        } else {
            hiddenGroupIDs.insert(groupID)
        }
        persist()
    }

    private func persist() {
        if hiddenGroupIDs.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.hiddenStorageKey)
        } else {
            UserDefaults.standard.set(hiddenGroupIDs.sorted(), forKey: Self.hiddenStorageKey)
        }
        if groups.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.storageKey)
        } else if let data = try? JSONEncoder().encode(groups) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    func show(weekStart: Date) {
        if self.weekStart != weekStart {
            cancelAll()
            self.weekStart = weekStart
        }
        refresh()
    }

    func retryFailed() {
        for group in failedGroups {
            memory[memoryKey(group.group_id)] = nil
        }
        refresh()
    }

    private func refresh() {
        guard let weekStart else { return }

        for group in groups {
            let groupID = group.group_id
            guard tasks[groupID] == nil else { continue }

            let key = memoryKey(groupID)
            if let entry = memory[key] {
                setState(.loaded(entry.days), for: groupID)
                if Date().timeIntervalSince(entry.fetchedAt) < Self.freshness { continue }
            } else if weekStates[groupID] == nil || weekStates[groupID] == .failed {
                setState(.loading, for: groupID)
            }

            tasks[groupID] = Task { [weak self, repository] in
                let cached = await Self.loadDisk(groupID: groupID, weekStart: weekStart)
                guard !Task.isCancelled, let self else { return }
                if let cached, self.memory[key] == nil {
                    self.apply(cached, fetchedAt: .distantPast, groupID: groupID, key: key)
                }

                do {
                    let lessons = try await repository.fetchLatestLessons(groupId: groupID, weekStart: weekStart)
                    guard !Task.isCancelled else { return }
                    self.apply(lessons, fetchedAt: Date(), groupID: groupID, key: key)
                    if lessons != cached {
                        await Self.saveDisk(lessons, groupID: groupID, weekStart: weekStart)
                    }
                } catch {
                    guard !Task.isCancelled, !error.isCancellation else { return }
                    if self.memory[key] == nil {
                        self.setState(.failed, for: groupID)
                    }
                }
                self.tasks[groupID] = nil
            }
        }
    }

    private func apply(_ lessons: [Lesson], fetchedAt: Date, groupID: String, key: String) {
        let days = Dictionary(grouping: lessons) { calendar.startOfDay(for: $0.date) }
            .mapValues { $0.sorted(by: Lesson.isOrderedBefore) }
        memory[key] = MemoryEntry(days: days, fetchedAt: fetchedAt)
        guard contains(groupID) else { return }
        setState(.loaded(days), for: groupID)
    }

    private func setState(_ state: WeekState, for groupID: String) {
        if weekStates[groupID] != state {
            weekStates[groupID] = state
        }
    }

    private func cancelAll() {
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
    }

    private func memoryKey(_ groupID: String) -> String {
        "\(groupID)|\(weekStart.map { Formatters.serverDate.string(from: $0) } ?? "")"
    }

    func timeline(_ day: Date, own: GroupResponse?, ownLessons: [Lesson]) -> ComparisonTimeline? {
        guard let own else { return nil }
        let groups = timelineGroups(on: day)
        guard !groups.isEmpty else { return nil }

        return ComparisonTimeline(
            ownID: own.group_id,
            own: ownLessons.map(Self.pair),
            groups: groups,
            calendar: calendar
        )
    }

    func daySlots(_ day: Date, own: GroupResponse?, ownLessons: [Lesson]) -> ComparisonDaySlots? {
        guard let own else { return nil }
        let groups = timelineGroups(on: day)
        guard !groups.isEmpty else { return nil }

        return ComparisonDaySlots(
            ownID: own.group_id,
            own: ownLessons.map(Self.pair),
            groups: groups,
            calendar: calendar
        )
    }

    private func timelineGroups(on day: Date) -> [ComparisonTimeline.Group] {
        let day = calendar.startOfDay(for: day)
        return visibleGroups.map { group -> ComparisonTimeline.Group in
            let state: ComparisonTimeline.GroupDay
            switch weekStates[group.group_id] {
            case .loaded(let days): state = .loaded((days[day] ?? []).map(Self.pair))
            case .failed: state = .failed
            case .loading, nil: state = .loading
            }
            return ComparisonTimeline.Group(id: group.group_id, name: group.group_name, day: state)
        }
    }

    func concurrent(with lesson: Lesson) -> [ComparisonTimeline.Concurrent]? {
        let own = Self.pair(lesson)
        guard own.interval != nil else { return nil }
        let groups = timelineGroups(on: lesson.date)
        guard !groups.isEmpty else { return nil }
        return groups.map { ComparisonTimeline.concurrent(of: $0, with: own, calendar: calendar) }
    }

    func colorIndex(of groupID: String) -> Int {
        groups.firstIndex { $0.group_id == groupID } ?? 0
    }

    private static func pair(_ lesson: Lesson) -> ComparisonTimeline.Pair {
        ComparisonTimeline.Pair(
            id: lesson.id,
            start: lesson.fullStartDate,
            end: lesson.fullEndDate,
            subject: lesson.subject,
            room: lesson.room.formattedRoom,
            number: lesson.number
        )
    }

    private nonisolated static func diskURL(groupID: String, weekStart: Date) -> URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let directory = caches.appendingPathComponent(
            "schedule_comparison_\(DemoModeStore.cacheNamespace)",
            isDirectory: true
        )
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let week = Int(weekStart.timeIntervalSince1970)
        return directory.appendingPathComponent("\(groupID)_\(week).json")
    }

    private nonisolated static func loadDisk(groupID: String, weekStart: Date) async -> [Lesson]? {
        await Task.detached(priority: .utility) {
            guard let url = diskURL(groupID: groupID, weekStart: weekStart),
                  let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode([Lesson].self, from: data)
        }.value
    }

    private nonisolated static func saveDisk(_ lessons: [Lesson], groupID: String, weekStart: Date) async {
        await Task.detached(priority: .utility) {
            guard let url = diskURL(groupID: groupID, weekStart: weekStart),
                  let data = try? JSONEncoder().encode(lessons) else { return }
            try? data.write(to: url, options: .atomic)
        }.value
    }
}
