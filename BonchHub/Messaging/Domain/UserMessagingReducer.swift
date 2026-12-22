import Foundation

enum UserMessagingReducer {
    static func replaceChats(
        in snapshot: UserMessagingSnapshot,
        chats remoteChats: [UserChat]
    ) -> UserMessagingSnapshot {
        var snapshot = snapshot
        let existingByChat = Dictionary(uniqueKeysWithValues: snapshot.chats.map { ($0.id, $0) })

        snapshot.chats = remoteChats.map { remoteChat in
            var merged = remoteChat
            if let localChat = existingByChat[remoteChat.id] {
                if !remoteChat.isGroup {
                    merged.peer = localChat.peer.merging(chatPeer: remoteChat.peer)
                }
                merged.lastMessage = preferredLastMessage(
                    remoteLastMessage: remoteChat.lastMessage,
                    localMessages: snapshot.messagesByChat[String(remoteChat.id)] ?? []
                )

                if let lastMessage = merged.lastMessage, lastMessage.messageId == nil {
                    merged.updatedAt = max(remoteChat.updatedAt, lastMessage.sentAt)
                } else if localChat.lastMessage?.messageId == nil, let pendingLastMessage = localChat.lastMessage {
                    merged.updatedAt = max(remoteChat.updatedAt, pendingLastMessage.sentAt)
                }
            }
            return merged
        }

        let resolvedPeerUserIds = Set(snapshot.chats.map { $0.peer.userId })
        snapshot.draftChatsByPeerUserId = snapshot.draftChatsByPeerUserId.filter { peerUserId, draft in
            if resolvedPeerUserIds.contains(peerUserId) {
                let hasMessages = !(snapshot.messagesByChat[String(draft.localChatId)] ?? []).isEmpty
                return hasMessages
            }
            return true
        }

        let pendingChatIds = Set(snapshot.pendingOperations.map(\.chatId))
        for (chatIdString, messages) in snapshot.messagesByChat {
            guard let chatId = Int(chatIdString),
                  !snapshot.chats.contains(where: { $0.id == chatId }) else {
                continue
            }
            guard pendingChatIds.contains(chatId) else {
                continue
            }

            if let lastMessage = messages.last {
                snapshot.chats.append(
                    UserChat(
                        id: chatId,
                        chatType: "direct",
                        peer: UserChatPeer(
                            userId: "unknown",
                            firstName: "Пользователь",
                            lastName: nil,
                            avatarURL: nil,
                            status: nil,
                            emojiId: nil,
                            isPublic: true
                        ),
                        lastMessage: lastMessage,
                        unreadCount: 0,
                        lastEventId: nil,
                        createdAt: lastMessage.sentAt,
                        updatedAt: lastMessage.sentAt
                    )
                )
            }
        }

        sortChats(&snapshot)
        return snapshot
    }

    static func mergeMessagesPage(
        into snapshot: UserMessagingSnapshot,
        page: UserMessagingMessagesPage
    ) -> UserMessagingSnapshot {
        var snapshot = snapshot
        let key = String(page.chatId)
        var messages = snapshot.messagesByChat[key] ?? []
        for message in page.messages {
            upsert(message, into: &messages)
        }
        messages.sort { lhs, rhs in
            if lhs.sentAt == rhs.sentAt {
                return (lhs.messageId ?? 0) < (rhs.messageId ?? 0)
            }
            return lhs.sentAt < rhs.sentAt
        }
        snapshot.messagesByChat[key] = messages

        var pagination = snapshot.paginationByChat[key] ?? .empty
        pagination.nextBeforeMessageId = page.nextBeforeMessageId
        pagination.hasLoadedInitialPage = true
        pagination.isLoadingMore = false
        pagination.reachedHistoryEnd = page.nextBeforeMessageId == nil
        snapshot.paginationByChat[key] = pagination

        refreshChat(chatId: page.chatId, in: &snapshot)
        return snapshot
    }

    static func registerDraftChat(
        in snapshot: UserMessagingSnapshot,
        peerUserId: String,
        peer: UserChatPeer
    ) -> UserMessagingSnapshot {
        var snapshot = snapshot
        let existingLocalChatId = snapshot.draftChatsByPeerUserId[peerUserId]?.localChatId
        let existingPeer = snapshot.draftChatsByPeerUserId[peerUserId]?.peer
        let localChatId = existingLocalChatId ?? nextDraftLocalChatId(in: snapshot)
        snapshot.draftChatsByPeerUserId[peerUserId] = UserDraftChatState(
            localChatId: localChatId,
            peer: existingPeer?.merging(chatPeer: peer) ?? peer
        )
        return snapshot
    }

    static func enqueuePendingSend(
        in snapshot: UserMessagingSnapshot,
        chatId: Int,
        peerUserId: String?,
        currentUserId: String,
        body: String,
        replyTo: UserMessageReplyPreview? = nil,
        photos: [PendingMessagePhoto] = []
    ) -> (snapshot: UserMessagingSnapshot, mutation: PendingMessageMutation, message: UserMessage) {
        var snapshot = snapshot
        let timestamp = Date()
        let clientMessageId = UUID().uuidString
        let localMessageId = "local-\(clientMessageId)"
        let text: String? = photos.isEmpty || !body.isEmpty ? body : nil

        let message = UserMessage(
            localId: localMessageId,
            messageId: nil,
            chatId: chatId,
            senderUserId: currentUserId,
            clientMessageId: clientMessageId,
            body: text,
            messageType: photos.isEmpty ? "text" : "photo",
            sentAt: timestamp,
            deliveredAt: nil,
            readAt: nil,
            editedAt: nil,
            deletedAt: nil,
            version: 1,
            isDeleted: false,
            localFailure: nil,
            replyToMessageId: replyTo?.messageId,
            replyTo: replyTo,
            photos: photos.isEmpty ? nil : photos.map(\.localPhoto)
        )

        let mutation = PendingMessageMutation(
            id: UUID().uuidString,
            kind: .send,
            chatId: chatId,
            peerUserId: peerUserId,
            localMessageId: localMessageId,
            clientMessageId: clientMessageId,
            messageId: nil,
            body: body,
            createdAt: timestamp,
            retryCount: 0,
            lastError: nil,
            replyToMessageId: replyTo?.messageId,
            photos: photos.isEmpty ? nil : photos
        )

        var messages = snapshot.messagesByChat[String(chatId)] ?? []
        upsert(message, into: &messages)
        snapshot.messagesByChat[String(chatId)] = messages
        snapshot.pendingOperations.append(mutation)
        refreshChat(chatId: chatId, in: &snapshot)
        return (snapshot, mutation, message)
    }

    static func enqueuePendingEdit(
        in snapshot: UserMessagingSnapshot,
        messageId: Int,
        body: String
    ) -> (snapshot: UserMessagingSnapshot, mutation: PendingMessageMutation)? {
        var snapshot = snapshot
        guard let (chatId, localMessageId) = locateMessage(messageId: messageId, in: snapshot) else {
            return nil
        }

        mutateMessage(chatId: chatId, localMessageId: localMessageId, in: &snapshot) { message in
            message.body = message.hasPhotos && body.isEmpty ? nil : body
            message.editedAt = Date()
            message.version += 1
            message.localFailure = nil
        }

        let mutation = PendingMessageMutation(
            id: UUID().uuidString,
            kind: .edit,
            chatId: chatId,
            peerUserId: nil,
            localMessageId: localMessageId,
            clientMessageId: nil,
            messageId: messageId,
            body: body,
            createdAt: .now,
            retryCount: 0,
            lastError: nil
        )

        snapshot.pendingOperations.append(mutation)
        refreshChat(chatId: chatId, in: &snapshot)
        return (snapshot, mutation)
    }

    static func enqueuePendingDelete(
        in snapshot: UserMessagingSnapshot,
        messageId: Int
    ) -> (snapshot: UserMessagingSnapshot, mutation: PendingMessageMutation)? {
        var snapshot = snapshot
        guard let (chatId, localMessageId) = locateMessage(messageId: messageId, in: snapshot) else {
            return nil
        }

        mutateMessage(chatId: chatId, localMessageId: localMessageId, in: &snapshot) { message in
            message.body = nil
            if message.photos != nil { message.photos = [] }
            message.isDeleted = true
            message.deletedAt = Date()
            message.editedAt = nil
            message.localFailure = nil
        }
        snapshot.pendingOperations.removeAll { $0.kind == .react && $0.localMessageId == localMessageId }

        let mutation = PendingMessageMutation(
            id: UUID().uuidString,
            kind: .delete,
            chatId: chatId,
            peerUserId: nil,
            localMessageId: localMessageId,
            clientMessageId: nil,
            messageId: messageId,
            body: nil,
            createdAt: .now,
            retryCount: 0,
            lastError: nil
        )

        snapshot.pendingOperations.append(mutation)
        refreshChat(chatId: chatId, in: &snapshot)
        return (snapshot, mutation)
    }

    static func enqueuePendingReaction(
        in snapshot: UserMessagingSnapshot,
        messageId: Int,
        emoji desired: String?,
        currentUserId: String
    ) -> (snapshot: UserMessagingSnapshot, mutation: PendingMessageMutation)? {
        var snapshot = snapshot
        guard let (chatId, localMessageId) = locateMessage(messageId: messageId, in: snapshot),
              let message = snapshot.messagesByChat[String(chatId)]?.first(where: { $0.localId == localMessageId }),
              message.canBeReactedTo else {
            return nil
        }

        let hadPending = snapshot.pendingOperations.contains {
            $0.kind == .react && $0.localMessageId == localMessageId
        }
        let serverMine = message.reactions?.mine(currentUserId: currentUserId)
        guard hadPending || serverMine != desired else { return nil }

        snapshot.pendingOperations.removeAll { $0.kind == .react && $0.localMessageId == localMessageId }
        let mutation = PendingMessageMutation(
            id: UUID().uuidString,
            kind: .react,
            chatId: chatId,
            peerUserId: nil,
            localMessageId: localMessageId,
            clientMessageId: nil,
            messageId: messageId,
            body: nil,
            createdAt: .now,
            retryCount: 0,
            lastError: nil,
            reactionEmoji: desired
        )
        snapshot.pendingOperations.append(mutation)
        return (snapshot, mutation)
    }

    static func completeReactionMutation(
        in snapshot: UserMessagingSnapshot,
        mutationId: String,
        with state: UserMessagingReactionState
    ) -> UserMessagingSnapshot {
        var snapshot = snapshot
        snapshot.pendingOperations.removeAll { $0.id == mutationId }
        applyReactionState(state, in: &snapshot)
        return snapshot
    }

    static func abandonReactionMutation(
        in snapshot: UserMessagingSnapshot,
        mutationId: String
    ) -> UserMessagingSnapshot {
        var snapshot = snapshot
        snapshot.pendingOperations.removeAll { $0.id == mutationId }
        return snapshot
    }

    static func applyPeerReaction(
        emoji: String,
        peerUserId: String,
        chatId: Int,
        messageId: Int,
        in snapshot: UserMessagingSnapshot
    ) -> UserMessagingSnapshot? {
        guard let message = snapshot.messagesByChat[String(chatId)]?.first(where: { $0.messageId == messageId }),
              !message.isDeleted else {
            return nil
        }
        let current = message.reactions ?? .empty
        var reactions = current.showing(mine: emoji, currentUserId: peerUserId)
        reactions.version = current.version + 1

        var snapshot = snapshot
        applyReactionState(
            UserMessagingReactionState(chatId: chatId, messageId: messageId, reactions: reactions),
            in: &snapshot
        )
        snapshot = setUnseenReaction(
            UserChatUnseenReaction(
                messageId: messageId,
                userId: peerUserId,
                emoji: emoji,
                reactedAt: Date(),
                messageBody: message.body
            ),
            chatId: chatId,
            in: snapshot
        )
        return snapshot
    }

    static func setUnseenReaction(
        _ unseenReaction: UserChatUnseenReaction?,
        chatId: Int,
        in snapshot: UserMessagingSnapshot
    ) -> UserMessagingSnapshot {
        var snapshot = snapshot
        guard let chatIndex = snapshot.chats.firstIndex(where: { $0.id == chatId }) else { return snapshot }
        snapshot.chats[chatIndex].unseenReaction = unseenReaction
        return snapshot
    }

    static func markMutationFailed(
        in snapshot: UserMessagingSnapshot,
        mutationId: String,
        error: String
    ) -> UserMessagingSnapshot {
        var snapshot = snapshot
        guard let mutationIndex = snapshot.pendingOperations.firstIndex(where: { $0.id == mutationId }) else {
            return snapshot
        }

        snapshot.pendingOperations[mutationIndex].retryCount += 1
        snapshot.pendingOperations[mutationIndex].lastError = error

        let mutation = snapshot.pendingOperations[mutationIndex]
        mutateMessage(chatId: mutation.chatId, localMessageId: mutation.localMessageId, in: &snapshot) { message in
            message.localFailure = error
        }
        refreshChat(chatId: mutation.chatId, in: &snapshot)
        return snapshot
    }

    static func prepareMutationForRetry(
        in snapshot: UserMessagingSnapshot,
        mutationId: String
    ) -> UserMessagingSnapshot {
        var snapshot = snapshot
        guard let mutationIndex = snapshot.pendingOperations.firstIndex(where: { $0.id == mutationId }) else {
            return snapshot
        }

        snapshot.pendingOperations[mutationIndex].lastError = nil
        let mutation = snapshot.pendingOperations[mutationIndex]
        mutateMessage(chatId: mutation.chatId, localMessageId: mutation.localMessageId, in: &snapshot) { message in
            message.localFailure = nil
        }
        refreshChat(chatId: mutation.chatId, in: &snapshot)
        return snapshot
    }

    static func recordPhotoUpload(
        in snapshot: UserMessagingSnapshot,
        mutationId: String,
        fileName: String,
        uploaded: UserMessagePhoto,
        at date: Date
    ) -> UserMessagingSnapshot {
        var snapshot = snapshot
        guard let mutationIndex = snapshot.pendingOperations.firstIndex(where: { $0.id == mutationId }),
              let photoIndex = snapshot.pendingOperations[mutationIndex].photos?.firstIndex(where: { $0.fileName == fileName }) else {
            return snapshot
        }
        snapshot.pendingOperations[mutationIndex].photos?[photoIndex].uploaded = uploaded
        snapshot.pendingOperations[mutationIndex].photos?[photoIndex].uploadedAt = date
        return snapshot
    }

    static func recordVideoUploadState(
        in snapshot: UserMessagingSnapshot,
        mutationId: String,
        fileName: String,
        state: VideoUploadState
    ) -> UserMessagingSnapshot {
        var snapshot = snapshot
        guard let mutationIndex = snapshot.pendingOperations.firstIndex(where: { $0.id == mutationId }),
              let photoIndex = snapshot.pendingOperations[mutationIndex].photos?.firstIndex(where: { $0.fileName == fileName }) else {
            return snapshot
        }
        snapshot.pendingOperations[mutationIndex].photos?[photoIndex].video?.uploadState = state
        return snapshot
    }

    static func forgetPhotoUploads(
        in snapshot: UserMessagingSnapshot,
        mutationId: String
    ) -> UserMessagingSnapshot {
        var snapshot = snapshot
        guard let mutationIndex = snapshot.pendingOperations.firstIndex(where: { $0.id == mutationId }),
              let photos = snapshot.pendingOperations[mutationIndex].photos else {
            return snapshot
        }
        snapshot.pendingOperations[mutationIndex].photos = photos.map { photo in
            var photo = photo
            photo.uploaded = nil
            photo.uploadedAt = nil
            photo.video?.uploadState = nil
            return photo
        }
        return snapshot
    }

    static func completeMutation(
        in snapshot: UserMessagingSnapshot,
        mutationId: String,
        with serverMessage: UserMessage?,
        resolvedChat: UserChat? = nil
    ) -> UserMessagingSnapshot {
        var snapshot = snapshot
        guard let mutation = snapshot.pendingOperations.first(where: { $0.id == mutationId }) else {
            return snapshot
        }

        if let resolvedChat,
           let peerUserId = mutation.peerUserId {
            snapshot = materializeDraftChat(
                in: snapshot,
                localChatId: mutation.chatId,
                peerUserId: peerUserId,
                chat: resolvedChat
            )
        }

        snapshot.pendingOperations.removeAll { $0.id == mutationId }
        if let serverMessage {
            snapshot = upsertServerMessage(serverMessage, into: snapshot)
        } else if mutation.kind == .send {
            mutateMessage(chatId: mutation.chatId, localMessageId: mutation.localMessageId, in: &snapshot) { message in
                message.localFailure = nil
            }
        }
        refreshChat(chatId: mutation.chatId, in: &snapshot)
        return snapshot
    }

    static func upsertServerMessage(_ serverMessage: UserMessage, into snapshot: UserMessagingSnapshot) -> UserMessagingSnapshot {
        var snapshot = snapshot
        let key = String(serverMessage.chatId)
        var messages = snapshot.messagesByChat[key] ?? []

        if let index = messages.firstIndex(where: {
            ($0.messageId != nil && $0.messageId == serverMessage.messageId) ||
            (
                $0.clientMessageId != nil &&
                serverMessage.clientMessageId != nil &&
                $0.clientMessageId == serverMessage.clientMessageId
            )
        }) {
            let existing = messages[index]
            messages[index] = mergedMessage(existing: existing, server: serverMessage)
        } else {
            messages.append(serverMessage)
        }

        messages.sort { lhs, rhs in
            if lhs.sentAt == rhs.sentAt {
                return (lhs.messageId ?? 0) < (rhs.messageId ?? 0)
            }
            return lhs.sentAt < rhs.sentAt
        }

        snapshot.messagesByChat[key] = messages
        refreshChat(chatId: serverMessage.chatId, in: &snapshot)
        return snapshot
    }

    static func deleteChat(chatId: Int, in snapshot: UserMessagingSnapshot) -> UserMessagingSnapshot {
        var snapshot = snapshot
        let key = String(chatId)
        snapshot.chats.removeAll { $0.id == chatId }
        snapshot.messagesByChat.removeValue(forKey: key)
        snapshot.paginationByChat.removeValue(forKey: key)
        snapshot.pendingOperations.removeAll { $0.chatId == chatId }
        sortChats(&snapshot)
        return snapshot
    }

    static func applyEvent(
        _ event: RealtimeEventEnvelopeDTO,
        to snapshot: UserMessagingSnapshot,
        currentUserId: String
    ) -> UserMessagingSnapshot {
        var snapshot = snapshot
        snapshot.syncState.cursor = max(snapshot.syncState.cursor, event.eventId)

        switch event.eventType {
        case "message_sent", "message_edited", "message_deleted":
            if let payloadMessage = event.payload["message"]?.decode(UserMessagingMessageDTO.self) {
                let serverMessage = UserMessagingAPI.mapMessage(
                    payloadMessage,
                    fallbackLocalId: "server-\(payloadMessage.messageId)"
                )
                snapshot = upsertServerMessage(serverMessage, into: snapshot)
                if let clientMessageId = serverMessage.clientMessageId {
                    snapshot.pendingOperations.removeAll { $0.clientMessageId == clientMessageId }
                }
                if event.eventType == "message_sent", serverMessage.senderUserId != currentUserId {
                    adjustUnreadCount(chatId: serverMessage.chatId, delta: 1, in: &snapshot)
                }
            }
        case "message_delivered":
            if let ids = event.payload["messageIds"]?.decode([Int].self) {
                applyDelivery(ids: ids, in: &snapshot)
            }
        case "message_read":
            if let ids = event.payload["messageIds"]?.decode([Int].self) {
                applyRead(
                    chatId: event.chatId,
                    ids: ids,
                    upToMessageId: event.payload["upToMessageId"]?.decode(Int.self),
                    readerUserId: event.actorUserId,
                    currentUserId: currentUserId,
                    in: &snapshot
                )
            }
        case "chat_unread_mark_changed":
            if let isMarkedUnread = event.payload["markedUnread"]?.decode(Bool.self) {
                snapshot = setMarkedUnread(isMarkedUnread, chatId: event.chatId, in: snapshot)
            }
        case "message_reactions_changed":
            if let state = JSONValue.object(event.payload).decode(UserMessagingReactionStateDTO.self) {
                applyReactionState(UserMessagingAPI.mapReactionState(state), in: &snapshot)
            }
        case "chat_unseen_reaction_changed":
            let unseenReaction = event.payload["unseenReaction"]?
                .decode(UserMessagingUnseenReactionDTO.self)
                .flatMap { UserMessagingAPI.mapUnseenReaction($0) }
            snapshot = setUnseenReaction(unseenReaction, chatId: event.chatId, in: snapshot)
        case "chat_deleted":
            snapshot = deleteChat(chatId: event.chatId, in: snapshot)
        case "chat_updated":
            snapshot = applyGroupHeader(
                chatId: event.chatId,
                title: event.payload["title"]?.decode(String.self),
                avatar: event.payload["avatar"]?.decode(UserMessagingPhotoDTO.self),
                hasAvatarField: event.payload["avatar"] != nil,
                memberCount: event.payload["memberCount"]?.decode(Int.self),
                in: snapshot
            )
        case "chat_mute_changed":
            if let isMuted = event.payload["muted"]?.decode(Bool.self) {
                snapshot = setMuted(isMuted, chatId: event.chatId, in: snapshot)
            }
        case "chat_read_changed":
            if let unreadCount = event.payload["unreadCount"]?.decode(Int.self) {
                snapshot = setUnreadCount(unreadCount, chatId: event.chatId, in: snapshot)
            }
        default:
            break
        }

        refreshChat(chatId: event.chatId, in: &snapshot)
        sortChats(&snapshot)
        return snapshot
    }

    static func markChatRead(chatId: Int, upToMessageId: Int, in snapshot: UserMessagingSnapshot) -> UserMessagingSnapshot {
        var snapshot = snapshot
        let key = String(chatId)
        var messages = snapshot.messagesByChat[key] ?? []
        let now = Date()
        for index in messages.indices where (messages[index].messageId ?? 0) <= upToMessageId && !messages[index].isDeleted {
            if messages[index].senderUserId != APIClient.shared.authenticatedUserId {
                messages[index].readAt = now
            }
        }
        snapshot.messagesByChat[key] = messages
        if let chatIndex = snapshot.chats.firstIndex(where: { $0.id == chatId }) {
            snapshot.chats[chatIndex].unreadCount = 0
            snapshot.chats[chatIndex].isMarkedUnread = false
            snapshot.chats[chatIndex].unseenReaction = nil
        }
        refreshChat(chatId: chatId, in: &snapshot)
        return snapshot
    }

    static func clearUnreadIndicators(chatId: Int, in snapshot: UserMessagingSnapshot) -> UserMessagingSnapshot {
        var snapshot = snapshot
        guard let chatIndex = snapshot.chats.firstIndex(where: { $0.id == chatId }) else { return snapshot }
        snapshot.chats[chatIndex].unreadCount = 0
        snapshot.chats[chatIndex].isMarkedUnread = false
        snapshot.chats[chatIndex].unseenReaction = nil
        return snapshot
    }

    static func setMarkedUnread(_ isMarkedUnread: Bool, chatId: Int, in snapshot: UserMessagingSnapshot) -> UserMessagingSnapshot {
        var snapshot = snapshot
        guard let chatIndex = snapshot.chats.firstIndex(where: { $0.id == chatId }) else { return snapshot }
        snapshot.chats[chatIndex].isMarkedUnread = isMarkedUnread
        return snapshot
    }

    static func setMuted(_ isMuted: Bool, chatId: Int, in snapshot: UserMessagingSnapshot) -> UserMessagingSnapshot {
        var snapshot = snapshot
        guard let chatIndex = snapshot.chats.firstIndex(where: { $0.id == chatId }) else { return snapshot }
        snapshot.chats[chatIndex].isMuted = isMuted
        return snapshot
    }

    static func setUnreadCount(_ unreadCount: Int, chatId: Int, in snapshot: UserMessagingSnapshot) -> UserMessagingSnapshot {
        var snapshot = snapshot
        guard let chatIndex = snapshot.chats.firstIndex(where: { $0.id == chatId }) else { return snapshot }
        snapshot.chats[chatIndex].unreadCount = max(0, unreadCount)
        return snapshot
    }

    static func applyGroupHeader(
        chatId: Int,
        title: String?,
        avatar: UserMessagingPhotoDTO?,
        hasAvatarField: Bool,
        memberCount: Int?,
        in snapshot: UserMessagingSnapshot
    ) -> UserMessagingSnapshot {
        var snapshot = snapshot
        guard let chatIndex = snapshot.chats.firstIndex(where: { $0.id == chatId }),
              var group = snapshot.chats[chatIndex].group else {
            return snapshot
        }
        if let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            group.title = title
            snapshot.chats[chatIndex].peer = .group(chatId: chatId, title: title)
        }
        if hasAvatarField {
            group.avatar = avatar.flatMap(UserMessagingAPI.mapPhoto)
        }
        if let memberCount {
            group.memberCount = memberCount
        }
        snapshot.chats[chatIndex].group = group
        return snapshot
    }

    static func upsertRemoteChat(_ chat: UserChat, in snapshot: UserMessagingSnapshot) -> UserMessagingSnapshot {
        replaceChats(in: snapshot, chats: upsertChat(chat, into: snapshot.chats))
    }

    static func setConnectionState(_ state: UserMessagingConnectionState, in snapshot: UserMessagingSnapshot) -> UserMessagingSnapshot {
        var snapshot = snapshot
        snapshot.syncState.connectionState = state
        return snapshot
    }

    private static func preferredLastMessage(remoteLastMessage: UserMessage?, localMessages: [UserMessage]) -> UserMessage? {
        let localLastMessage = localMessages.last
        switch (remoteLastMessage, localLastMessage) {
        case let (remote?, local?):
            if local.messageId == nil {
                return local.sentAt >= remote.sentAt ? local : remote
            }

            if local.messageId == remote.messageId {
                return mergedMessage(existing: local, server: remote)
            }

            return remote
        case let (remote?, nil):
            return remote
        case let (nil, local?):
            return local
        case (nil, nil):
            return nil
        }
    }

    private static func refreshChat(chatId: Int, in snapshot: inout UserMessagingSnapshot) {
        let key = String(chatId)
        let messages = snapshot.messagesByChat[key] ?? []
        guard let chatIndex = snapshot.chats.firstIndex(where: { $0.id == chatId }) else { return }
        if let lastMessage = messages.last {
            snapshot.chats[chatIndex].lastMessage = lastMessage
            snapshot.chats[chatIndex].updatedAt = max(snapshot.chats[chatIndex].updatedAt, lastMessage.sentAt)
        }
        sortChats(&snapshot)
    }

    private static func sortChats(_ snapshot: inout UserMessagingSnapshot) {
        snapshot.chats.sort { lhs, rhs in
            let lhsDate = lhs.listActivityDate
            let rhsDate = rhs.listActivityDate
            if lhsDate == rhsDate {
                return lhs.id > rhs.id
            }
            return lhsDate > rhsDate
        }
    }

    private static func nextDraftLocalChatId(in snapshot: UserMessagingSnapshot) -> Int {
        let minDraftId = snapshot.draftChatsByPeerUserId.values.map(\.localChatId).min() ?? 0
        return min(minDraftId, 0) - 1
    }

    private static func locateMessage(messageId: Int, in snapshot: UserMessagingSnapshot) -> (chatId: Int, localMessageId: String)? {
        for (chatIdString, messages) in snapshot.messagesByChat {
            if let message = messages.first(where: { $0.messageId == messageId }),
               let chatId = Int(chatIdString) {
                return (chatId, message.localId)
            }
        }
        return nil
    }

    private static func mutateMessage(
        chatId: Int,
        localMessageId: String,
        in snapshot: inout UserMessagingSnapshot,
        transform: (inout UserMessage) -> Void
    ) {
        let key = String(chatId)
        guard var messages = snapshot.messagesByChat[key],
              let index = messages.firstIndex(where: { $0.localId == localMessageId }) else {
            return
        }
        transform(&messages[index])
        snapshot.messagesByChat[key] = messages
    }

    private static func materializeDraftChat(
        in snapshot: UserMessagingSnapshot,
        localChatId: Int,
        peerUserId: String,
        chat: UserChat
    ) -> UserMessagingSnapshot {
        var snapshot = snapshot
        let localKey = String(localChatId)
        let remoteKey = String(chat.id)

        if var draftMessages = snapshot.messagesByChat.removeValue(forKey: localKey) {
            for index in draftMessages.indices {
                draftMessages[index].chatId = chat.id
            }
            var mergedMessages = snapshot.messagesByChat[remoteKey] ?? []
            for message in draftMessages {
                upsert(message, into: &mergedMessages)
            }
            snapshot.messagesByChat[remoteKey] = mergedMessages
        }

        if let pagination = snapshot.paginationByChat.removeValue(forKey: localKey) {
            snapshot.paginationByChat[remoteKey] = pagination
        }

        for index in snapshot.pendingOperations.indices where snapshot.pendingOperations[index].chatId == localChatId {
            snapshot.pendingOperations[index].chatId = chat.id
            if snapshot.pendingOperations[index].peerUserId == peerUserId {
                snapshot.pendingOperations[index].peerUserId = nil
            }
        }

        snapshot.draftChatsByPeerUserId.removeValue(forKey: peerUserId)
        snapshot = replaceChats(in: snapshot, chats: upsertChat(chat, into: snapshot.chats))
        return snapshot
    }

    private static func mergedMessage(existing: UserMessage, server: UserMessage) -> UserMessage {
        let prefersServerContent = existing.messageId == nil || server.version >= existing.version
        let deliveryAt = preferredDate(existing.deliveredAt, server.deliveredAt)
        let readAt = preferredDate(existing.readAt, server.readAt)
        let editedAt = preferredDate(existing.editedAt, server.editedAt)
        let deletedAt = preferredDate(existing.deletedAt, server.deletedAt)
        let isDeleted = existing.isDeleted || server.isDeleted || deletedAt != nil
        let body: String?
        if server.hasPhotos, prefersServerContent {
            body = server.body
        } else {
            body = prefersServerContent ? (server.body ?? existing.body) : (existing.body ?? server.body)
        }
        let photos = prefersServerContent ? (server.photos ?? existing.photos) : (existing.photos ?? server.photos)

        return UserMessage(
            localId: existing.localId,
            messageId: server.messageId ?? existing.messageId,
            chatId: existing.chatId,
            senderUserId: prefersServerContent ? server.senderUserId : existing.senderUserId,
            clientMessageId: server.clientMessageId ?? existing.clientMessageId,
            body: isDeleted ? nil : body,
            messageType: prefersServerContent ? server.messageType : existing.messageType,
            sentAt: server.messageId != nil ? server.sentAt : existing.sentAt,
            deliveredAt: deliveryAt,
            readAt: readAt,
            editedAt: editedAt,
            deletedAt: deletedAt,
            version: max(existing.version, server.version),
            isDeleted: isDeleted,
            localFailure: nil,
            replyToMessageId: server.replyToMessageId ?? existing.replyToMessageId,
            replyTo: server.replyTo ?? existing.replyTo,
            reactions: UserMessageReactions.newer(existing.reactions, server.reactions),
            photos: isDeleted ? (photos == nil ? nil : []) : photos,
            service: prefersServerContent ? (server.service ?? existing.service) : (existing.service ?? server.service)
        )
    }

    private static func applyReactionState(_ state: UserMessagingReactionState, in snapshot: inout UserMessagingSnapshot) {
        let key = String(state.chatId)
        guard var messages = snapshot.messagesByChat[key],
              let index = messages.firstIndex(where: { $0.messageId == state.messageId }) else {
            return
        }
        let merged = UserMessageReactions.newer(messages[index].reactions, state.reactions)
        guard merged != messages[index].reactions else { return }
        messages[index].reactions = merged
        snapshot.messagesByChat[key] = messages
    }

    private static func preferredDate(_ lhs: Date?, _ rhs: Date?) -> Date? {
        switch (lhs, rhs) {
        case let (lhs?, rhs?):
            return max(lhs, rhs)
        case let (lhs?, nil):
            return lhs
        case let (nil, rhs?):
            return rhs
        case (nil, nil):
            return nil
        }
    }

    private static func upsert(_ message: UserMessage, into messages: inout [UserMessage]) {
        if let index = messages.firstIndex(where: {
            ($0.messageId != nil && $0.messageId == message.messageId) ||
            ($0.clientMessageId != nil && $0.clientMessageId == message.clientMessageId) ||
            $0.localId == message.localId
        }) {
            let existing = messages[index]
            messages[index] = mergedMessage(existing: existing, server: message)
        } else {
            messages.append(message)
        }
    }

    private static func upsertChat(_ chat: UserChat, into chats: [UserChat]) -> [UserChat] {
        var chats = chats
        if let index = chats.firstIndex(where: { $0.id == chat.id }) {
            chats[index] = chat
        } else {
            chats.append(chat)
        }
        return chats
    }

    private static func applyDelivery(ids: [Int], in snapshot: inout UserMessagingSnapshot) {
        let idSet = Set(ids)
        for (key, var messages) in snapshot.messagesByChat {
            var changed = false
            for index in messages.indices where messages[index].messageId.map(idSet.contains) == true {
                messages[index].deliveredAt = messages[index].deliveredAt ?? Date()
                changed = true
            }
            if changed {
                snapshot.messagesByChat[key] = messages
            }
        }
        let now = Date()
        for index in snapshot.chats.indices {
            guard var lastMessage = snapshot.chats[index].lastMessage,
                  let messageId = lastMessage.messageId,
                  idSet.contains(messageId),
                  lastMessage.deliveredAt == nil else { continue }
            lastMessage.deliveredAt = now
            snapshot.chats[index].lastMessage = lastMessage
        }
    }

    private static func applyRead(
        chatId: Int,
        ids: [Int],
        upToMessageId: Int?,
        readerUserId: String,
        currentUserId: String,
        in snapshot: inout UserMessagingSnapshot
    ) {
        let idSet = Set(ids)
        let now = Date()
        for (key, var messages) in snapshot.messagesByChat {
            var changed = false
            for index in messages.indices where messages[index].messageId.map(idSet.contains) == true {
                messages[index].readAt = messages[index].readAt ?? now
                changed = true
            }
            if changed {
                snapshot.messagesByChat[key] = messages
            }
        }

        guard let chatIndex = snapshot.chats.firstIndex(where: { $0.id == chatId }) else { return }
        if var lastMessage = snapshot.chats[chatIndex].lastMessage,
           let messageId = lastMessage.messageId,
           idSet.contains(messageId),
           lastMessage.readAt == nil {
            lastMessage.readAt = now
            snapshot.chats[chatIndex].lastMessage = lastMessage
        }

        guard readerUserId == currentUserId else { return }
        guard !snapshot.chats[chatIndex].isGroup else { return }
        let lastMessageId = snapshot.chats[chatIndex].lastMessage?.messageId ?? 0
        if let upToMessageId, upToMessageId >= lastMessageId {
            snapshot.chats[chatIndex].unreadCount = 0
        } else {
            snapshot.chats[chatIndex].unreadCount = max(0, snapshot.chats[chatIndex].unreadCount - ids.count)
        }
    }

    private static func adjustUnreadCount(chatId: Int, delta: Int, in snapshot: inout UserMessagingSnapshot) {
        guard let chatIndex = snapshot.chats.firstIndex(where: { $0.id == chatId }) else { return }
        snapshot.chats[chatIndex].unreadCount = max(0, snapshot.chats[chatIndex].unreadCount + delta)
    }
}
