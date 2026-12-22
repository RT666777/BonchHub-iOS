import Foundation

enum ScheduleChangesCache {
    
    private static let fileManager = FileManager.default
    
    private static var cacheDirectory: URL? {
        fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
    }
    
    private static func cacheFileURL(forGroup groupId: Int) -> URL? {
        cacheDirectory?.appendingPathComponent("schedule_changes_\(groupId).json")
    }

    static func save(items: [ScheduleChangeItem], forGroup groupId: Int) {
        guard let url = cacheFileURL(forGroup: groupId) else { return }
        do {
            let data = try JSONEncoder().encode(items)
            try data.write(to: url, options: .atomic)
        } catch {
            print("[ScheduleChangesCache] Failed to save: \(error)")
        }
    }

    static func load(forGroup groupId: Int) -> [ScheduleChangeItem]? {
        guard let url = cacheFileURL(forGroup: groupId),
              fileManager.fileExists(atPath: url.path) else { return nil }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode([ScheduleChangeItem].self, from: data)
        } catch {
            print("[ScheduleChangesCache] Failed to load: \(error)")
            return nil
        }
    }
}
