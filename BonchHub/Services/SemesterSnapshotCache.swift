import Foundation

struct SemesterSnapshotCache<Value: Codable> {
    struct Snapshot {
        let value: Value
        let savedAt: Date

        func age(at now: Date = Date()) -> TimeInterval { now.timeIntervalSince(savedAt) }
    }

    private struct Envelope: Codable {
        let savedAt: Date
        let value: Value
    }

    let filePrefix: String
    var maximumAge: TimeInterval = 60 * 60 * 24 * 30

    private var fileManager: FileManager { .default }

    private func url(forGroup groupId: Int) -> URL? {
        guard let base = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base.appendingPathComponent("\(filePrefix)_\(DemoModeStore.cacheNamespace)_\(groupId).json")
    }

    func save(_ value: Value, forGroup groupId: Int, at now: Date = Date()) {
        guard let url = url(forGroup: groupId) else { return }
        do {
            let data = try JSONEncoder().encode(Envelope(savedAt: now, value: value))
            try data.write(to: url, options: .atomic)
        } catch {
            print("[\(filePrefix)] Не удалось сохранить: \(error)")
        }
    }

    func load(forGroup groupId: Int, at now: Date = Date()) -> Snapshot? {
        guard let url = url(forGroup: groupId),
              let data = try? Data(contentsOf: url) else { return nil }
        do {
            let envelope = try JSONDecoder().decode(Envelope.self, from: data)
            guard now.timeIntervalSince(envelope.savedAt) < maximumAge else {
                try? fileManager.removeItem(at: url)
                return nil
            }
            return Snapshot(value: envelope.value, savedAt: envelope.savedAt)
        } catch {
            try? fileManager.removeItem(at: url)
            return nil
        }
    }
}
