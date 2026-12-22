import Foundation

struct TeacherChatsCacheSnapshot: Codable, @unchecked Sendable {
    let inboxMessages: [SUTMessage]
    let outboxMessages: [SUTMessage]
    let recipients: [TeacherMessageRecipient]
    let needsAttachmentRefresh: Bool

    private enum CodingKeys: String, CodingKey {
        case inboxMessages
        case outboxMessages
        case recipients
        case attachmentListsFetched
        case inbox
        case outbox
    }

    init(inboxMessages: [SUTMessage], outboxMessages: [SUTMessage], recipients: [TeacherMessageRecipient]) {
        self.inboxMessages = inboxMessages
        self.outboxMessages = outboxMessages
        self.recipients = recipients
        needsAttachmentRefresh = false
    }

    nonisolated init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        inboxMessages = try container.decodeIfPresent([SUTMessage].self, forKey: .inboxMessages)
            ?? container.decodeIfPresent([SUTMessage].self, forKey: .inbox)
            ?? []
        outboxMessages = try container.decodeIfPresent([SUTMessage].self, forKey: .outboxMessages)
            ?? container.decodeIfPresent([SUTMessage].self, forKey: .outbox)
            ?? []
        recipients = try container.decodeIfPresent([TeacherMessageRecipient].self, forKey: .recipients) ?? []
        needsAttachmentRefresh = try container.decodeIfPresent(Bool.self, forKey: .attachmentListsFetched) != true
    }

    nonisolated func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(inboxMessages, forKey: .inboxMessages)
        try container.encode(outboxMessages, forKey: .outboxMessages)
        try container.encode(recipients, forKey: .recipients)
        try container.encode(!needsAttachmentRefresh, forKey: .attachmentListsFetched)
    }
}

enum TeacherChatsCache {
    typealias Snapshot = TeacherChatsCacheSnapshot

    static func load(for userId: String) async -> Snapshot? {
        let namespace = DemoModeStore.cacheNamespace
        return await Task.detached(priority: .utility) {
            loadFast(for: userId, namespace: namespace)
        }.value
    }

    static func loadFast(for userId: String) -> Snapshot? {
        loadFast(for: userId, namespace: DemoModeStore.cacheNamespace)
    }

    private nonisolated static func loadFast(for userId: String, namespace: String) -> Snapshot? {
        let defaults = UserDefaults.standard
        let key = defaultsKey(for: userId, namespace: namespace)
        guard let data = defaults.data(forKey: key) else {
            return nil
        }

        do {
            return try JSONDecoder().decode(Snapshot.self, from: data)
        } catch {
            print("[TeacherChatsCache] Failed to load fast snapshot for \(userId): \(error)")
            defaults.removeObject(forKey: key)
            return nil
        }
    }

    static func save(_ snapshot: Snapshot, for userId: String) {
        save(snapshot, for: userId, namespace: DemoModeStore.cacheNamespace)
    }

    private nonisolated static func save(_ snapshot: Snapshot, for userId: String, namespace: String) {
        let defaults = UserDefaults.standard

        do {
            let data = try JSONEncoder().encode(snapshot)
            defaults.set(data, forKey: defaultsKey(for: userId, namespace: namespace))
        } catch {
            print("[TeacherChatsCache] Failed to save snapshot for \(userId): \(error)")
        }
    }

    static func saveInBackground(_ snapshot: Snapshot, for userId: String) {
        let namespace = DemoModeStore.cacheNamespace
        Task.detached(priority: .utility) {
            save(snapshot, for: userId, namespace: namespace)
        }
    }

    private nonisolated static func defaultsKey(for userId: String, namespace: String) -> String {
        "teacher_chats_snapshot_\(namespace)_\(safeKey(from: userId))"
    }

    private nonisolated static func safeKey(from value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let scalarView = value.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let key = String(scalarView)
        return key.isEmpty ? "default" : key
    }
}
