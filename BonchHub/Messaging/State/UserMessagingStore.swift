import Foundation
import Combine

@MainActor
final class UserMessagingStore: ObservableObject {
    @Published private(set) var chats: [UserChat] = []
    @Published private(set) var draftChatsByPeerUserId: [String: UserDraftChatState] = [:]
    @Published private(set) var messagesByChat: [Int: [UserMessage]] = [:]
    @Published private(set) var pendingOperations: [PendingMessageMutation] = []
    @Published private(set) var connectionState: UserMessagingConnectionState = .disconnected
    @Published private(set) var syncCursor: Int = 0
    @Published private(set) var paginationByChat: [Int: UserChatPaginationState] = [:]
    @Published private(set) var isLoadingChatList = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var blockedUserIds: Set<String> = []
    @Published private(set) var mutedUserIds: Set<String> = []
    @Published private(set) var publicProfilesByUserId: [String: PublicUserResponse] = [:]
    @Published private(set) var messagingSettings: UserMessagingSettings?

    private let repository = UserMessagingRepository()
    private lazy var hydrateUseCase = HydrateUserMessagingFromLocalStore(repository: repository)
    private lazy var loadChatListUseCase = LoadUserChatList(repository: repository)
    private lazy var openDirectChatUseCase = OpenOrCreateDirectChat(repository: repository)
    private lazy var loadMessageHistoryUseCase = LoadMessageHistory(repository: repository)
    private lazy var sendMessageUseCase = SendMessage(repository: repository)
    private lazy var editMessageUseCase = EditMessage(repository: repository)
    private lazy var deleteMessageUseCase = DeleteMessage(repository: repository)
    private lazy var reactToMessageUseCase = ReactToMessage(repository: repository)
    private lazy var deleteChatUseCase = DeleteChat(repository: repository)
    private lazy var markChatReadUseCase = MarkChatRead(repository: repository)
    private lazy var processRealtimeEventUseCase = ProcessRealtimeEvent(repository: repository)
    private lazy var runCatchUpSyncUseCase = RunCatchUpSync(repository: repository)
    private lazy var manageGroupChatUseCase = ManageGroupChat(repository: repository)
    private lazy var setChatMutedUseCase = SetChatMuted(repository: repository)

    private var activeUserId: String?
    private var hasStarted = false
    private var isRunningCatchUpSync = false
    private var loadingChatIds: Set<Int> = []
    private var loadingPublicProfileUserIds: Set<String> = []
    private var lastCatchUpSyncAt: Date?
    private var registeredPushDevice: (userId: String, token: String)?
    private var formerMembersByChat: [Int: [String: UserChatPeer]] = [:]
    private let deviceTokenDefaultsKey = "deviceToken"

    private let minimumCatchUpSyncInterval: TimeInterval = 3

    init() {
        repository.onSnapshotChange = { [weak self] userId, snapshot in
            await self?.handleSnapshotChange(userId: userId, snapshot: snapshot)
        }
        repository.onRealtimeEvent = { [weak self] event in
            await self?.handleRealtimeEvent(event)
        }
        repository.onConnectionStateChange = { [weak self] state in
            await self?.handleConnectionStateChange(state)
        }
        repository.onResyncRequired = { [weak self] cursor in
            await self?.handleResyncRequired(fromCursor: cursor)
        }
    }

    private func handleResyncRequired(fromCursor cursor: Int) async {
        guard activeUserId != nil else { return }
        await reloadChats(forceRefresh: true, seedingSyncCursor: true)
        await reloadBlockedUsers()
        await reloadMutedUsers()
    }

    func prime(userId: String) {
        let trimmed = sanitizedUserId(userId)
        guard let trimmed else { return }

        if activeUserId != trimmed {
            reset()
            activeUserId = trimmed
            formerMembersByChat = FormerGroupMembersCache.load(userId: trimmed)
        }

        Task {
            let snapshot = await hydrateUseCase.execute(userId: trimmed)
            await MainActor.run { self.apply(snapshot) }
        }
    }

    func start(userId: String) async {
        guard let userId = sanitizedUserId(userId) else {
            reset()
            return
        }

        if activeUserId != userId {
            reset()
            activeUserId = userId
            formerMembersByChat = FormerGroupMembersCache.load(userId: userId)
        }

        let hydrated = await hydrateUseCase.execute(userId: userId)
        apply(hydrated)

        if hydrated.syncState.cursor == 0 {
            await reloadChats(forceRefresh: true, seedingSyncCursor: true)
            repository.connectRealtime(cursor: syncCursor)
        } else {
            repository.connectRealtime(cursor: hydrated.syncState.cursor)
            await reloadChats(forceRefresh: true)
        }

        if !hasStarted {
            hasStarted = true
        }

        await reloadBlockedUsers()
        await reloadMutedUsers()
        await reloadMessagingSettings()
        await registerPushDeviceIfNeeded()
    }

    func reconnectIfNeeded(userId: String) async {
        guard let trimmed = sanitizedUserId(userId), activeUserId == trimmed else { return }
        repository.reconnectRealtime(cursor: syncCursor)
    }

    func handleAppDidBecomeActive(userId: String) async {
        guard let trimmed = sanitizedUserId(userId), activeUserId == trimmed else { return }
        repository.reconnectRealtime(cursor: syncCursor)
        await registerPushDeviceIfNeeded()
        await runCatchUpSyncIfNeeded()
    }

    func reloadChats(forceRefresh: Bool, seedingSyncCursor: Bool = false) async {
        guard let userId = activeUserId else { return }
        if isLoadingChatList && !forceRefresh { return }

        isLoadingChatList = true
        defer { isLoadingChatList = false }

        do {
            let snapshot = try await loadChatListUseCase.execute(
                userId: userId,
                seedingSyncCursor: seedingSyncCursor
            )
            apply(snapshot)
            errorMessage = nil
        } catch {
            if chats.isEmpty {
                errorMessage = "Не удалось загрузить чаты."
            }
        }
    }

    func openOrCreateDirectChat(peerUserId: String) async throws -> UserMessagingRoute {
        guard let userId = activeUserId else {
            throw APIClientError.missingSession
        }
        guard let normalizedPeerUserId = sanitizedUserId(peerUserId) else {
            throw APIClientError.unsupported("Не удалось определить пользователя для чата.")
        }

        if let existingChat = existingDirectChat(for: normalizedPeerUserId) {
            let route = UserMessagingRoute(
                chatId: existingChat.id,
                peerUserId: existingChat.peer.userId,
                initialPeer: existingChat.peer
            )
            await loadMessagesIfNeeded(route: route)
            return route
        }

        let result = try await openDirectChatUseCase.execute(
            userId: userId,
            peerUserId: normalizedPeerUserId
        )
        apply(result.snapshot)
        await loadMessagesIfNeeded(route: result.resolution.route)
        return result.resolution.route
    }

    func openOrCreateDirectChat(peer profile: PublicUserResponse) async throws -> UserMessagingRoute {
        guard let normalizedPeerUserId = sanitizedUserId(profile.userId) else {
            throw APIClientError.unsupported("Не удалось определить пользователя для чата.")
        }

        let sanitizedProfile = sanitizedPublicProfile(profile, fallbackUserId: normalizedPeerUserId)
        await PublicProfileCache.shared.insert(sanitizedProfile)
        publicProfilesByUserId[normalizedPeerUserId] = sanitizedProfile

        let route = try await openOrCreateDirectChat(peerUserId: normalizedPeerUserId)
        let normalizedRoutePeerUserId = sanitizedUserId(route.peerUserId) ?? normalizedPeerUserId
        publicProfilesByUserId[normalizedPeerUserId] = sanitizedProfile
        publicProfilesByUserId[normalizedRoutePeerUserId] = sanitizedProfile
        let initialPeer = userChatPeer(from: sanitizedProfile, fallbackUserId: normalizedRoutePeerUserId)
        return UserMessagingRoute(
            chatId: route.chatId,
            peerUserId: normalizedRoutePeerUserId,
            initialPeer: initialPeer
        )
    }

    func loadMessagesIfNeeded(route: UserMessagingRoute) async {
        guard let chatId = persistedChatId(for: route) else { return }
        let pagination = paginationByChat[chatId] ?? .empty
        if pagination.hasLoadedInitialPage { return }
        await loadMessages(chatId: chatId, beforeMessageId: nil)
    }

    func loadOlderMessages(route: UserMessagingRoute) async {
        guard let chatId = persistedChatId(for: route) else { return }
        let pagination = paginationByChat[chatId] ?? .empty
        guard !pagination.reachedHistoryEnd, !pagination.isLoadingMore else { return }
        await loadMessages(chatId: chatId, beforeMessageId: pagination.nextBeforeMessageId)
    }

    func sendMessage(route: UserMessagingRoute, body: String, replyTo: UserMessage? = nil) async {
        guard let userId = activeUserId,
              let currentUserId = currentUserId else { return }

        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBody.isEmpty else { return }
        guard canSendMessages(to: route.peerUserId) else {
            errorMessage = blockedMessageForBlockedPeer
            return
        }

        guard let localChatId = localChatId(for: route) else { return }

        let (snapshot, _) = await sendMessageUseCase.enqueue(
            userId: userId,
            currentUserId: currentUserId,
            chatId: localChatId,
            peerUserId: persistedChatId(for: route) == nil ? route.peerUserId : nil,
            body: trimmedBody,
            replyTo: replyTo.flatMap { $0.canBeRepliedTo ? UserMessageReplyPreview(quoting: $0) : nil }
        )
        apply(snapshot)
    }

    func stagePhotos(_ photos: [PreparedPhoto]) async -> [PendingMessagePhoto]? {
        guard let userId = activeUserId, !photos.isEmpty else { return nil }
        let album = Array(photos.prefix(UserMessagePhotoText.maximumPhotos))
        let staged: [PendingMessagePhoto]
        do {
            staged = try await Task.detached(priority: .userInitiated) {
                var written: [PendingMessagePhoto] = []
                do {
                    for photo in album {
                        let fileName = try UserMessagingPhotoOutbox.store(photo, userId: userId)
                        var pending = PendingMessagePhoto(
                            fileName: fileName,
                            pixelWidth: photo.pixelWidth,
                            pixelHeight: photo.pixelHeight
                        )
                        if let video = photo.video {
                            let destination = UserMessagingPhotoOutbox.fileURL(
                                for: UserMessagingPhotoOutbox.videoSourceFileName(for: fileName)
                            )
                            try? FileManager.default.removeItem(at: destination)
                            try FileManager.default.moveItem(at: video.sourceURL, to: destination)
                            pending.video = PendingMessageVideo(durationMs: video.durationMs, hasAudio: video.hasAudio)
                        }
                        written.append(pending)
                    }
                } catch {
                    UserMessagingPhotoOutbox.remove(written.map(\.fileName))
                    throw error
                }
                return written
            }.value
        } catch {
            errorMessage = "Не удалось сохранить фото или видео для отправки. Освободите место на устройстве и попробуйте снова."
            return nil
        }

        for (photo, prepared) in zip(staged, album) {
            ImageCacheService.shared.store(prepared.displayImage, for: photo.localPhoto.previewURL)
            ChatMediaUploadProgressCenter.shared.set(0, for: UserMessagingPhotoOutbox.progressKey(for: photo.fileName))
        }
        return staged
    }

    @discardableResult
    func sendStagedPhotos(
        _ staged: [PendingMessagePhoto],
        route: UserMessagingRoute,
        caption: String,
        replyTo: UserMessage? = nil
    ) async -> Bool {
        func discard() {
            for photo in staged {
                ChatMediaUploadProgressCenter.shared.set(nil, for: UserMessagingPhotoOutbox.progressKey(for: photo.fileName))
            }
            let fileNames = staged.map(\.fileName)
            Task.detached(priority: .utility) { UserMessagingPhotoOutbox.remove(fileNames) }
        }
        guard let userId = activeUserId,
              let currentUserId = currentUserId,
              !staged.isEmpty,
              let localChatId = localChatId(for: route) else {
            discard()
            return false
        }
        guard canSendMessages(to: route.peerUserId) else {
            discard()
            errorMessage = blockedMessageForBlockedPeer
            return false
        }

        let (snapshot, _) = await sendMessageUseCase.enqueue(
            userId: userId,
            currentUserId: currentUserId,
            chatId: localChatId,
            peerUserId: persistedChatId(for: route) == nil ? route.peerUserId : nil,
            body: caption.trimmingCharacters(in: .whitespacesAndNewlines),
            replyTo: replyTo.flatMap { $0.canBeRepliedTo ? UserMessageReplyPreview(quoting: $0) : nil },
            photos: staged
        )
        apply(snapshot)
        return true
    }

    func reloadBlockedUsers() async {
        do {
            blockedUserIds = try await repository.fetchBlockedUserIds()
        } catch {
            print("[UserMessagingStore] Failed to load blocked users: \(error)")
        }
    }

    func blockUser(_ userId: String) async throws {
        let trimmedUserId = userId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUserId.isEmpty else { return }

        let isBlocked = try await repository.blockUser(userId: trimmedUserId)
        if isBlocked {
            blockedUserIds.insert(trimmedUserId)
        }
    }

    func unblockUser(_ userId: String) async throws {
        let trimmedUserId = userId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUserId.isEmpty else { return }

        let isBlocked = try await repository.unblockUser(userId: trimmedUserId)
        if !isBlocked {
            blockedUserIds.remove(trimmedUserId)
        }
    }

    func reloadMutedUsers() async {
        do {
            mutedUserIds = try await repository.fetchMutedUserIds()
        } catch {
            print("[UserMessagingStore] Failed to load muted users: \(error)")
        }
    }

    func muteUser(_ userId: String) async throws {
        try await setMuted(true, userId: userId)
    }

    func unmuteUser(_ userId: String) async throws {
        try await setMuted(false, userId: userId)
    }

    private func setMuted(_ isMuted: Bool, userId: String) async throws {
        let trimmedUserId = userId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUserId.isEmpty else { return }

        let wasMuted = mutedUserIds.contains(trimmedUserId)
        applyMuted(isMuted, userId: trimmedUserId)
        do {
            let confirmed = isMuted
                ? try await repository.muteUser(userId: trimmedUserId)
                : try await repository.unmuteUser(userId: trimmedUserId)
            applyMuted(confirmed, userId: trimmedUserId)
        } catch {
            if mutedUserIds.contains(trimmedUserId) == isMuted {
                applyMuted(wasMuted, userId: trimmedUserId)
            }
            throw error
        }
    }

    private func applyMuted(_ isMuted: Bool, userId: String) {
        if isMuted {
            mutedUserIds.insert(userId)
        } else {
            mutedUserIds.remove(userId)
        }
    }

    var isActive: Bool { activeUserId != nil }

    @discardableResult
    func reloadMessagingSettings() async -> Bool {
        guard let userId = activeUserId else { return false }
        do {
            let settings = try await repository.fetchMessagingSettings(ownerId: userId)
            guard activeUserId == userId else { return false }
            messagingSettings = settings
            return true
        } catch {
            print("[UserMessagingStore] Failed to load messaging settings: \(error)")
            return false
        }
    }

    func setGroupInvitePolicy(_ policy: UserGroupInvitePolicy) async throws {
        let userId = try requireActiveUserId()
        let previous = messagingSettings ?? UserMessagingSettings()
        guard previous.groupInvites != policy || messagingSettings == nil else { return }

        var optimistic = previous
        optimistic.groupInvites = policy
        messagingSettings = optimistic
        do {
            let confirmed = try await repository.setGroupInvitePolicy(
                policy,
                current: previous,
                ownerId: userId
            )
            guard activeUserId == userId else { return }
            messagingSettings = confirmed
        } catch {
            if activeUserId == userId, messagingSettings?.groupInvites == policy {
                messagingSettings = previous
            }
            throw error
        }
    }

    private func registerPushDeviceIfNeeded() async {
        guard let userId = activeUserId,
              let token = UserDefaults.standard.string(forKey: deviceTokenDefaultsKey)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty else { return }
        if let registered = registeredPushDevice, registered.userId == userId, registered.token == token {
            return
        }
        do {
            try await repository.registerPushDevice(token: token)
            guard activeUserId == userId else { return }
            registeredPushDevice = (userId, token)
        } catch {
            print("[UserMessagingStore] Failed to register the push device: \(error)")
        }
    }

    func isUserBlocked(_ userId: String) -> Bool {
        blockedUserIds.contains(userId.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func isUserMuted(_ userId: String) -> Bool {
        mutedUserIds.contains(userId.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func canSendMessages(to userId: String) -> Bool {
        !isUserBlocked(userId)
    }

    func composerPlaceholder(for route: UserMessagingRoute) -> String {
        canSendMessages(to: route.peerUserId) ? "Сообщение" : "Разблокируйте пользователя, чтобы писать"
    }

    func editMessage(messageId: Int, body: String) async {
        guard let userId = activeUserId else { return }
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let isAlbum = messagesByChat.values.contains { messages in
            messages.contains { $0.messageId == messageId && $0.hasPhotos }
        }
        guard !trimmedBody.isEmpty || isAlbum,
              let (snapshot, _) = await editMessageUseCase.enqueue(userId: userId, messageId: messageId, body: trimmedBody) else {
            return
        }
        apply(snapshot)
    }

    func deleteMessage(messageId: Int) async {
        guard let userId = activeUserId,
              let (snapshot, _) = await deleteMessageUseCase.enqueue(userId: userId, messageId: messageId) else {
            return
        }
        apply(snapshot)
    }

    func displayedReactions(for message: UserMessage) -> UserMessageReactions? {
        UserMessageReactions.displayed(
            for: message,
            pendingOperations: pendingOperations,
            currentUserId: currentUserId
        )
    }

    func myReaction(on message: UserMessage) -> String? {
        guard let currentUserId else { return nil }
        return displayedReactions(for: message)?.mine(currentUserId: currentUserId)
    }

    func toggleReaction(_ emoji: String, on message: UserMessage) async {
        let canonical = ChatReactionCatalog.canonical(emoji)
        await setReaction(myReaction(on: message) == canonical ? nil : canonical, on: message)
    }

    func setReaction(_ emoji: String?, on message: UserMessage) async {
        guard let userId = activeUserId,
              let currentUserId,
              let messageId = message.messageId,
              message.canBeReactedTo else {
            return
        }
        guard let snapshot = await reactToMessageUseCase.enqueue(
            userId: userId,
            currentUserId: currentUserId,
            messageId: messageId,
            emoji: emoji
        ) else {
            return
        }
        apply(snapshot)
    }

    var groupChats: [UserChat] {
        chats.filter(\.isGroup)
    }

    @discardableResult
    func createGroupChat(
        title: String,
        memberUserIds: [String],
        clientChatId: String = UUID().uuidString,
        avatarJPEG: Data? = nil
    ) async throws -> UserMessagingRoute {
        let userId = try requireActiveUserId()
        let (snapshot, chat) = try await manageGroupChatUseCase.create(
            userId: userId,
            title: title,
            memberUserIds: memberUserIds,
            clientChatId: clientChatId,
            avatarJPEG: avatarJPEG
        )
        apply(snapshot)
        return UserMessagingRoute(chat: chat)
    }

    func refreshChat(chatId: Int) async throws {
        apply(try await manageGroupChatUseCase.refresh(userId: try requireActiveUserId(), chatId: chatId))
    }

    func renameGroupChat(chatId: Int, title: String) async throws {
        apply(try await manageGroupChatUseCase.rename(userId: try requireActiveUserId(), chatId: chatId, title: title))
    }

    func setGroupChatAvatar(chatId: Int, avatarJPEG: Data?) async throws {
        apply(
            try await manageGroupChatUseCase.setAvatar(
                userId: try requireActiveUserId(),
                chatId: chatId,
                avatarJPEG: avatarJPEG
            )
        )
    }

    func addGroupChatMembers(chatId: Int, memberUserIds: [String]) async throws {
        apply(
            try await manageGroupChatUseCase.addMembers(
                userId: try requireActiveUserId(),
                chatId: chatId,
                memberUserIds: memberUserIds
            )
        )
    }

    func removeGroupChatMember(chatId: Int, memberUserId: String) async throws {
        apply(
            try await manageGroupChatUseCase.removeMember(
                userId: try requireActiveUserId(),
                chatId: chatId,
                memberUserId: memberUserId
            )
        )
    }

    func setGroupChatMemberRole(chatId: Int, memberUserId: String, role: UserChatMemberRole) async throws {
        apply(
            try await manageGroupChatUseCase.setRole(
                userId: try requireActiveUserId(),
                chatId: chatId,
                memberUserId: memberUserId,
                role: role
            )
        )
    }

    func leaveGroupChat(chatId: Int) async throws {
        apply(try await manageGroupChatUseCase.leave(userId: try requireActiveUserId(), chatId: chatId))
    }

    func setChatMuted(_ isMuted: Bool, chatId: Int) async throws {
        apply(
            try await setChatMutedUseCase.execute(
                userId: try requireActiveUserId(),
                chatId: chatId,
                isMuted: isMuted
            )
        )
    }

    func memberDisplayName(_ userId: String, in chat: UserChat) -> String? {
        memberPeer(userId, in: chat)?.displayName
    }

    func memberPeer(_ userId: String, in chat: UserChat) -> UserChatPeer? {
        if let member = chat.members.first(where: { $0.userId == userId }) {
            return resolvedPeer(member)
        }
        if let former = formerMembersByChat[chat.id]?[userId] {
            return resolvedPeer(former)
        }
        return publicProfilePeer(for: userId)
    }

    private func rememberFormerMembers(previous: [UserChat], next: [UserChat]) {
        guard let userId = activeUserId else { return }
        let previousById = Dictionary(previous.filter(\.isGroup).map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        var changed = false
        for chat in next where chat.isGroup {
            guard let old = previousById[chat.id], old.members != chat.members else { continue }
            let currentIds = Set(chat.members.map(\.userId))
            var former = formerMembersByChat[chat.id] ?? [:]
            for member in old.members where !currentIds.contains(member.userId) {
                former[member.userId] = member
                changed = true
            }
            for id in currentIds where former.removeValue(forKey: id) != nil {
                changed = true
            }
            formerMembersByChat[chat.id] = former.isEmpty ? nil : former
        }
        if changed {
            FormerGroupMembersCache.save(formerMembersByChat, userId: userId)
        }
    }

    func serviceText(for message: UserMessage, in chat: UserChat) -> String? {
        guard let service = message.service else { return nil }
        return UserMessageServiceText.text(
            for: service,
            actorUserId: message.senderUserId,
            currentUserId: currentUserId,
            name: { memberDisplayName($0, in: chat) }
        )
    }

    private func requireActiveUserId() throws -> String {
        guard let activeUserId else { throw APIClientError.missingSession }
        return activeUserId
    }

    func deleteDirectChat(with peerUserId: String) async throws {
        guard let userId = activeUserId else {
            throw APIClientError.missingSession
        }
        guard let chat = existingDirectChat(for: peerUserId) else {
            throw APIClientError.unsupported("Чат уже удалён.")
        }

        let snapshot = try await deleteChatUseCase.execute(userId: userId, chatId: chat.id)
        apply(snapshot)
    }

    func retryMutation(_ mutation: PendingMessageMutation) async {
        guard let userId = activeUserId else { return }
        let snapshot = await repository.retryMutation(userId: userId, mutationId: mutation.id)
        apply(snapshot)
    }

    func markChatReadIfNeeded(route: UserMessagingRoute) async {
        guard let userId = activeUserId,
              let currentUserId = currentUserId,
              let chatId = persistedChatId(for: route) else {
            return
        }

        let target: UserMessage?
        if chat(for: chatId)?.isGroup == true {
            let hasUnread = (chat(for: chatId)?.unreadCount ?? 0) > 0
            target = hasUnread ? messagesByChat[chatId]?.last(where: { $0.messageId != nil }) : nil
        } else {
            target = messagesByChat[chatId]?.last(where: { $0.senderUserId != currentUserId && $0.messageId != nil && $0.readAt == nil })
        }
        guard let message = target, let messageId = message.messageId else {
            if chat(for: chatId)?.isMarkedUnread == true {
                await setMarkedUnreadIgnoringFailure(false, chatId: chatId, userId: userId)
            }
            if chat(for: chatId)?.unseenReaction != nil {
                await markReactionsSeenIgnoringFailure(chatId: chatId, userId: userId)
            }
            return
        }

        do {
            let snapshot = try await markChatReadUseCase.execute(userId: userId, chatId: chatId, upToMessageId: messageId)
            apply(snapshot)
        } catch {
            print("[UserMessagingStore] Failed to mark chat read: \(error)")
        }
    }

    func markChatRead(chatId: Int) async throws {
        guard let userId = activeUserId, let chat = chat(for: chatId) else { return }

        guard chat.unreadCount > 0 else {
            if chat.isMarkedUnread {
                apply(try await repository.setMarkedUnread(userId: userId, chatId: chatId, isMarkedUnread: false))
            }
            if chat.unseenReaction != nil {
                apply(try await repository.markReactionsSeen(userId: userId, chatId: chatId))
            }
            return
        }

        let upToMessageId = chat.lastMessage?.messageId
            ?? messagesByChat[chatId]?.last(where: { $0.messageId != nil })?.messageId
        guard let upToMessageId else { return }

        do {
            apply(try await repository.markReadFromList(userId: userId, chatId: chatId, upToMessageId: upToMessageId))
        } catch {
            await reloadChats(forceRefresh: true)
            throw error
        }
    }

    func markChatUnread(chatId: Int) async throws {
        guard let userId = activeUserId else { return }
        apply(try await repository.setMarkedUnread(userId: userId, chatId: chatId, isMarkedUnread: true))
    }

    private func markReactionsSeenIgnoringFailure(chatId: Int, userId: String) async {
        do {
            apply(try await repository.markReactionsSeen(userId: userId, chatId: chatId))
        } catch {
            print("[UserMessagingStore] Failed to mark reactions seen: \(error)")
        }
    }

    private func setMarkedUnreadIgnoringFailure(_ isMarkedUnread: Bool, chatId: Int, userId: String) async {
        do {
            apply(try await repository.setMarkedUnread(userId: userId, chatId: chatId, isMarkedUnread: isMarkedUnread))
        } catch {
            print("[UserMessagingStore] Failed to update unread mark: \(error)")
        }
    }

    var unreadBadgeCount: Int {
        chats.reduce(0) { total, chat in
            guard !chat.isMuted, !isUserMuted(chat.peer.userId) else { return total }
            if chat.unreadCount > 0 { return total + chat.unreadCount }
            return chat.isMarkedUnread ? total + 1 : total
        }
    }

    func chat(for chatId: Int) -> UserChat? {
        chats.first(where: { $0.id == chatId })
    }

    func chat(for route: UserMessagingRoute) -> UserChat? {
        if let chatId = persistedChatId(for: route) {
            return chat(for: chatId)
        }
        return nil
    }

    func hasDirectChat(with peerUserId: String) -> Bool {
        existingDirectChat(for: peerUserId) != nil
    }

    func peer(for route: UserMessagingRoute) -> UserChatPeer? {
        if let chat = chat(for: route) {
            return bestAvailablePeer(
                primary: resolvedPeer(chat.peer),
                profilePeer: publicProfilePeer(for: route.peerUserId),
                initialPeer: route.initialPeer.map(resolvedPeer)
            )
        }

        let draftPeer = draftPeer(for: route.peerUserId).map(resolvedPeer)
        let profilePeer = publicProfilePeer(for: route.peerUserId)
        let initialPeer = route.initialPeer.map(resolvedPeer)

        return bestAvailablePeer(
            primary: draftPeer,
            profilePeer: profilePeer,
            initialPeer: initialPeer
        )
    }

    func resolvedPeer(for chat: UserChat) -> UserChatPeer {
        resolvedPeer(chat.peer)
    }

    func messages(for route: UserMessagingRoute) -> [UserMessage] {
        guard let localChatId = localChatId(for: route) else { return [] }
        return messagesByChat[localChatId] ?? []
    }

    func pendingMutation(for message: UserMessage) -> PendingMessageMutation? {
        pendingOperations.first { $0.isMessageContentMutation && $0.localMessageId == message.localId }
    }

    func reset() {
        repository.disconnectRealtime()
        chats = []
        draftChatsByPeerUserId = [:]
        messagesByChat = [:]
        pendingOperations = []
        connectionState = .disconnected
        syncCursor = 0
        paginationByChat = [:]
        isLoadingChatList = false
        errorMessage = nil
        blockedUserIds = []
        mutedUserIds = []
        publicProfilesByUserId = [:]
        messagingSettings = nil
        registeredPushDevice = nil
        formerMembersByChat = [:]
        loadingChatIds = []
        loadingPublicProfileUserIds = []
        hasStarted = false
    }

    private func loadMessages(chatId: Int, beforeMessageId: Int?) async {
        guard let userId = activeUserId, !loadingChatIds.contains(chatId) else { return }
        loadingChatIds.insert(chatId)
        setPaginationLoading(chatId: chatId, isLoading: true)
        defer {
            loadingChatIds.remove(chatId)
            setPaginationLoading(chatId: chatId, isLoading: false)
        }

        do {
            let snapshot = try await loadMessageHistoryUseCase.execute(userId: userId, chatId: chatId, beforeMessageId: beforeMessageId)
            apply(snapshot)
        } catch {
            print("[UserMessagingStore] Failed to load messages for chat \(chatId): \(error)")
        }
    }

    private func runCatchUpSync() async {
        guard let userId = activeUserId,
              let currentUserId = currentUserId,
              !isRunningCatchUpSync else { return }

        isRunningCatchUpSync = true
        defer { isRunningCatchUpSync = false }

        do {
            let snapshot = try await runCatchUpSyncUseCase.execute(userId: userId, currentUserId: currentUserId)
            lastCatchUpSyncAt = Date()
            apply(snapshot)
        } catch {
            print("[UserMessagingStore] Failed to sync messaging events: \(error)")
        }
    }

    private func runCatchUpSyncIfNeeded() async {
        if let lastCatchUpSyncAt,
           Date().timeIntervalSince(lastCatchUpSyncAt) < minimumCatchUpSyncInterval {
            return
        }
        await runCatchUpSync()
    }

    private func handleRealtimeEvent(_ event: RealtimeEventEnvelopeDTO) async {
        guard let userId = activeUserId,
              let currentUserId = currentUserId else { return }
        do {
            let snapshot = try await processRealtimeEventUseCase.execute(userId: userId, currentUserId: currentUserId, event: event)
            await MainActor.run {
                self.apply(snapshot)
            }
        } catch {
            print("[UserMessagingStore] Failed to process realtime event: \(error)")
        }
    }

    private func handleConnectionStateChange(_ state: UserMessagingConnectionState) async {
        guard let userId = activeUserId else { return }
        let previousState = connectionState
        let snapshot = await repository.setConnectionState(userId: userId, state: state)
        await MainActor.run {
            self.apply(snapshot)
        }
        guard state == .connected, previousState != .connected else { return }
        await runCatchUpSyncIfNeeded()
    }

    private func handleSnapshotChange(userId: String, snapshot: UserMessagingSnapshot) async {
        guard activeUserId == userId else { return }
        await MainActor.run {
            self.apply(snapshot)
        }
    }

    private func apply(_ snapshot: UserMessagingSnapshot) {
        let nextMessagesByChat = snapshot.messagesByChat.reduce(into: [Int: [UserMessage]]()) { partialResult, element in
            if let key = Int(element.key) {
                partialResult[key] = element.value
            }
        }
        let nextPaginationByChat = snapshot.paginationByChat.reduce(into: [Int: UserChatPaginationState]()) { partialResult, element in
            if let key = Int(element.key) {
                partialResult[key] = element.value
            }
        }

        if chats != snapshot.chats {
            rememberFormerMembers(previous: chats, next: snapshot.chats)
            chats = snapshot.chats
        }
        if draftChatsByPeerUserId != snapshot.draftChatsByPeerUserId {
            draftChatsByPeerUserId = snapshot.draftChatsByPeerUserId
        }
        if messagesByChat != nextMessagesByChat {
            messagesByChat = nextMessagesByChat
        }
        if pendingOperations != snapshot.pendingOperations {
            pendingOperations = snapshot.pendingOperations
        }
        if connectionState != snapshot.syncState.connectionState {
            connectionState = snapshot.syncState.connectionState
        }
        if syncCursor != snapshot.syncState.cursor {
            syncCursor = snapshot.syncState.cursor
        }
        if paginationByChat != nextPaginationByChat {
            paginationByChat = nextPaginationByChat
        }
        syncPublicProfiles(with: snapshot)
        prewarmAvatarImages(from: snapshot)
    }

    private func setPaginationLoading(chatId: Int, isLoading: Bool) {
        var state = paginationByChat[chatId] ?? .empty
        state.isLoadingMore = isLoading
        paginationByChat[chatId] = state
    }

    private func sanitizedUserId(_ userId: String) -> String? {
        let trimmed = userId.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func sanitizedPublicProfile(_ profile: PublicUserResponse, fallbackUserId: String) -> PublicUserResponse {
        var sanitized = profile.trimmingWhitespace()
        if sanitized.userId.isEmpty {
            sanitized.userId = fallbackUserId
        }
        return sanitized
    }

    private var currentUserId: String? {
        APIClient.shared.authenticatedUserId ?? activeUserId
    }

    private var blockedMessageForBlockedPeer: String {
        "Вы заблокировали этого пользователя. Разблокируйте его, чтобы писать сообщения."
    }

    private func persistedChatId(for route: UserMessagingRoute) -> Int? {
        if let chatId = route.chatId {
            return chatId
        }
        if let existingChat = existingDirectChat(for: route.peerUserId) {
            return existingChat.id
        }
        return nil
    }

    private func localChatId(for route: UserMessagingRoute) -> Int? {
        if let chatId = persistedChatId(for: route) {
            return chatId
        }
        guard let normalizedPeerUserId = sanitizedUserId(route.peerUserId) else {
            return nil
        }

        return draftChatsByPeerUserId[normalizedPeerUserId]?.localChatId
            ?? draftChatsByPeerUserId.first(where: {
                sanitizedUserId($0.key) == normalizedPeerUserId
            })?.value.localChatId
    }

    private func draftPeer(for peerUserId: String) -> UserChatPeer? {
        guard let normalizedPeerUserId = sanitizedUserId(peerUserId) else {
            return nil
        }

        return draftChatsByPeerUserId[normalizedPeerUserId]?.peer
            ?? draftChatsByPeerUserId.first(where: {
                sanitizedUserId($0.key) == normalizedPeerUserId ||
                sanitizedUserId($0.value.peer.userId) == normalizedPeerUserId
            })?.value.peer
    }

    private func existingDirectChat(for peerUserId: String) -> UserChat? {
        guard let normalizedPeerUserId = sanitizedUserId(peerUserId) else {
            return nil
        }

        return chats.first(where: {
            !$0.isGroup && sanitizedUserId($0.peer.userId) == normalizedPeerUserId
        })
    }

    private func resolvedPeer(_ peer: UserChatPeer) -> UserChatPeer {
        guard let normalizedUserId = sanitizedUserId(peer.userId),
              let publicProfile = publicProfilesByUserId[normalizedUserId] else {
            return peer
        }

        return peer.merging(publicProfile: publicProfile)
    }

    private func bestAvailablePeer(
        primary: UserChatPeer?,
        profilePeer: UserChatPeer?,
        initialPeer: UserChatPeer?
    ) -> UserChatPeer? {
        if let primary {
            var merged = primary
            if let initialPeer {
                merged = merged.merging(chatPeer: initialPeer)
            }
            if let profilePeer {
                merged = merged.merging(chatPeer: profilePeer)
            }
            if hasDisplayableName(merged) {
                return merged
            }
        }

        if let profilePeer, hasDisplayableName(profilePeer) {
            return profilePeer
        }

        if let initialPeer, hasDisplayableName(initialPeer) {
            return initialPeer
        }

        return primary ?? profilePeer ?? initialPeer
    }

    private func hasDisplayableName(_ peer: UserChatPeer) -> Bool {
        let firstName = peer.firstName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let lastName = peer.lastName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let userId = peer.userId.trimmingCharacters(in: .whitespacesAndNewlines)
        return !firstName.isEmpty || !lastName.isEmpty || !userId.isEmpty
    }

    private func publicProfilePeer(for peerUserId: String) -> UserChatPeer? {
        guard let normalizedPeerUserId = sanitizedUserId(peerUserId),
              let profile = publicProfilesByUserId[normalizedPeerUserId] else {
            return nil
        }

        return userChatPeer(from: profile, fallbackUserId: normalizedPeerUserId)
    }

    private func userChatPeer(from profile: PublicUserResponse, fallbackUserId: String) -> UserChatPeer {
        let trimmedUserId = profile.userId.trimmingCharacters(in: .whitespacesAndNewlines)
        return UserChatPeer(
            userId: trimmedUserId.isEmpty ? fallbackUserId : trimmedUserId,
            firstName: profile.firstName,
            lastName: profile.lastName,
            avatarURL: profile.avatar_url,
            status: profile.status,
            emojiId: profile.emoji_id,
            isPublic: true
        )
    }

    private func syncPublicProfiles(with snapshot: UserMessagingSnapshot) {
        let userIds = Set(
            snapshot.chats.filter { !$0.isGroup }.map(\.peer.userId).compactMap(sanitizedUserId)
            + snapshot.draftChatsByPeerUserId.values.map(\.peer.userId).compactMap(sanitizedUserId)
            + unknownGroupAuthors(in: snapshot)
        )

        if !Set(publicProfilesByUserId.keys).isSubset(of: userIds) {
            publicProfilesByUserId = publicProfilesByUserId.filter { userIds.contains($0.key) }
        }

        let nextLoadingPublicProfileUserIds = loadingPublicProfileUserIds.filter { userIds.contains($0) }
        if loadingPublicProfileUserIds != nextLoadingPublicProfileUserIds {
            loadingPublicProfileUserIds = nextLoadingPublicProfileUserIds
        }

        let profileUserIdsToHydrate = userIds.filter {
            publicProfilesByUserId[$0] == nil && !loadingPublicProfileUserIds.contains($0)
        }

        for userId in profileUserIdsToHydrate {
            Task { [weak self] in
                await self?.hydratePublicProfileIfNeeded(userId: userId)
            }
        }
    }

    private func unknownGroupAuthors(in snapshot: UserMessagingSnapshot) -> [String] {
        var result: [String] = []
        for chat in snapshot.chats where chat.isGroup {
            guard let messages = snapshot.messagesByChat[String(chat.id)], !messages.isEmpty else { continue }
            var known = Set(chat.members.map(\.userId))
            if let former = formerMembersByChat[chat.id] { known.formUnion(former.keys) }
            if let currentUserId { known.insert(currentUserId) }
            for message in messages {
                for id in [message.senderUserId] + (message.service?.targetUserIds ?? []) where !known.contains(id) {
                    known.insert(id)
                    if let id = sanitizedUserId(id) { result.append(id) }
                }
            }
        }
        return result
    }

    private func prewarmAvatarImages(from snapshot: UserMessagingSnapshot) {
        let avatarURLs = snapshot.chats
            .compactMap { $0.peer.avatarURL?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !avatarURLs.isEmpty else { return }

        Task.detached(priority: .utility) {
            for avatarURL in avatarURLs {
                guard !Task.isCancelled, let url = URL(string: avatarURL) else { continue }
                _ = await ImageCacheService.shared.image(for: url)
            }
        }
    }

    private func hydratePublicProfileIfNeeded(userId: String) async {
        guard publicProfilesByUserId[userId] == nil else { return }

        if let cachedProfile = await PublicProfileCache.shared.get(userId) {
            publicProfilesByUserId[userId] = cachedProfile
            prewarmAvatarImageIfNeeded(cachedProfile.avatar_url)
            return
        }

        guard !loadingPublicProfileUserIds.contains(userId) else { return }
        loadingPublicProfileUserIds.insert(userId)
        defer { loadingPublicProfileUserIds.remove(userId) }

        guard let loadedProfile = try? await PublicProfileCache.shared.load(
            userId,
            accessContext: .existingDirectChat
        ) else {
            return
        }

        publicProfilesByUserId[userId] = loadedProfile
        prewarmAvatarImageIfNeeded(loadedProfile.avatar_url)
    }

    private func prewarmAvatarImageIfNeeded(_ avatarURL: String?) {
        guard let avatarURL = avatarURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !avatarURL.isEmpty,
              let url = URL(string: avatarURL) else {
            return
        }

        Task.detached(priority: .utility) {
            _ = await ImageCacheService.shared.image(for: url)
        }
    }
}

nonisolated enum FormerGroupMembersCache {
    static let limitPerChat = 300

    private static func key(_ userId: String) -> String {
        "messaging.formerGroupMembers.\(userId)"
    }

    static func load(userId: String) -> [Int: [String: UserChatPeer]] {
        guard let data = UserDefaults.standard.data(forKey: key(userId)),
              let stored = try? JSONDecoder().decode([String: [UserChatPeer]].self, from: data) else {
            return [:]
        }
        return stored.reduce(into: [:]) { result, entry in
            guard let chatId = Int(entry.key) else { return }
            result[chatId] = Dictionary(entry.value.map { ($0.userId, $0) }, uniquingKeysWith: { $1 })
        }
    }

    static func save(_ cache: [Int: [String: UserChatPeer]], userId: String) {
        let stored = cache.reduce(into: [String: [UserChatPeer]]()) { result, entry in
            result[String(entry.key)] = Array(entry.value.values.prefix(limitPerChat))
        }
        guard let data = try? JSONEncoder().encode(stored) else { return }
        UserDefaults.standard.set(data, forKey: key(userId))
    }
}
