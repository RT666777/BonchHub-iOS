import Foundation

enum PublicUsersDirectoryCache {
    private static let fileManager = FileManager.default
    static let ttl: TimeInterval = 60 * 30

    struct Snapshot<Value> {
        let value: Value
        let savedAt: Date

        var isExpired: Bool {
            Date().timeIntervalSince(savedAt) > PublicUsersDirectoryCache.ttl
        }
    }

    nonisolated private struct CacheEnvelope<Value: Codable>: Codable {
        let savedAt: Date
        let value: Value
    }

    nonisolated struct DirectoryState: Codable {
        let users: [PublicUserResponse]
        let currentPage: Int
        let hasMorePages: Bool
        let activeQuery: String?
    }

    private static var cacheURL: URL? {
        guard let baseURL = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }

        let directory = baseURL.appendingPathComponent("public_users_cache_\(DemoModeStore.cacheNamespace)", isDirectory: true)
        if !fileManager.fileExists(atPath: directory.path) {
            try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        return directory.appendingPathComponent("public_users_directory.json")
    }

    private static let writeQueue = DispatchQueue(
        label: "PublicUsersDirectoryCache.write",
        qos: .utility
    )

    static func save(_ state: DirectoryState) {
        guard let url = cacheURL else { return }
        let payload = CacheEnvelope(savedAt: Date(), value: state)

        writeQueue.async {
            do {
                let data = try JSONEncoder().encode(payload)
                try data.write(to: url, options: .atomic)
            } catch {
                print("[PublicUsersDirectoryCache] Failed to save cache: \(error)")
            }
        }
    }

    static func load() -> Snapshot<DirectoryState>? {
        guard let url = cacheURL,
              fileManager.fileExists(atPath: url.path) else {
            return nil
        }

        do {
            let data = try Data(contentsOf: url)
            let payload = try JSONDecoder().decode(CacheEnvelope<DirectoryState>.self, from: data)
            return Snapshot(value: payload.value, savedAt: payload.savedAt)
        } catch {
            print("[PublicUsersDirectoryCache] Failed to load cache: \(error)")
            return nil
        }
    }
}
