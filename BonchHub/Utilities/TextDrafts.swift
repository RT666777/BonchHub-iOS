import Foundation

enum TextDrafts {
    struct Key: Hashable {
        fileprivate let rawValue: String
    }

    private static let prefix = "textDrafts."
    private static let lifetime: TimeInterval = 30 * 24 * 60 * 60

    private static var defaults: UserDefaults { .standard }

    static func key(_ scope: String) -> Key? {
        guard let owner = ownerPrefix else { return nil }
        return Key(rawValue: owner + scope)
    }

    static func text(for key: Key?) -> String {
        guard let key,
              let entry = defaults.dictionary(forKey: key.rawValue),
              let text = entry["text"] as? String else { return "" }
        if let savedAt = entry["savedAt"] as? Date, Date().timeIntervalSince(savedAt) > lifetime {
            defaults.removeObject(forKey: key.rawValue)
            return ""
        }
        return text
    }

    static func save(_ text: String, for key: Key?) {
        guard let key else { return }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            defaults.removeObject(forKey: key.rawValue)
        } else {
            defaults.set(["text": text, "savedAt": Date()], forKey: key.rawValue)
        }
    }

    static func clear(_ key: Key?) {
        guard let key else { return }
        defaults.removeObject(forKey: key.rawValue)
    }

    static func removeAll(forUserId userId: String) {
        guard !userId.isEmpty else { return }
        let marker = ".\(userId)."
        for key in defaults.dictionaryRepresentation().keys
        where key.hasPrefix(prefix) && key.contains(marker) {
            defaults.removeObject(forKey: key)
        }
    }

    private static var ownerPrefix: String? {
        guard let userId = APIClient.shared.authenticatedUserId
                ?? defaults.string(forKey: "lastUserId"),
              !userId.isEmpty else { return nil }
        return "\(prefix)\(DemoModeStore.cacheNamespace).\(userId)."
    }
}
