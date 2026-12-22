import Foundation

nonisolated struct MessagingSnapshotDiff {
    private(set) var upsertedChats: [(Int, UserChat)] = []
    private(set) var removedChatIds: [Int] = []

    private(set) var upsertedMessagesByChat: [String: [UserMessage]] = [:]
    private(set) var removedMessageChatKeys: [String] = []

    private(set) var draftsChanged = false
    private(set) var paginationChanged = false
    private(set) var pendingOperationsChanged = false
    private(set) var cursorChanged = false

    var isEmpty: Bool {
        upsertedChats.isEmpty
            && removedChatIds.isEmpty
            && upsertedMessagesByChat.isEmpty
            && removedMessageChatKeys.isEmpty
            && !draftsChanged
            && !paginationChanged
            && !pendingOperationsChanged
            && !cursorChanged
    }

    init(previous: UserMessagingSnapshot?, current: UserMessagingSnapshot) {
        guard let previous else {
            upsertedChats = Array(current.chats.enumerated())
            upsertedMessagesByChat = current.messagesByChat
            draftsChanged = !current.draftChatsByPeerUserId.isEmpty
            paginationChanged = !current.paginationByChat.isEmpty
            pendingOperationsChanged = !current.pendingOperations.isEmpty
            cursorChanged = current.syncState.cursor > 0
            return
        }

        let previousChatsById = Dictionary(
            previous.chats.map { ($0.id, $0) },
            uniquingKeysWith: { _, last in last }
        )
        var previousPositionsById: [Int: Int] = [:]
        for (position, chat) in previous.chats.enumerated() {
            previousPositionsById[chat.id] = position
        }

        for (position, chat) in current.chats.enumerated() {
            if previousChatsById[chat.id] != chat || previousPositionsById[chat.id] != position {
                upsertedChats.append((position, chat))
            }
        }

        let currentChatIds = Set(current.chats.map(\.id))
        removedChatIds = previous.chats.map(\.id).filter { !currentChatIds.contains($0) }

        for (chatKey, messages) in current.messagesByChat where previous.messagesByChat[chatKey] != messages {
            upsertedMessagesByChat[chatKey] = messages
        }
        removedMessageChatKeys = previous.messagesByChat.keys.filter {
            current.messagesByChat[$0] == nil
        }

        draftsChanged = previous.draftChatsByPeerUserId != current.draftChatsByPeerUserId
        paginationChanged = previous.paginationByChat != current.paginationByChat
        pendingOperationsChanged = previous.pendingOperations != current.pendingOperations
        cursorChanged = previous.syncState.cursor != current.syncState.cursor
    }
}
