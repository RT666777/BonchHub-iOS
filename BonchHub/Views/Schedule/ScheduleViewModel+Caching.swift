import Foundation

enum AttendanceMarksCache {
    private static let fileManager = FileManager.default
    private static let ttl: TimeInterval = 60 * 10

    struct Snapshot<Value> {
        let value: Value
        let isExpired: Bool
    }

    private struct CacheEnvelope<Value: Codable>: Codable {
        let savedAt: Date
        let value: Value
    }

    private static var cacheDirectory: URL? {
        guard let baseURL = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }

        let directory = baseURL.appendingPathComponent(
            "attendance_marks_cache_\(DemoModeStore.cacheNamespace)",
            isDirectory: true
        )

        if !fileManager.fileExists(atPath: directory.path) {
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        return directory
    }

    private static func marksURL(for userId: String, weekStart: String) -> URL? {
        cacheDirectory?.appendingPathComponent("attendance_marks_\(userId)_\(weekStart).json")
    }

    static func save(_ marks: [AttendanceMarkEntry], for userId: String, weekStart: String) {
        guard let url = marksURL(for: userId, weekStart: weekStart) else { return }

        do {
            let payload = CacheEnvelope(savedAt: Date(), value: marks)
            let data = try JSONEncoder().encode(payload)
            try data.write(to: url, options: .atomic)
        } catch {
            print("[AttendanceMarksCache] Failed to save \(url.lastPathComponent): \(error)")
        }
    }

    static func load(for userId: String, weekStart: String) -> Snapshot<[AttendanceMarkEntry]>? {
        guard let url = marksURL(for: userId, weekStart: weekStart),
              fileManager.fileExists(atPath: url.path) else {
            return nil
        }

        do {
            let data = try Data(contentsOf: url)
            let envelope = try JSONDecoder().decode(CacheEnvelope<[AttendanceMarkEntry]>.self, from: data)
            let isExpired = Date().timeIntervalSince(envelope.savedAt) > ttl
            return Snapshot(value: envelope.value, isExpired: isExpired)
        } catch {
            print("[AttendanceMarksCache] Failed to load \(url.lastPathComponent): \(error)")
            return nil
        }
    }
}

extension ScheduleViewModel {
    
    func saveToCache(_ lessons: [Lesson], for date: Date) {
        let manager = SharedScheduleManager()
        manager.saveSchedule(lessons, for: date)
        LessonReminderScheduler.shared.scheduleUpdate()
        CalendarSyncService.shared.scheduleUpdate()
    }
    
    func loadFromCache(for date: Date) -> [Lesson]? {
        let manager = SharedScheduleManager()
        return manager.loadSchedule(for: date)
    }

    func weekStartString(for date: Date) -> String? {
        guard let weekStart = calendar.dateInterval(of: .weekOfYear, for: date)?.start else {
            return nil
        }

        return Formatters.serverDate.string(from: weekStart)
    }
}
