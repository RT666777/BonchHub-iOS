import Foundation

enum TeacherScheduleCache {
    private static let fileManager = FileManager.default
    private static let ttl: TimeInterval = 60 * 60 * 12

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
            "teacher_schedule_cache_\(DemoModeStore.cacheNamespace)",
            isDirectory: true
        )

        if !fileManager.fileExists(atPath: directory.path) {
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        return directory
    }

    private static func lessonsURL(for teacherID: Int) -> URL? {
        cacheDirectory?.appendingPathComponent("teacher_schedule_v2_\(teacherID).json")
    }

    private static func legacyLessonsURL(for teacherID: Int) -> URL? {
        cacheDirectory?.appendingPathComponent("teacher_schedule_\(teacherID).json")
    }

    static func saveLessons(_ lessons: [TeacherLesson], for teacherID: Int) {
        save(lessons, to: lessonsURL(for: teacherID))

        if let legacyURL = legacyLessonsURL(for: teacherID) {
            try? fileManager.removeItem(at: legacyURL)
        }
    }

    static func loadLessons(for teacherID: Int) -> Snapshot<[TeacherLesson]>? {
        load([TeacherLesson].self, from: lessonsURL(for: teacherID), ttl: ttl)
    }

    private static func save<Value: Codable>(_ value: Value, to url: URL?) {
        guard let url else { return }

        do {
            let payload = CacheEnvelope(savedAt: Date(), value: value)
            let data = try JSONEncoder().encode(payload)
            try data.write(to: url, options: .atomic)
        } catch {
            print("[TeacherScheduleCache] Failed to save \(url.lastPathComponent): \(error)")
        }
    }

    private static func load<Value: Codable>(_ type: Value.Type, from url: URL?, ttl: TimeInterval) -> Snapshot<Value>? {
        guard let url,
              fileManager.fileExists(atPath: url.path) else {
            return nil
        }

        do {
            let data = try Data(contentsOf: url)
            let envelope = try JSONDecoder().decode(CacheEnvelope<Value>.self, from: data)
            let isExpired = Date().timeIntervalSince(envelope.savedAt) > ttl
            return Snapshot(value: envelope.value, isExpired: isExpired)
        } catch {
            print("[TeacherScheduleCache] Failed to load \(url.lastPathComponent): \(error)")
            return nil
        }
    }
}
