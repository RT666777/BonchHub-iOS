import Foundation

final class RemoteUserMessagingRepository {
    private let api = UserMessagingAPI()

    func fetchChats() async throws -> [UserChat] {
        try await api.fetchChats()
    }

    func fetchMessages(chatId: Int, beforeMessageId: Int?, limit: Int) async throws -> UserMessagingMessagesPage {
        try await api.fetchMessages(chatId: chatId, beforeMessageId: beforeMessageId, limit: limit)
    }

    func resolveDirectChat(peerUserId: String) async throws -> UserDirectChatResolution {
        try await api.resolveDirectChat(peerUserId: peerUserId)
    }

    func sendMessage(
        chatId: Int,
        clientMessageId: String,
        body: String,
        replyToMessageId: Int?,
        photoIds: [Int]? = nil,
        media: [PostMediaRef]? = nil
    ) async throws -> UserMessage {
        try await api.sendMessage(
            chatId: chatId,
            clientMessageId: clientMessageId,
            body: body,
            replyToMessageId: replyToMessageId,
            photoIds: photoIds,
            media: media
        )
    }

    func sendDirectMessage(
        peerUserId: String,
        clientMessageId: String,
        body: String,
        replyToMessageId: Int?,
        photoIds: [Int]? = nil,
        media: [PostMediaRef]? = nil
    ) async throws -> UserDirectMessageSendResult {
        try await api.sendDirectMessage(
            peerUserId: peerUserId,
            clientMessageId: clientMessageId,
            body: body,
            replyToMessageId: replyToMessageId,
            photoIds: photoIds,
            media: media
        )
    }

    func uploadPhoto(jpegData: Data, progress: @escaping @Sendable (Double) -> Void) async throws -> UserMessagePhoto {
        try await api.uploadPhoto(jpegData: jpegData, progress: progress)
    }

    func editMessage(messageId: Int, body: String) async throws -> UserMessage {
        try await api.editMessage(messageId: messageId, body: body)
    }

    func deleteMessage(messageId: Int) async throws -> UserMessage {
        try await api.deleteMessage(messageId: messageId)
    }

    func setReaction(messageId: Int, emoji: String?) async throws -> UserMessagingReactionState {
        try await api.setReaction(messageId: messageId, emoji: emoji)
    }

    func markReactionsSeen(chatId: Int) async throws {
        try await api.markReactionsSeen(chatId: chatId)
    }

    func deleteChat(chatId: Int) async throws -> Int {
        try await api.deleteChat(chatId: chatId)
    }

    func markRead(chatId: Int, upToMessageId: Int) async throws {
        try await api.markRead(chatId: chatId, upToMessageId: upToMessageId)
    }

    func setMarkedUnread(chatId: Int, isMarkedUnread: Bool) async throws {
        try await api.setMarkedUnread(chatId: chatId, isMarkedUnread: isMarkedUnread)
    }

    func sync(cursor: Int) async throws -> UserMessagingSyncPage {
        try await api.sync(cursor: cursor)
    }

    func fetchChat(chatId: Int) async throws -> UserChat {
        try await api.fetchChat(chatId: chatId)
    }

    func createGroup(
        title: String,
        memberUserIds: [String],
        clientChatId: String,
        avatarPhotoId: Int?
    ) async throws -> UserChat {
        try await api.createGroup(
            title: title,
            memberUserIds: memberUserIds,
            clientChatId: clientChatId,
            avatarPhotoId: avatarPhotoId
        )
    }

    func renameGroup(chatId: Int, title: String) async throws -> UserChat {
        try await api.renameGroup(chatId: chatId, title: title)
    }

    func setGroupAvatar(chatId: Int, photoId: Int?) async throws -> UserChat {
        try await api.setGroupAvatar(chatId: chatId, photoId: photoId)
    }

    func addGroupMembers(chatId: Int, userIds: [String]) async throws -> UserChat {
        try await api.addGroupMembers(chatId: chatId, userIds: userIds)
    }

    func removeGroupMember(chatId: Int, userId: String) async throws -> UserChat {
        try await api.removeGroupMember(chatId: chatId, userId: userId)
    }

    func setGroupMemberRole(chatId: Int, userId: String, role: UserChatMemberRole) async throws -> UserChat {
        try await api.setGroupMemberRole(chatId: chatId, userId: userId, role: role)
    }

    func leaveGroup(chatId: Int) async throws {
        try await api.leaveGroup(chatId: chatId)
    }

    func setChatMuted(chatId: Int, isMuted: Bool) async throws {
        try await api.setChatMuted(chatId: chatId, isMuted: isMuted)
    }

    func fetchBlockedUserIds() async throws -> Set<String> {
        try await api.fetchBlockedUserIds()
    }

    func blockUser(userId: String) async throws -> Bool {
        try await api.blockUser(userId: userId)
    }

    func unblockUser(userId: String) async throws -> Bool {
        try await api.unblockUser(userId: userId)
    }

    func fetchMutedUserIds() async throws -> Set<String> {
        try await api.fetchMutedUserIds()
    }

    func muteUser(userId: String) async throws -> Bool {
        try await api.muteUser(userId: userId)
    }

    func unmuteUser(userId: String) async throws -> Bool {
        try await api.unmuteUser(userId: userId)
    }

    func fetchMessagingSettings(ownerId: String) async throws -> UserMessagingSettings {
        try await api.fetchMessagingSettings(ownerId: ownerId)
    }

    func setGroupInvitePolicy(
        _ policy: UserGroupInvitePolicy,
        baseVersion: Int,
        ownerId: String
    ) async throws -> UserMessagingSettingsUpdate {
        try await api.setGroupInvitePolicy(policy, baseVersion: baseVersion, ownerId: ownerId)
    }

    func registerPushDevice(token: String) async throws -> Set<String> {
        try await api.registerPushDevice(token: token)
    }
}

actor LocalUserMessagingRepository {
    private var store: MessagingSQLiteStore
    private var storeNamespace: String
    private let legacyStore = UserMessagingLocalStore.shared

    private var persisted: [String: UserMessagingSnapshot] = [:]
    private var cached: [String: UserMessagingSnapshot] = [:]

    init() {
        let namespace = DemoModeStore.cacheNamespace
        storeNamespace = namespace
        store = Self.makeStore(namespace: namespace)
    }

    nonisolated private static func makeStore(namespace: String) -> MessagingSQLiteStore {
        let directory = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("UserMessaging", isDirectory: true)
            .appendingPathComponent(namespace, isDirectory: true)
            ?? URL(fileURLWithPath: NSTemporaryDirectory())

        return MessagingSQLiteStore(
            fileURL: directory.appendingPathComponent("messaging.sqlite")
        )
    }

    private func currentStore() -> MessagingSQLiteStore {
        let namespace = DemoModeStore.cacheNamespace
        guard namespace != storeNamespace else { return store }

        storeNamespace = namespace
        store = Self.makeStore(namespace: namespace)
        cached.removeAll()
        persisted.removeAll()
        return store
    }

    func loadSnapshot(userId: String) async -> UserMessagingSnapshot {
        let store = currentStore()
        if let cached = cached[userId] {
            return cached
        }

        var snapshot = await store.loadSnapshot(userId: userId)

        if snapshot == nil, let legacy = legacyStore.loadSnapshot(for: userId) {
            await store.persist(legacy, previous: nil, userId: userId)
            legacyStore.clearSnapshot(for: userId)
            snapshot = legacy
        }

        let resolved = snapshot ?? .empty
        cached[userId] = resolved
        persisted[userId] = snapshot
        return resolved
    }

    @discardableResult
    func mutate(
        userId: String,
        _ transform: (inout UserMessagingSnapshot) -> Void
    ) async -> UserMessagingSnapshot {
        var snapshot = await loadSnapshot(userId: userId)
        transform(&snapshot)
        cached[userId] = snapshot

        await currentStore().persist(snapshot, previous: persisted[userId], userId: userId)
        persisted[userId] = snapshot
        return snapshot
    }

    func clear(userId: String) async {
        let store = currentStore()
        cached[userId] = nil
        persisted[userId] = nil
        await store.clear(userId: userId)
        legacyStore.clearSnapshot(for: userId)
    }
}

final class UserMessagingRepository {
    private let remote = RemoteUserMessagingRepository()
    private let local = LocalUserMessagingRepository()
    private let websocket = UserMessagingWebSocketClient.shared
    private var pendingDeliveryTask: Task<Void, Never>?
    private var activePhotoUploads: Set<String> = []

    var onSnapshotChange: (@Sendable (String, UserMessagingSnapshot) async -> Void)?

    var onRealtimeEvent: (@Sendable (RealtimeEventEnvelopeDTO) async -> Void)? {
        didSet {
            guard let onRealtimeEvent else {
                websocket.setOnEvent(nil)
                return
            }
            websocket.setOnEvent { event in
                await onRealtimeEvent(event)
            }
        }
    }

    var onConnectionStateChange: (@Sendable (UserMessagingConnectionState) async -> Void)? {
        didSet {
            guard let onConnectionStateChange else {
                websocket.setOnConnectionStateChange(nil)
                return
            }
            websocket.setOnConnectionStateChange { state in
                await onConnectionStateChange(state)
            }
        }
    }

    var onResyncRequired: (@Sendable (Int) async -> Void)? {
        didSet {
            guard let onResyncRequired else {
                websocket.setOnResyncRequired(nil)
                return
            }
            websocket.setOnResyncRequired { cursor in
                await onResyncRequired(cursor)
            }
        }
    }

    func hydrate(userId: String) async -> UserMessagingSnapshot {
        let snapshot = await local.mutate(userId: userId) { snapshot in
            if DemoModeStore.isEnabled {
                snapshot = self.sanitizedDemoSnapshot(snapshot, currentUserId: userId)
            }
            snapshot.syncState.hydratedUserId = userId
        }
        await notifySnapshotChange(userId: userId, snapshot: snapshot)
        pruneOutbox(userId: userId, snapshot: snapshot)
        schedulePendingMutationsDelivery(userId: userId)
        return snapshot
    }

    private func pruneOutbox(userId: String, snapshot: UserMessagingSnapshot) {
        var referenced = Set(snapshot.pendingOperations.flatMap { $0.photos ?? [] }.map(\.fileName))
        for messages in snapshot.messagesByChat.values {
            for message in messages {
                for photo in message.album {
                    if case let .outbox(fileName) = photo.source {
                        referenced.insert(fileName)
                    }
                }
            }
        }
        Task.detached(priority: .utility) {
            UserMessagingPhotoOutbox.prune(userId: userId, keeping: referenced)
        }
    }

    func refreshChats(userId: String, seedingSyncCursor: Bool = false) async throws -> UserMessagingSnapshot {
        let chats = DemoModeStore.isEnabled ? nil : try await remote.fetchChats()

        let snapshot = await local.mutate(userId: userId) { snapshot in
            if let chats {
                snapshot = UserMessagingReducer.replaceChats(in: snapshot, chats: chats)
            } else {
                snapshot = self.sanitizedDemoSnapshot(snapshot, currentUserId: userId)
                snapshot = UserMessagingReducer.replaceChats(in: snapshot, chats: snapshot.chats)
            }
            if seedingSyncCursor {
                snapshot.syncState.cursor = max(
                    snapshot.syncState.cursor,
                    snapshot.chats.compactMap(\.lastEventId).max() ?? 0
                )
            }
            snapshot.syncState.hydratedUserId = userId
        }
        await notifySnapshotChange(userId: userId, snapshot: snapshot)
        return snapshot
    }

    func loadMessages(userId: String, chatId: Int, beforeMessageId: Int?, limit: Int) async throws -> UserMessagingSnapshot {
        let page = DemoModeStore.isEnabled
            ? nil
            : try await remote.fetchMessages(chatId: chatId, beforeMessageId: beforeMessageId, limit: limit)

        let snapshot = await local.mutate(userId: userId) { snapshot in
            guard let page else {
                snapshot = self.sanitizedDemoSnapshot(snapshot, currentUserId: userId)
                guard snapshot.chats.contains(where: { $0.id == chatId }) else { return }

                if snapshot.messagesByChat[String(chatId)] == nil {
                    let demoSnapshot = DemoDataFactory.userMessagingSnapshot(currentUserId: userId)
                    snapshot.messagesByChat[String(chatId)] = demoSnapshot.messagesByChat[String(chatId)] ?? []
                }
                var pagination = snapshot.paginationByChat[String(chatId)] ?? .empty
                pagination.hasLoadedInitialPage = true
                pagination.reachedHistoryEnd = true
                pagination.isLoadingMore = false
                pagination.nextBeforeMessageId = nil
                snapshot.paginationByChat[String(chatId)] = pagination
                return
            }

            snapshot = UserMessagingReducer.mergeMessagesPage(into: snapshot, page: page)
        }
        await notifySnapshotChange(userId: userId, snapshot: snapshot)
        return snapshot
    }

    func resolveDirectChat(userId: String, peerUserId: String) async throws -> (snapshot: UserMessagingSnapshot, resolution: UserDirectChatResolution) {
        let remoteResolution = DemoModeStore.isEnabled
            ? nil
            : try await remote.resolveDirectChat(peerUserId: peerUserId)

        var resolution: UserDirectChatResolution?
        let snapshot = await local.mutate(userId: userId) { snapshot in
            guard let remoteResolution else {
                snapshot = self.sanitizedDemoSnapshot(snapshot, currentUserId: userId)

                if let chat = snapshot.chats.first(where: { $0.peer.userId == peerUserId }) {
                    let route = UserMessagingRoute(chatId: chat.id, peerUserId: chat.peer.userId, initialPeer: chat.peer)
                    resolution = UserDirectChatResolution(route: route, chat: chat, peer: chat.peer, isDraft: false)
                    return
                }

                let publicProfile = DemoDataFactory.publicUsers.first(where: { $0.userId == peerUserId })
                let peer = UserChatPeer(
                    userId: peerUserId,
                    firstName: publicProfile?.firstName ?? "Демо",
                    lastName: publicProfile?.lastName ?? "Пользователь",
                    avatarURL: publicProfile?.avatar_url,
                    status: publicProfile?.status,
                    emojiId: publicProfile?.emoji_id,
                    isPublic: true
                )
                snapshot = UserMessagingReducer.registerDraftChat(in: snapshot, peerUserId: peerUserId, peer: peer)
                let route = UserMessagingRoute(chatId: nil, peerUserId: peerUserId, initialPeer: peer)
                resolution = UserDirectChatResolution(route: route, chat: nil, peer: peer, isDraft: true)
                return
            }

            if let chat = remoteResolution.chat {
                snapshot = UserMessagingReducer.replaceChats(in: snapshot, chats: self.mergeChat(chat, into: snapshot.chats))
            } else {
                snapshot = UserMessagingReducer.registerDraftChat(
                    in: snapshot,
                    peerUserId: remoteResolution.peer.userId,
                    peer: remoteResolution.peer
                )
            }
            resolution = remoteResolution
        }

        await notifySnapshotChange(userId: userId, snapshot: snapshot)
        if remoteResolution != nil {
            websocket.connectIfNeeded()
        }

        guard let resolution else {
            throw APIClientError.unsupported("Не удалось открыть чат.")
        }
        return (snapshot, resolution)
    }

    func enqueueSend(
        userId: String,
        currentUserId: String,
        chatId: Int,
        peerUserId: String?,
        body: String,
        replyTo: UserMessageReplyPreview?,
        photos: [PendingMessagePhoto] = []
    ) async -> (snapshot: UserMessagingSnapshot, mutation: PendingMessageMutation) {
        var mutation: PendingMessageMutation?
        let snapshot = await local.mutate(userId: userId) { snapshot in
            let result = UserMessagingReducer.enqueuePendingSend(
                in: snapshot,
                chatId: chatId,
                peerUserId: peerUserId,
                currentUserId: currentUserId,
                body: body,
                replyTo: replyTo,
                photos: photos
            )
            snapshot = result.snapshot
            mutation = result.mutation
        }
        await notifySnapshotChange(userId: userId, snapshot: snapshot)
        schedulePendingMutationsDelivery(userId: userId)
        return (snapshot, mutation!)
    }

    func enqueueEdit(userId: String, messageId: Int, body: String) async -> (snapshot: UserMessagingSnapshot, mutation: PendingMessageMutation)? {
        var mutation: PendingMessageMutation?
        let snapshot = await local.mutate(userId: userId) { snapshot in
            guard let result = UserMessagingReducer.enqueuePendingEdit(in: snapshot, messageId: messageId, body: body) else {
                return
            }
            snapshot = result.snapshot
            mutation = result.mutation
        }
        guard let mutation else { return nil }
        await notifySnapshotChange(userId: userId, snapshot: snapshot)
        schedulePendingMutationsDelivery(userId: userId)
        return (snapshot, mutation)
    }

    func enqueueDelete(userId: String, messageId: Int) async -> (snapshot: UserMessagingSnapshot, mutation: PendingMessageMutation)? {
        var mutation: PendingMessageMutation?
        let snapshot = await local.mutate(userId: userId) { snapshot in
            guard let result = UserMessagingReducer.enqueuePendingDelete(in: snapshot, messageId: messageId) else {
                return
            }
            snapshot = result.snapshot
            mutation = result.mutation
        }
        guard let mutation else { return nil }
        await notifySnapshotChange(userId: userId, snapshot: snapshot)
        schedulePendingMutationsDelivery(userId: userId)
        return (snapshot, mutation)
    }

    func enqueueReaction(
        userId: String,
        currentUserId: String,
        messageId: Int,
        emoji: String?
    ) async -> UserMessagingSnapshot? {
        var didEnqueue = false
        let snapshot = await local.mutate(userId: userId) { snapshot in
            guard let result = UserMessagingReducer.enqueuePendingReaction(
                in: snapshot,
                messageId: messageId,
                emoji: emoji,
                currentUserId: currentUserId
            ) else {
                return
            }
            snapshot = result.snapshot
            didEnqueue = true
        }
        guard didEnqueue else { return nil }
        await notifySnapshotChange(userId: userId, snapshot: snapshot)
        schedulePendingMutationsDelivery(userId: userId)
        return snapshot
    }

    func markReactionsSeen(userId: String, chatId: Int) async throws -> UserMessagingSnapshot {
        let snapshot = await local.mutate(userId: userId) { snapshot in
            snapshot = UserMessagingReducer.setUnseenReaction(nil, chatId: chatId, in: snapshot)
        }
        await notifySnapshotChange(userId: userId, snapshot: snapshot)
        if !DemoModeStore.isEnabled {
            try await remote.markReactionsSeen(chatId: chatId)
        }
        return snapshot
    }

    func deleteChat(userId: String, chatId: Int) async throws -> UserMessagingSnapshot {
        let deletedChatId = DemoModeStore.isEnabled
            ? chatId
            : try await remote.deleteChat(chatId: chatId)

        let snapshot = await local.mutate(userId: userId) { snapshot in
            snapshot = UserMessagingReducer.deleteChat(chatId: deletedChatId, in: snapshot)
        }
        await notifySnapshotChange(userId: userId, snapshot: snapshot)
        return snapshot
    }

    private func requireServerForGroups() throws {
        if DemoModeStore.isEnabled {
            throw APIClientError.unsupported("В демо-режиме групповые чаты недоступны.")
        }
    }

    private func store(_ chat: UserChat, userId: String) async -> UserMessagingSnapshot {
        let snapshot = await local.mutate(userId: userId) { snapshot in
            snapshot = UserMessagingReducer.upsertRemoteChat(chat, in: snapshot)
        }
        await notifySnapshotChange(userId: userId, snapshot: snapshot)
        return snapshot
    }

    private var memberRefreshes: [Int: Bool] = [:]

    private func refreshMembersCoalesced(userId: String, chatId: Int) async -> UserMessagingSnapshot? {
        guard memberRefreshes[chatId] == nil else {
            memberRefreshes[chatId] = true
            return nil
        }
        memberRefreshes[chatId] = false
        defer { memberRefreshes[chatId] = nil }

        try? await Task.sleep(for: .milliseconds(300))
        var latest: UserMessagingSnapshot?
        repeat {
            memberRefreshes[chatId] = false
            guard await local.loadSnapshot(userId: userId).chats.contains(where: { $0.id == chatId }),
                  let refreshed = try? await refreshChat(userId: userId, chatId: chatId) else { break }
            latest = refreshed
        } while memberRefreshes[chatId] == true
        return latest
    }

    @discardableResult
    func refreshChat(userId: String, chatId: Int) async throws -> UserMessagingSnapshot {
        try requireServerForGroups()
        return await store(try await remote.fetchChat(chatId: chatId), userId: userId)
    }

    func createGroup(
        userId: String,
        title: String,
        memberUserIds: [String],
        clientChatId: String,
        avatarJPEG: Data?
    ) async throws -> (snapshot: UserMessagingSnapshot, chat: UserChat) {
        try requireServerForGroups()
        let avatarPhotoId = try await uploadGroupAvatar(avatarJPEG)
        let chat = try await remote.createGroup(
            title: title,
            memberUserIds: memberUserIds,
            clientChatId: clientChatId,
            avatarPhotoId: avatarPhotoId
        )
        let snapshot = await store(chat, userId: userId)
        websocket.connectIfNeeded()
        return (snapshot, chat)
    }

    func renameGroup(userId: String, chatId: Int, title: String) async throws -> UserMessagingSnapshot {
        try requireServerForGroups()
        return await store(try await remote.renameGroup(chatId: chatId, title: title), userId: userId)
    }

    func setGroupAvatar(userId: String, chatId: Int, avatarJPEG: Data?) async throws -> UserMessagingSnapshot {
        try requireServerForGroups()
        let photoId = try await uploadGroupAvatar(avatarJPEG)
        return await store(try await remote.setGroupAvatar(chatId: chatId, photoId: photoId), userId: userId)
    }

    private func uploadGroupAvatar(_ jpegData: Data?) async throws -> Int? {
        guard let jpegData else { return nil }
        let photo = try await remote.uploadPhoto(jpegData: jpegData, progress: { _ in })
        guard let photoId = photo.serverId else {
            throw APIClientError.unsupported("Не удалось загрузить фото группы.")
        }
        return photoId
    }

    func addGroupMembers(userId: String, chatId: Int, memberUserIds: [String]) async throws -> UserMessagingSnapshot {
        try requireServerForGroups()
        return await store(try await remote.addGroupMembers(chatId: chatId, userIds: memberUserIds), userId: userId)
    }

    func removeGroupMember(userId: String, chatId: Int, memberUserId: String) async throws -> UserMessagingSnapshot {
        try requireServerForGroups()
        return await store(try await remote.removeGroupMember(chatId: chatId, userId: memberUserId), userId: userId)
    }

    func setGroupMemberRole(
        userId: String,
        chatId: Int,
        memberUserId: String,
        role: UserChatMemberRole
    ) async throws -> UserMessagingSnapshot {
        try requireServerForGroups()
        return await store(
            try await remote.setGroupMemberRole(chatId: chatId, userId: memberUserId, role: role),
            userId: userId
        )
    }

    func leaveGroup(userId: String, chatId: Int) async throws -> UserMessagingSnapshot {
        try requireServerForGroups()
        try await remote.leaveGroup(chatId: chatId)
        let snapshot = await local.mutate(userId: userId) { snapshot in
            snapshot = UserMessagingReducer.deleteChat(chatId: chatId, in: snapshot)
        }
        await notifySnapshotChange(userId: userId, snapshot: snapshot)
        return snapshot
    }

    func setChatMuted(userId: String, chatId: Int, isMuted: Bool) async throws -> UserMessagingSnapshot {
        let previous = await local.loadSnapshot(userId: userId).chats.first { $0.id == chatId }?.isMuted
        guard let previous, previous != isMuted else {
            return await local.loadSnapshot(userId: userId)
        }

        let optimistic = await local.mutate(userId: userId) { snapshot in
            snapshot = UserMessagingReducer.setMuted(isMuted, chatId: chatId, in: snapshot)
        }
        await notifySnapshotChange(userId: userId, snapshot: optimistic)

        guard !DemoModeStore.isEnabled else { return optimistic }

        do {
            try await remote.setChatMuted(chatId: chatId, isMuted: isMuted)
            return await local.loadSnapshot(userId: userId)
        } catch {
            let reverted = await local.mutate(userId: userId) { snapshot in
                guard snapshot.chats.first(where: { $0.id == chatId })?.isMuted == isMuted else { return }
                snapshot = UserMessagingReducer.setMuted(previous, chatId: chatId, in: snapshot)
            }
            await notifySnapshotChange(userId: userId, snapshot: reverted)
            throw error
        }
    }

    func performMutation(userId: String, mutationId: String) async -> UserMessagingSnapshot {
        let snapshot = await local.loadSnapshot(userId: userId)
        guard let mutation = snapshot.pendingOperations.first(where: { $0.id == mutationId }) else {
            return snapshot
        }
        guard mutation.lastError == nil else {
            return snapshot
        }

        if mutation.kind == .react {
            return await performReaction(mutation, userId: userId, snapshot: snapshot)
        }

        if DemoModeStore.isEnabled {
            let queuedSenderUserId = snapshot.messagesByChat[String(mutation.chatId)]?
                .first { $0.localId == mutation.localMessageId }?
                .senderUserId
            let demoPhotos = mutation.photos.map { $0.map(\.localPhoto) }
            let demoHasVideo = demoPhotos?.contains { $0.video != nil } ?? false
            let demoChat: UserChat? = {
                guard mutation.kind == .send, let peerUserId = mutation.peerUserId,
                      let draft = snapshot.draftChatsByPeerUserId[peerUserId] else { return nil }
                let now = Date()
                return UserChat(
                    id: (snapshot.chats.map(\.id).max() ?? 0) + 1,
                    chatType: "direct",
                    peer: draft.peer,
                    lastMessage: nil,
                    unreadCount: 0,
                    lastEventId: nil,
                    createdAt: now,
                    updatedAt: now
                )
            }()
            let serverChatId = demoChat?.id ?? mutation.chatId
            let serverMessage = mutation.body.map { body in
                UserMessage(
                    localId: mutation.localMessageId,
                    messageId: Int(Date().timeIntervalSince1970),
                    chatId: serverChatId,
                    senderUserId: queuedSenderUserId ?? userId,
                    clientMessageId: mutation.clientMessageId,
                    body: demoPhotos != nil && body.isEmpty ? nil : body,
                    messageType: demoPhotos == nil ? "text" : (demoHasVideo ? "media" : "photo"),
                    sentAt: Date(),
                    deliveredAt: Date(),
                    readAt: nil,
                    editedAt: mutation.kind == .edit ? Date() : nil,
                    deletedAt: mutation.kind == .delete ? Date() : nil,
                    version: 1,
                    isDeleted: mutation.kind == .delete,
                    localFailure: nil,
                    replyToMessageId: mutation.replyToMessageId,
                    photos: mutation.kind == .send ? demoPhotos : nil
                )
            }
            let updated = await local.mutate(userId: userId) { snapshot in
                snapshot = UserMessagingReducer.completeMutation(
                    in: snapshot,
                    mutationId: mutation.id,
                    with: serverMessage,
                    resolvedChat: demoChat
                )
            }
            await notifySnapshotChange(userId: userId, snapshot: updated)
            if mutation.kind == .send, let photos = mutation.photos {
                finishPhotoUploads(photos, removingFiles: false)
            }
            if mutation.kind == .send, let messageId = serverMessage?.messageId {
                scheduleDemoPeerReaction(userId: userId, chatId: serverChatId, messageId: messageId)
            }
            return updated
        }

        var serverMessage: UserMessage?
        var resolvedChat: UserChat?
        var failure: String?

        do {
            switch mutation.kind {
            case .send:
                guard let clientMessageId = mutation.clientMessageId,
                      let body = mutation.body else {
                    return snapshot
                }
                let album = try await uploadedAlbum(for: mutation, userId: userId, reupload: false)
                do {
                    (serverMessage, resolvedChat) = try await send(
                        mutation,
                        clientMessageId: clientMessageId,
                        body: body,
                        album: album
                    )
                } catch let error as APIClientError where error.statusCode == 409 && album != nil {
                    await local.mutate(userId: userId) { snapshot in
                        snapshot = UserMessagingReducer.forgetPhotoUploads(in: snapshot, mutationId: mutation.id)
                    }
                    let fresh = try await uploadedAlbum(for: mutation, userId: userId, reupload: true)
                    (serverMessage, resolvedChat) = try await send(
                        mutation,
                        clientMessageId: clientMessageId,
                        body: body,
                        album: fresh
                    )
                }
            case .edit:
                guard let messageId = mutation.messageId,
                      let body = mutation.body else {
                    return snapshot
                }
                serverMessage = try await remote.editMessage(messageId: messageId, body: body)
            case .delete:
                guard let messageId = mutation.messageId else {
                    return snapshot
                }
                serverMessage = try await remote.deleteMessage(messageId: messageId)
            case .react:
                return snapshot
            }
        } catch {
            guard !shouldKeepMutationPendingAfter(error: error) else {
                return snapshot
            }
            failure = error.localizedDescription
        }

        if let photos = mutation.photos, mutation.kind == .send {
            finishPhotoUploads(photos, removingFiles: failure == nil)
        }

        let capturedMessage = serverMessage
        let capturedChat = resolvedChat
        let capturedFailure = failure
        let updated = await local.mutate(userId: userId) { snapshot in
            if let capturedFailure {
                snapshot = UserMessagingReducer.markMutationFailed(
                    in: snapshot,
                    mutationId: mutation.id,
                    error: capturedFailure
                )
            } else {
                snapshot = UserMessagingReducer.completeMutation(
                    in: snapshot,
                    mutationId: mutation.id,
                    with: capturedMessage,
                    resolvedChat: capturedChat
                )
            }
        }
        await notifySnapshotChange(userId: userId, snapshot: updated)
        return updated
    }

    private func send(
        _ mutation: PendingMessageMutation,
        clientMessageId: String,
        body: String,
        album: UploadedAlbum?
    ) async throws -> (UserMessage, UserChat?) {
        let photoIds = album.flatMap { $0.hasVideo ? nil : $0.photoIds }
        let media = album.flatMap { $0.hasVideo ? $0.media : nil }
        if let peerUserId = mutation.peerUserId {
            let result = try await remote.sendDirectMessage(
                peerUserId: peerUserId,
                clientMessageId: clientMessageId,
                body: body,
                replyToMessageId: mutation.replyToMessageId,
                photoIds: photoIds,
                media: media
            )
            return (result.message, result.chat)
        }
        let message = try await remote.sendMessage(
            chatId: mutation.chatId,
            clientMessageId: clientMessageId,
            body: body,
            replyToMessageId: mutation.replyToMessageId,
            photoIds: photoIds,
            media: media
        )
        return (message, nil)
    }

    private struct UploadedAlbum {
        let media: [PostMediaRef]

        var photoIds: [Int] { media.map(\.id) }
        var hasVideo: Bool { media.contains { $0.type == "video" } }
    }

    private func uploadedAlbum(
        for mutation: PendingMessageMutation,
        userId: String,
        reupload: Bool
    ) async throws -> UploadedAlbum? {
        guard let photos = mutation.photos, !photos.isEmpty else { return nil }
        var media: [PostMediaRef] = []
        media.reserveCapacity(photos.count)
        for photo in photos {
            let type = photo.video == nil ? "photo" : "video"
            if !reupload, let uploaded = photo.usableUpload(), let id = uploaded.serverId {
                media.append(PostMediaRef(type: type, id: id))
                continue
            }
            let uploaded = photo.video == nil
                ? try await upload(photo, mutationId: mutation.id, userId: userId)
                : try await uploadVideo(photo, mutationId: mutation.id, userId: userId)
            guard let id = uploaded.serverId else {
                throw APIClientError.unsupported("Сервер вернул вложение без номера.")
            }
            media.append(PostMediaRef(type: type, id: id))
        }
        return UploadedAlbum(media: media)
    }

    private func uploadVideo(
        _ photo: PendingMessagePhoto,
        mutationId: String,
        userId: String
    ) async throws -> UserMessagePhoto {
        let fileName = photo.fileName
        let key = UserMessagingPhotoOutbox.progressKey(for: fileName)
        activePhotoUploads.insert(key)
        ChatMediaUploadProgressCenter.shared.set(0, for: key)
        defer { activePhotoUploads.remove(key) }

        let report: @Sendable (Double) -> Void = { [weak self] fraction in
            Task { @MainActor [weak self] in
                guard let self, self.activePhotoUploads.contains(key) else { return }
                ChatMediaUploadProgressCenter.shared.set(min(fraction, 0.95), for: key)
            }
        }

        let preparedURL = UserMessagingPhotoOutbox.fileURL(for: UserMessagingPhotoOutbox.preparedVideoFileName(for: fileName))
        if !FileManager.default.fileExists(atPath: preparedURL.path) {
            let sourceURL = UserMessagingPhotoOutbox.fileURL(for: UserMessagingPhotoOutbox.videoSourceFileName(for: fileName))
            guard FileManager.default.fileExists(atPath: sourceURL.path) else {
                throw UserMessagingPhotoOutbox.Failure.missingFile
            }
            let prepared = try await VideoPreparation.prepare(source: sourceURL) { report($0 * 0.3) }
            try? FileManager.default.removeItem(at: preparedURL)
            try FileManager.default.moveItem(at: prepared.fileURL, to: preparedURL)
        }

        let payload = try await VideoUploadClient.shared.upload(
            fileURL: preparedURL,
            scope: .messaging,
            resuming: photo.video?.uploadState,
            onStarted: { [weak self] state in
                Task { [weak self] in
                    await self?.local.mutate(userId: userId) { snapshot in
                        snapshot = UserMessagingReducer.recordVideoUploadState(
                            in: snapshot,
                            mutationId: mutationId,
                            fileName: fileName,
                            state: state
                        )
                    }
                }
            },
            progress: { report(0.3 + $0 * 0.65) }
        )
        guard let uploaded = UserMessagingAPI.mapUploadedVideo(payload) else {
            throw APIClientError.unsupported("Сервер вернул видео без обложки.")
        }
        seedImageCache(with: photo.localPhoto, as: uploaded)

        let uploadedAt = Date()
        await local.mutate(userId: userId) { snapshot in
            snapshot = UserMessagingReducer.recordPhotoUpload(
                in: snapshot,
                mutationId: mutationId,
                fileName: fileName,
                uploaded: uploaded,
                at: uploadedAt
            )
        }
        return uploaded
    }

    private func upload(
        _ photo: PendingMessagePhoto,
        mutationId: String,
        userId: String
    ) async throws -> UserMessagePhoto {
        let fileName = photo.fileName
        let key = UserMessagingPhotoOutbox.progressKey(for: fileName)
        let data = try await Task.detached(priority: .userInitiated) {
            try UserMessagingPhotoOutbox.data(for: fileName)
        }.value

        activePhotoUploads.insert(key)
        ChatMediaUploadProgressCenter.shared.set(0, for: key)
        defer { activePhotoUploads.remove(key) }

        let uploaded = try await remote.uploadPhoto(jpegData: data) { [weak self] fraction in
            Task { @MainActor [weak self] in
                guard let self, self.activePhotoUploads.contains(key) else { return }
                ChatMediaUploadProgressCenter.shared.set(min(fraction, 0.95), for: key)
            }
        }
        seedImageCache(with: photo.localPhoto, as: uploaded)

        let uploadedAt = Date()
        await local.mutate(userId: userId) { snapshot in
            snapshot = UserMessagingReducer.recordPhotoUpload(
                in: snapshot,
                mutationId: mutationId,
                fileName: fileName,
                uploaded: uploaded,
                at: uploadedAt
            )
        }
        return uploaded
    }

    private func seedImageCache(with local: UserMessagePhoto, as uploaded: UserMessagePhoto) {
        let cache = ImageCacheService.shared
        if let image = cache.memoryImage(for: local.previewURL) {
            cache.store(image, for: uploaded.previewURL)
        }
        cache.seedDiskCache(copying: local.previewURL, for: uploaded.previewURL)
        cache.seedDiskCache(copying: local.fullURL, for: uploaded.fullURL)
    }

    private func finishPhotoUploads(_ photos: [PendingMessagePhoto], removingFiles: Bool) {
        for photo in photos {
            let key = UserMessagingPhotoOutbox.progressKey(for: photo.fileName)
            activePhotoUploads.remove(key)
            ChatMediaUploadProgressCenter.shared.set(nil, for: key)
        }
        guard removingFiles else { return }
        let fileNames = photos.map(\.fileName)
        Task.detached(priority: .utility) {
            UserMessagingPhotoOutbox.remove(fileNames)
        }
    }

    private func performReaction(
        _ mutation: PendingMessageMutation,
        userId: String,
        snapshot: UserMessagingSnapshot
    ) async -> UserMessagingSnapshot {
        guard let messageId = mutation.messageId else {
            return await finishReaction(mutation, userId: userId, with: nil)
        }

        if DemoModeStore.isEnabled {
            let currentUserId = APIClient.shared.authenticatedUserId ?? userId
            let current = snapshot.messagesByChat[String(mutation.chatId)]?
                .first { $0.localId == mutation.localMessageId }?
                .reactions ?? .empty
            var reactions = current.showing(mine: mutation.reactionEmoji, currentUserId: currentUserId)
            reactions.version = current.version + 1
            let state = UserMessagingReactionState(chatId: mutation.chatId, messageId: messageId, reactions: reactions)
            return await finishReaction(mutation, userId: userId, with: state)
        }

        do {
            let state = try await remote.setReaction(messageId: messageId, emoji: mutation.reactionEmoji)
            return await finishReaction(mutation, userId: userId, with: state)
        } catch {
            guard !shouldKeepMutationPendingAfter(error: error) else {
                return snapshot
            }
            return await finishReaction(mutation, userId: userId, with: nil)
        }
    }

    private func scheduleDemoPeerReaction(userId: String, chatId: Int, messageId: Int) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Double.random(in: 1.5...3)))
            guard let self, DemoModeStore.isEnabled else { return }
            let emoji = ChatReactionCatalog.canonical(ChatReactionCatalog.quick.randomElement() ?? "👍")
            var didReact = false
            let snapshot = await self.local.mutate(userId: userId) { snapshot in
                guard let peerUserId = snapshot.chats.first(where: { $0.id == chatId })?.peer.userId,
                      let reacted = UserMessagingReducer.applyPeerReaction(
                          emoji: emoji,
                          peerUserId: peerUserId,
                          chatId: chatId,
                          messageId: messageId,
                          in: snapshot
                      ) else {
                    return
                }
                snapshot = reacted
                didReact = true
            }
            guard didReact else { return }
            await self.notifySnapshotChange(userId: userId, snapshot: snapshot)
        }
    }

    private func finishReaction(
        _ mutation: PendingMessageMutation,
        userId: String,
        with state: UserMessagingReactionState?
    ) async -> UserMessagingSnapshot {
        let updated = await local.mutate(userId: userId) { snapshot in
            if let state {
                snapshot = UserMessagingReducer.completeReactionMutation(in: snapshot, mutationId: mutation.id, with: state)
            } else {
                snapshot = UserMessagingReducer.abandonReactionMutation(in: snapshot, mutationId: mutation.id)
            }
        }
        await notifySnapshotChange(userId: userId, snapshot: updated)
        return updated
    }

    func retryMutation(userId: String, mutationId: String) async -> UserMessagingSnapshot {
        let snapshot = await local.mutate(userId: userId) { snapshot in
            snapshot = UserMessagingReducer.prepareMutationForRetry(in: snapshot, mutationId: mutationId)
        }
        await notifySnapshotChange(userId: userId, snapshot: snapshot)
        schedulePendingMutationsDelivery(userId: userId)
        return snapshot
    }

    func markRead(userId: String, chatId: Int, upToMessageId: Int) async throws -> UserMessagingSnapshot {
        if !DemoModeStore.isEnabled {
            try await remote.markRead(chatId: chatId, upToMessageId: upToMessageId)
        }

        let snapshot = await local.mutate(userId: userId) { snapshot in
            snapshot = UserMessagingReducer.markChatRead(chatId: chatId, upToMessageId: upToMessageId, in: snapshot)
        }
        await notifySnapshotChange(userId: userId, snapshot: snapshot)
        return snapshot
    }

    func markReadFromList(userId: String, chatId: Int, upToMessageId: Int) async throws -> UserMessagingSnapshot {
        let optimistic = await local.mutate(userId: userId) { snapshot in
            snapshot = UserMessagingReducer.clearUnreadIndicators(chatId: chatId, in: snapshot)
        }
        await notifySnapshotChange(userId: userId, snapshot: optimistic)

        return try await markRead(userId: userId, chatId: chatId, upToMessageId: upToMessageId)
    }

    func setMarkedUnread(userId: String, chatId: Int, isMarkedUnread: Bool) async throws -> UserMessagingSnapshot {
        let previous = await local.loadSnapshot(userId: userId).chats.first { $0.id == chatId }?.isMarkedUnread
        guard let previous, previous != isMarkedUnread else {
            return await local.loadSnapshot(userId: userId)
        }

        let optimistic = await local.mutate(userId: userId) { snapshot in
            snapshot = UserMessagingReducer.setMarkedUnread(isMarkedUnread, chatId: chatId, in: snapshot)
        }
        await notifySnapshotChange(userId: userId, snapshot: optimistic)

        guard !DemoModeStore.isEnabled else { return optimistic }

        do {
            try await remote.setMarkedUnread(chatId: chatId, isMarkedUnread: isMarkedUnread)
            return await local.loadSnapshot(userId: userId)
        } catch {
            let reverted = await local.mutate(userId: userId) { snapshot in
                guard snapshot.chats.first(where: { $0.id == chatId })?.isMarkedUnread == isMarkedUnread else { return }
                snapshot = UserMessagingReducer.setMarkedUnread(previous, chatId: chatId, in: snapshot)
            }
            await notifySnapshotChange(userId: userId, snapshot: reverted)
            throw error
        }
    }

    func processRealtimeEvent(userId: String, currentUserId: String, event: RealtimeEventEnvelopeDTO) async throws -> UserMessagingSnapshot {
        let applied = await local.mutate(userId: userId) { snapshot in
            snapshot = UserMessagingReducer.applyEvent(event, to: snapshot, currentUserId: currentUserId)
        }

        let chatWasKnown = applied.chats.contains(where: { $0.id == event.chatId })
        let needsChatListRefresh = event.eventType == "chat_created"
            || (!chatWasKnown && event.eventType != "chat_deleted")

        guard needsChatListRefresh else {
            await notifySnapshotChange(userId: userId, snapshot: applied)
            if event.eventType == "chat_updated",
               event.payload["membersChanged"]?.decode(Bool.self) == true,
               let refreshed = await refreshMembersCoalesced(userId: userId, chatId: event.chatId) {
                return refreshed
            }
            return applied
        }

        let remoteChats = try await remote.fetchChats()
        let refreshed = await local.mutate(userId: userId) { snapshot in
            snapshot = UserMessagingReducer.replaceChats(in: snapshot, chats: remoteChats)
        }
        await notifySnapshotChange(userId: userId, snapshot: refreshed)
        return refreshed
    }

    func runCatchUpSync(userId: String, currentUserId: String) async throws -> UserMessagingSnapshot {
        if DemoModeStore.isEnabled {
            let snapshot = await local.mutate(userId: userId) { snapshot in
                snapshot = self.sanitizedDemoSnapshot(snapshot, currentUserId: currentUserId)
            }
            await notifySnapshotChange(userId: userId, snapshot: snapshot)
            return snapshot
        }

        var cursor = await local.loadSnapshot(userId: userId).syncState.cursor

        while true {
            let page = try await remote.sync(cursor: cursor)
            await local.mutate(userId: userId) { snapshot in
                for event in page.events {
                    snapshot = UserMessagingReducer.applyEvent(event, to: snapshot, currentUserId: currentUserId)
                }
                snapshot.syncState.cursor = max(snapshot.syncState.cursor, page.nextCursor)
            }
            cursor = page.nextCursor
            if !page.hasMore {
                break
            }
        }

        let remoteChats = try await remote.fetchChats()
        let snapshot = await local.mutate(userId: userId) { snapshot in
            snapshot = UserMessagingReducer.replaceChats(in: snapshot, chats: remoteChats)
        }
        await notifySnapshotChange(userId: userId, snapshot: snapshot)
        schedulePendingMutationsDelivery(userId: userId)
        return snapshot
    }

    func setConnectionState(userId: String, state: UserMessagingConnectionState) async -> UserMessagingSnapshot {
        let snapshot = await local.mutate(userId: userId) { snapshot in
            snapshot = UserMessagingReducer.setConnectionState(state, in: snapshot)
        }
        await notifySnapshotChange(userId: userId, snapshot: snapshot)
        if state == .connected {
            schedulePendingMutationsDelivery(userId: userId)
        }
        return snapshot
    }

    func connectRealtime(cursor: Int) {
        if DemoModeStore.isEnabled {
            return
        }

        websocket.setReplayCursor(cursor)
        websocket.connectIfNeeded(cursor: cursor)
    }

    func reconnectRealtime(cursor: Int) {
        if DemoModeStore.isEnabled {
            return
        }

        websocket.setReplayCursor(cursor)
        websocket.reconnect(cursor: cursor)
    }

    func disconnectRealtime() {
        pendingDeliveryTask?.cancel()
        pendingDeliveryTask = nil
        websocket.disconnect()
    }

    private func schedulePendingMutationsDelivery(userId: String) {
        guard pendingDeliveryTask == nil else { return }

        pendingDeliveryTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.pendingDeliveryTask = nil
            }
            await self.drainPendingMutations(userId: userId)
        }
    }

    private func drainPendingMutations(userId: String) async {
        while !Task.isCancelled {
            let snapshot = await local.loadSnapshot(userId: userId)
            guard let nextMutation = snapshot.pendingOperations.first(where: { $0.lastError == nil }) else {
                return
            }

            let updatedSnapshot = await performMutation(userId: userId, mutationId: nextMutation.id)
            if updatedSnapshot.pendingOperations.contains(where: { $0.id == nextMutation.id && $0.lastError == nil }) {
                guard updatedSnapshot.syncState.connectionState == .connected else {
                    return
                }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func notifySnapshotChange(userId: String, snapshot: UserMessagingSnapshot) async {
        websocket.setReplayCursor(snapshot.syncState.cursor)
        await onSnapshotChange?(userId, snapshot)
    }

    private func sanitizedDemoSnapshot(_ storedSnapshot: UserMessagingSnapshot?, currentUserId: String) -> UserMessagingSnapshot {
        let seedSnapshot = DemoDataFactory.userMessagingSnapshot(currentUserId: currentUserId)
        guard var snapshot = storedSnapshot else {
            return seedSnapshot
        }

        let demoPeerIds = Set(DemoDataFactory.publicUsers.map(\.userId))
            .subtracting([currentUserId])
        let allowedChatIds = Set(
            snapshot.chats
                .filter { demoPeerIds.contains($0.peer.userId) || DemoDataFactory.demoGroupChatIds.contains($0.id) }
                .map(\.id)
        )

        guard !allowedChatIds.isEmpty, allowedChatIds.count == snapshot.chats.count else {
            return seedSnapshot
        }

        snapshot.chats = snapshot.chats.filter { allowedChatIds.contains($0.id) }
        snapshot.messagesByChat = snapshot.messagesByChat.filter { key, _ in
            guard let chatId = Int(key) else { return false }
            return allowedChatIds.contains(chatId)
        }
        snapshot.paginationByChat = snapshot.paginationByChat.filter { key, _ in
            guard let chatId = Int(key) else { return false }
            return allowedChatIds.contains(chatId)
        }
        snapshot.draftChatsByPeerUserId = snapshot.draftChatsByPeerUserId.filter { peerUserId, _ in
            demoPeerIds.contains(peerUserId)
        }
        snapshot.pendingOperations = snapshot.pendingOperations.filter { mutation in
            allowedChatIds.contains(mutation.chatId) || mutation.peerUserId.map { demoPeerIds.contains($0) } == true
        }
        snapshot.syncState.connectionState = .disconnected
        snapshot.syncState.hydratedUserId = currentUserId

        return snapshot
    }

    private func shouldKeepMutationPendingAfter(error: Error) -> Bool {
        if error is URLError {
            return true
        }
        if let apiError = error as? APIClientError {
            return apiError.isTransient
        }
        return false
    }

    private func mergeChat(_ chat: UserChat, into existingChats: [UserChat]) -> [UserChat] {
        var chats = existingChats
        if let index = chats.firstIndex(where: { $0.id == chat.id }) {
            chats[index] = chat
        } else {
            chats.append(chat)
        }
        return chats
    }

    func fetchBlockedUserIds() async throws -> Set<String> {
        if DemoModeStore.isEnabled {
            return DemoModerationStore.blockedUserIds
        }

        return try await remote.fetchBlockedUserIds()
    }

    func blockUser(userId: String) async throws -> Bool {
        if DemoModeStore.isEnabled {
            DemoModerationStore.setBlocked(true, userId: userId)
            return true
        }

        return try await remote.blockUser(userId: userId)
    }

    func unblockUser(userId: String) async throws -> Bool {
        if DemoModeStore.isEnabled {
            DemoModerationStore.setBlocked(false, userId: userId)
            return false
        }

        return try await remote.unblockUser(userId: userId)
    }

    private var demoMessagingSettings = UserMessagingSettings()

    func fetchMessagingSettings(ownerId: String) async throws -> UserMessagingSettings {
        if DemoModeStore.isEnabled {
            return demoMessagingSettings
        }
        return try await remote.fetchMessagingSettings(ownerId: ownerId)
    }

    func setGroupInvitePolicy(
        _ policy: UserGroupInvitePolicy,
        current: UserMessagingSettings,
        ownerId: String
    ) async throws -> UserMessagingSettings {
        if DemoModeStore.isEnabled {
            demoMessagingSettings.groupInvites = policy
            demoMessagingSettings.groupInvitesVersion += 1
            return demoMessagingSettings
        }
        var update = try await remote.setGroupInvitePolicy(
            policy,
            baseVersion: current.groupInvitesVersion,
            ownerId: ownerId
        )
        if !update.applied, update.settings.groupInvites != policy {
            update = try await remote.setGroupInvitePolicy(
                policy,
                baseVersion: update.settings.groupInvitesVersion,
                ownerId: ownerId
            )
        }
        return update.settings
    }

    func registerPushDevice(token: String) async throws {
        guard !DemoModeStore.isEnabled else { return }
        _ = try await remote.registerPushDevice(token: token)
    }

    func fetchMutedUserIds() async throws -> Set<String> {
        if DemoModeStore.isEnabled {
            return DemoModerationStore.mutedUserIds
        }

        return try await remote.fetchMutedUserIds()
    }

    func muteUser(userId: String) async throws -> Bool {
        if DemoModeStore.isEnabled {
            DemoModerationStore.setMuted(true, userId: userId)
            return true
        }

        return try await remote.muteUser(userId: userId)
    }

    func unmuteUser(userId: String) async throws -> Bool {
        if DemoModeStore.isEnabled {
            DemoModerationStore.setMuted(false, userId: userId)
            return false
        }

        return try await remote.unmuteUser(userId: userId)
    }
}
