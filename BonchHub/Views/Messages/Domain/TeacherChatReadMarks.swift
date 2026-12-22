import Foundation

struct TeacherChatReadMarks {
    private(set) var userID: String
    private(set) var seenInboxIDs: Set<String>
    private(set) var needsBaseline: Bool

    init(userID: String, seenInboxIDs: Set<String>?) {
        self.userID = userID
        self.seenInboxIDs = seenInboxIDs ?? []
        self.needsBaseline = seenInboxIDs == nil
    }

    static func unreadCount(in thread: TeacherChatThread, seen: Set<String>) -> Int {
        var count = 0
        for item in thread.messages.reversed() {
            if item.isOutgoing { break }
            if !seen.contains(item.message.id) { count += 1 }
        }
        return count
    }

    @discardableResult
    mutating func markRead(_ thread: TeacherChatThread) -> Bool {
        let before = seenInboxIDs.count
        for item in thread.messages where !item.isOutgoing {
            seenInboxIDs.insert(item.message.id)
        }
        return seenInboxIDs.count != before
    }

    mutating func establishBaseline(with threads: [TeacherChatThread], isAuthoritative: Bool = false) {
        guard needsBaseline, isAuthoritative || !threads.isEmpty else { return }
        needsBaseline = false
        for thread in threads { markRead(thread) }
    }

    private static func key(for userID: String) -> String {
        "teacherChats.seenInbox.\(userID)"
    }

    static func load(userID: String, defaults: UserDefaults = .standard) -> TeacherChatReadMarks {
        let stored = defaults.stringArray(forKey: key(for: userID)).map(Set.init)
        return TeacherChatReadMarks(userID: userID, seenInboxIDs: stored)
    }

    func save(defaults: UserDefaults = .standard) {
        guard !needsBaseline else { return }
        defaults.set(Array(seenInboxIDs), forKey: Self.key(for: userID))
    }
}
