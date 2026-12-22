import Foundation
import OSLog

nonisolated final class UserMessagingLocalStore: @unchecked Sendable {
    static let shared = UserMessagingLocalStore()

    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "BonchHub",
        category: "messaging.legacyStore"
    )

    private let fileManager = FileManager.default
    private let defaults = UserDefaults.standard
    private let lock = NSLock()

    private var baseDirectory: URL? {
        guard let directory = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }

        return directory
            .appendingPathComponent("UserMessaging", isDirectory: true)
            .appendingPathComponent(DemoModeStore.cacheNamespace, isDirectory: true)
    }

    func loadSnapshot(for userId: String) -> UserMessagingSnapshot? {
        lock.lock()
        defer { lock.unlock() }

        guard let url = snapshotURL(for: userId),
              let data = try? Data(contentsOf: url) else {
            let cursor = defaults.integer(forKey: cursorDefaultsKey(for: userId))
            guard cursor > 0 else { return nil }
            return UserMessagingSnapshot(
                chats: [],
                draftChatsByPeerUserId: [:],
                messagesByChat: [:],
                paginationByChat: [:],
                pendingOperations: [],
                syncState: MessagingSyncState(cursor: cursor, connectionState: .disconnected, hydratedUserId: userId)
            )
        }

        do {
            var snapshot = try JSONDecoder().decode(UserMessagingSnapshot.self, from: data)
            let cursor = defaults.integer(forKey: cursorDefaultsKey(for: userId))
            if cursor > snapshot.syncState.cursor {
                snapshot.syncState.cursor = cursor
            }
            snapshot.syncState.hydratedUserId = userId
            return snapshot
        } catch {
            Self.logger.error("Failed to decode legacy snapshot: \(String(describing: error), privacy: .public)")
            try? fileManager.removeItem(at: url)
            return nil
        }
    }

    func clearSnapshot(for userId: String) {
        lock.lock()
        defer { lock.unlock() }

        if let url = snapshotURL(for: userId) {
            try? fileManager.removeItem(at: url)
        }
        defaults.removeObject(forKey: cursorDefaultsKey(for: userId))
    }

    private func snapshotURL(for userId: String) -> URL? {
        baseDirectory?.appendingPathComponent("snapshot_\(safeKey(for: userId)).json")
    }

    private func cursorDefaultsKey(for userId: String) -> String {
        "user_messaging_cursor_\(DemoModeStore.cacheNamespace)_\(safeKey(for: userId))"
    }

    private func safeKey(for rawValue: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let transformed = rawValue.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let key = String(transformed)
        return key.isEmpty ? "default" : key
    }
}
