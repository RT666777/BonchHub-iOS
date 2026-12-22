import Foundation

enum DemoModerationStore {
    nonisolated private enum Keys {
        static let blockedUserIds = "demoModeBlockedUserIds"
        static let mutedUserIds = "demoModeMutedUserIds"
    }

    nonisolated static var blockedUserIds: Set<String> {
        userIds(forKey: Keys.blockedUserIds)
    }

    nonisolated static func setBlocked(_ isBlocked: Bool, userId: String) {
        setMembership(isBlocked, of: userId, forKey: Keys.blockedUserIds)
    }

    nonisolated static var mutedUserIds: Set<String> {
        userIds(forKey: Keys.mutedUserIds)
    }

    nonisolated static func setMuted(_ isMuted: Bool, userId: String) {
        setMembership(isMuted, of: userId, forKey: Keys.mutedUserIds)
    }

    nonisolated static func clear() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: Keys.blockedUserIds)
        defaults.removeObject(forKey: Keys.mutedUserIds)
    }

    nonisolated private static func userIds(forKey key: String) -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
    }

    nonisolated private static func setMembership(_ isMember: Bool, of userId: String, forKey key: String) {
        var ids = userIds(forKey: key)

        if isMember {
            ids.insert(userId)
        } else {
            ids.remove(userId)
        }

        UserDefaults.standard.set(Array(ids), forKey: key)
    }
}
