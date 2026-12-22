import Foundation

nonisolated enum TeacherDirectoryCache {
    private static let fileManager = FileManager.default
    static let writeQueue = DispatchQueue(label: "TeacherDirectoryCache.write", qos: .utility)
    private static let listTTL: TimeInterval = 60 * 60 * 12
    private static let detailTTL: TimeInterval = 60 * 60 * 12
    private static let groupTeachersTTL: TimeInterval = 60 * 60 * 24
    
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
        
        let directory = baseURL.appendingPathComponent("teachers_cache_\(DemoModeStore.cacheNamespace)", isDirectory: true)
        
        if !fileManager.fileExists(atPath: directory.path) {
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        
        return directory
    }
    
    private static var teachersListURL: URL? {
        cacheDirectory?.appendingPathComponent("teachers_list_v2.json")
    }
    
    private static func teacherDetailsURL(for teacherID: Int) -> URL? {
        cacheDirectory?.appendingPathComponent("teacher_\(teacherID).json")
    }

    private static func groupTeachersURL(for groupID: Int) -> URL? {
        cacheDirectory?.appendingPathComponent("group_teachers_\(groupID).json")
    }

    static func saveGroupTeachers(_ links: [GroupTeacherLink], for groupID: Int) {
        writeQueue.async {
            save(links, to: groupTeachersURL(for: groupID))
        }
    }

    static func loadGroupTeachers(for groupID: Int) -> Snapshot<[GroupTeacherLink]>? {
        load([GroupTeacherLink].self, from: groupTeachersURL(for: groupID), ttl: groupTeachersTTL)
    }
    
    static func saveTeachers(_ teachers: [TeacherProfile]) {
        writeQueue.async {
            save(teachers.map(\.summarySnapshot), to: teachersListURL)
        }
    }
    
    static func loadTeachers() -> Snapshot<[TeacherProfile]>? {
        load([TeacherProfile].self, from: teachersListURL, ttl: listTTL)
    }
    
    static func saveTeacherDetails(_ teacher: TeacherProfile) {
        writeQueue.async {
            save(sanitizedTeacherDetails(from: teacher), to: teacherDetailsURL(for: teacher.id))
        }
    }
    
    static func loadTeacherDetails(for teacherID: Int) -> Snapshot<TeacherProfile>? {
        guard let snapshot = load(TeacherProfile.self, from: teacherDetailsURL(for: teacherID), ttl: detailTTL) else {
            return nil
        }

        return Snapshot(
            value: sanitizedTeacherDetails(from: snapshot.value),
            isExpired: snapshot.isExpired
        )
    }

    static func removeTeacherDetails(for teacherID: Int) {
        writeQueue.async {
            removeTeacherDetailsNow(for: teacherID)
        }
    }

    private static func removeTeacherDetailsNow(for teacherID: Int) {
        guard let url = teacherDetailsURL(for: teacherID),
              fileManager.fileExists(atPath: url.path) else {
            TeacherReviewTextCache.removeTexts(forTeacherID: teacherID)
            return
        }

        do {
            try fileManager.removeItem(at: url)
        } catch {
            print("[TeacherDirectoryCache] Failed to remove \(url.lastPathComponent): \(error)")
        }

        TeacherReviewTextCache.removeTexts(forTeacherID: teacherID)
    }

    static func removeAllTeacherDetails() {
        writeQueue.async {
            removeAllTeacherDetailsNow()
        }
    }

    private static func removeAllTeacherDetailsNow() {
        guard let directory = cacheDirectory else { return }

        do {
            let files = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            for file in files where file.lastPathComponent.hasPrefix("teacher_") {
                try? fileManager.removeItem(at: file)
            }
            TeacherReviewTextCache.removeAll()
        } catch {
            print("[TeacherDirectoryCache] Failed to clear teacher details cache: \(error)")
        }
    }

    private static func sanitizedTeacherDetails(from teacher: TeacherProfile) -> TeacherProfile {
        teacher.sanitizedReviews { key, fullText in
            TeacherReviewTextCache.saveText(fullText, forKey: key)
        }
    }
    
    private static func save<Value: Codable>(_ value: Value, to url: URL?) {
        guard let url else { return }
        
        do {
            let payload = CacheEnvelope(savedAt: Date(), value: value)
            let data = try JSONEncoder().encode(payload)
            try data.write(to: url, options: .atomic)
        } catch {
            print("[TeacherDirectoryCache] Failed to save \(url.lastPathComponent): \(error)")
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
            print("[TeacherDirectoryCache] Failed to load \(url.lastPathComponent): \(error)")
            return nil
        }
    }
}
