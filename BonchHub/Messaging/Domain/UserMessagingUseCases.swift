import Foundation

struct HydrateUserMessagingFromLocalStore {
    let repository: UserMessagingRepository

    func execute(userId: String) async -> UserMessagingSnapshot {
        await repository.hydrate(userId: userId)
    }
}

struct LoadUserChatList {
    let repository: UserMessagingRepository

    func execute(userId: String, seedingSyncCursor: Bool = false) async throws -> UserMessagingSnapshot {
        try await repository.refreshChats(userId: userId, seedingSyncCursor: seedingSyncCursor)
    }
}

struct OpenOrCreateDirectChat {
    let repository: UserMessagingRepository

    func execute(userId: String, peerUserId: String) async throws -> (snapshot: UserMessagingSnapshot, resolution: UserDirectChatResolution) {
        try await repository.resolveDirectChat(userId: userId, peerUserId: peerUserId)
    }
}

struct LoadMessageHistory {
    let repository: UserMessagingRepository

    func execute(userId: String, chatId: Int, beforeMessageId: Int?, limit: Int = 50) async throws -> UserMessagingSnapshot {
        try await repository.loadMessages(userId: userId, chatId: chatId, beforeMessageId: beforeMessageId, limit: limit)
    }
}

struct SendMessage {
    let repository: UserMessagingRepository

    func enqueue(
        userId: String,
        currentUserId: String,
        chatId: Int,
        peerUserId: String?,
        body: String,
        replyTo: UserMessageReplyPreview? = nil,
        photos: [PendingMessagePhoto] = []
    ) async -> (snapshot: UserMessagingSnapshot, mutation: PendingMessageMutation) {
        await repository.enqueueSend(
            userId: userId,
            currentUserId: currentUserId,
            chatId: chatId,
            peerUserId: peerUserId,
            body: body,
            replyTo: replyTo,
            photos: photos
        )
    }

    func flush(userId: String, mutationId: String) async -> UserMessagingSnapshot {
        await repository.performMutation(userId: userId, mutationId: mutationId)
    }
}

struct EditMessage {
    let repository: UserMessagingRepository

    func enqueue(userId: String, messageId: Int, body: String) async -> (snapshot: UserMessagingSnapshot, mutation: PendingMessageMutation)? {
        await repository.enqueueEdit(userId: userId, messageId: messageId, body: body)
    }

    func flush(userId: String, mutationId: String) async -> UserMessagingSnapshot {
        await repository.performMutation(userId: userId, mutationId: mutationId)
    }
}

struct DeleteMessage {
    let repository: UserMessagingRepository

    func enqueue(userId: String, messageId: Int) async -> (snapshot: UserMessagingSnapshot, mutation: PendingMessageMutation)? {
        await repository.enqueueDelete(userId: userId, messageId: messageId)
    }

    func flush(userId: String, mutationId: String) async -> UserMessagingSnapshot {
        await repository.performMutation(userId: userId, mutationId: mutationId)
    }
}

struct ReactToMessage {
    let repository: UserMessagingRepository

    func enqueue(userId: String, currentUserId: String, messageId: Int, emoji: String?) async -> UserMessagingSnapshot? {
        await repository.enqueueReaction(
            userId: userId,
            currentUserId: currentUserId,
            messageId: messageId,
            emoji: emoji
        )
    }
}

struct DeleteChat {
    let repository: UserMessagingRepository

    func execute(userId: String, chatId: Int) async throws -> UserMessagingSnapshot {
        try await repository.deleteChat(userId: userId, chatId: chatId)
    }
}

struct MarkChatRead {
    let repository: UserMessagingRepository

    func execute(userId: String, chatId: Int, upToMessageId: Int) async throws -> UserMessagingSnapshot {
        try await repository.markRead(userId: userId, chatId: chatId, upToMessageId: upToMessageId)
    }
}

struct ProcessRealtimeEvent {
    let repository: UserMessagingRepository

    func execute(userId: String, currentUserId: String, event: RealtimeEventEnvelopeDTO) async throws -> UserMessagingSnapshot {
        try await repository.processRealtimeEvent(userId: userId, currentUserId: currentUserId, event: event)
    }
}

struct RunCatchUpSync {
    let repository: UserMessagingRepository

    func execute(userId: String, currentUserId: String) async throws -> UserMessagingSnapshot {
        try await repository.runCatchUpSync(userId: userId, currentUserId: currentUserId)
    }
}

struct ManageGroupChat {
    let repository: UserMessagingRepository

    func create(
        userId: String,
        title: String,
        memberUserIds: [String],
        clientChatId: String,
        avatarJPEG: Data?
    ) async throws -> (snapshot: UserMessagingSnapshot, chat: UserChat) {
        try await repository.createGroup(
            userId: userId,
            title: title,
            memberUserIds: memberUserIds,
            clientChatId: clientChatId,
            avatarJPEG: avatarJPEG
        )
    }

    func refresh(userId: String, chatId: Int) async throws -> UserMessagingSnapshot {
        try await repository.refreshChat(userId: userId, chatId: chatId)
    }

    func rename(userId: String, chatId: Int, title: String) async throws -> UserMessagingSnapshot {
        try await repository.renameGroup(userId: userId, chatId: chatId, title: title)
    }

    func setAvatar(userId: String, chatId: Int, avatarJPEG: Data?) async throws -> UserMessagingSnapshot {
        try await repository.setGroupAvatar(userId: userId, chatId: chatId, avatarJPEG: avatarJPEG)
    }

    func addMembers(userId: String, chatId: Int, memberUserIds: [String]) async throws -> UserMessagingSnapshot {
        try await repository.addGroupMembers(userId: userId, chatId: chatId, memberUserIds: memberUserIds)
    }

    func removeMember(userId: String, chatId: Int, memberUserId: String) async throws -> UserMessagingSnapshot {
        try await repository.removeGroupMember(userId: userId, chatId: chatId, memberUserId: memberUserId)
    }

    func setRole(
        userId: String,
        chatId: Int,
        memberUserId: String,
        role: UserChatMemberRole
    ) async throws -> UserMessagingSnapshot {
        try await repository.setGroupMemberRole(
            userId: userId,
            chatId: chatId,
            memberUserId: memberUserId,
            role: role
        )
    }

    func leave(userId: String, chatId: Int) async throws -> UserMessagingSnapshot {
        try await repository.leaveGroup(userId: userId, chatId: chatId)
    }
}

struct SetChatMuted {
    let repository: UserMessagingRepository

    func execute(userId: String, chatId: Int, isMuted: Bool) async throws -> UserMessagingSnapshot {
        try await repository.setChatMuted(userId: userId, chatId: chatId, isMuted: isMuted)
    }
}
