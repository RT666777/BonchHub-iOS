import Foundation

nonisolated enum MessageDeliveryState: String, Codable, Hashable {
    case pending
    case sent
    case delivered
    case read
    case failed
}

nonisolated enum PendingMessageMutationKind: String, Codable, Hashable {
    case send
    case edit
    case delete
    case react
}

nonisolated enum UserMessagingConnectionState: String, Codable, Hashable {
    case disconnected
    case connecting
    case connected
    case reconnecting
}

nonisolated struct UserChatPeer: Codable, Hashable {
    let userId: String
    let firstName: String?
    let lastName: String?
    let avatarURL: String?
    let status: String?
    let emojiId: String?
    let isPublic: Bool

    var displayName: String {
        let name = [firstName, lastName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return name.isEmpty ? userId : name
    }

    func merging(publicProfile: PublicUserResponse) -> UserChatPeer {
        let normalizedFirstName = publicProfile.firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedLastName = publicProfile.lastName.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedStatus = publicProfile.status?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedAvatarURL = publicProfile.avatar_url?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedEmojiId = publicProfile.emoji_id?.trimmingCharacters(in: .whitespacesAndNewlines)

        return UserChatPeer(
            userId: publicProfile.userId.trimmingCharacters(in: .whitespacesAndNewlines),
            firstName: normalizedFirstName.isEmpty ? firstName : normalizedFirstName,
            lastName: normalizedLastName.isEmpty ? lastName : normalizedLastName,
            avatarURL: (normalizedAvatarURL?.isEmpty == false) ? normalizedAvatarURL : avatarURL,
            status: (normalizedStatus?.isEmpty == false) ? normalizedStatus : status,
            emojiId: (normalizedEmojiId?.isEmpty == false) ? normalizedEmojiId : emojiId,
            isPublic: isPublic
        )
    }

    func merging(chatPeer incomingPeer: UserChatPeer) -> UserChatPeer {
        let normalizedUserId = incomingPeer.userId.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedFirstName = incomingPeer.firstName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedLastName = incomingPeer.lastName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedAvatarURL = incomingPeer.avatarURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedStatus = incomingPeer.status?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedEmojiId = incomingPeer.emojiId?.trimmingCharacters(in: .whitespacesAndNewlines)

        return UserChatPeer(
            userId: normalizedUserId.isEmpty ? userId : normalizedUserId,
            firstName: (normalizedFirstName?.isEmpty == false) ? normalizedFirstName : firstName,
            lastName: (normalizedLastName?.isEmpty == false) ? normalizedLastName : lastName,
            avatarURL: (normalizedAvatarURL?.isEmpty == false) ? normalizedAvatarURL : avatarURL,
            status: (normalizedStatus?.isEmpty == false) ? normalizedStatus : status,
            emojiId: (normalizedEmojiId?.isEmpty == false) ? normalizedEmojiId : emojiId,
            isPublic: incomingPeer.isPublic
        )
    }
}

nonisolated struct UserMessageReplyPreview: Codable, Hashable {
    let messageId: Int
    let senderUserId: String?
    let body: String?
    let isDeleted: Bool
    var photo: UserMessagePhoto?
    var photoCount: Int?

    init(quoting message: UserMessage) {
        let album = message.isDeleted ? [] : message.album
        self.init(
            messageId: message.messageId ?? 0,
            senderUserId: message.senderUserId,
            body: message.isDeleted ? nil : message.body,
            isDeleted: message.isDeleted,
            photo: album.first,
            photoCount: album.isEmpty ? nil : album.count
        )
    }

    init(
        messageId: Int,
        senderUserId: String?,
        body: String?,
        isDeleted: Bool,
        photo: UserMessagePhoto? = nil,
        photoCount: Int? = nil
    ) {
        self.messageId = messageId
        self.senderUserId = senderUserId
        self.body = body
        self.isDeleted = isDeleted
        self.photo = photo
        self.photoCount = photoCount
    }
}

nonisolated struct UserMessageReaction: Codable, Hashable {
    let emoji: String
    var count: Int
    var userIds: [String]
}

nonisolated struct UserMessageReactions: Codable, Hashable {
    var items: [UserMessageReaction]
    var version: Int

    static let empty = UserMessageReactions(items: [], version: 0)

    var isEmpty: Bool { items.isEmpty }

    func mine(currentUserId: String) -> String? {
        items.first { $0.userIds.contains(currentUserId) }?.emoji
    }

    func showing(mine desired: String?, currentUserId: String) -> UserMessageReactions {
        var result = self
        for index in result.items.indices where result.items[index].userIds.contains(currentUserId) {
            result.items[index].userIds.removeAll { $0 == currentUserId }
            result.items[index].count -= 1
        }
        result.items.removeAll { $0.count <= 0 }
        guard let desired else { return result }
        if let index = result.items.firstIndex(where: { $0.emoji == desired }) {
            result.items[index].userIds.append(currentUserId)
            result.items[index].count += 1
        } else {
            result.items.append(UserMessageReaction(emoji: desired, count: 1, userIds: [currentUserId]))
        }
        return result
    }

    static func displayed(
        for message: UserMessage,
        pendingOperations: [PendingMessageMutation],
        currentUserId: String?
    ) -> UserMessageReactions? {
        guard let currentUserId,
              let intent = pendingOperations.last(where: {
                  $0.kind == .react && $0.localMessageId == message.localId
              }) else {
            return message.reactions
        }
        return (message.reactions ?? .empty).showing(mine: intent.reactionEmoji, currentUserId: currentUserId)
    }

    static func newer(_ existing: UserMessageReactions?, _ incoming: UserMessageReactions?) -> UserMessageReactions? {
        guard let existing else { return incoming }
        guard let incoming else { return existing }
        return incoming.version >= existing.version ? incoming : existing
    }
}

nonisolated struct UserMessage: Identifiable, Codable, Hashable {
    let localId: String
    var messageId: Int?
    var chatId: Int
    let senderUserId: String
    var clientMessageId: String?
    var body: String?
    let messageType: String
    var sentAt: Date
    var deliveredAt: Date?
    var readAt: Date?
    var editedAt: Date?
    var deletedAt: Date?
    var version: Int
    var isDeleted: Bool
    var localFailure: String?
    var replyToMessageId: Int?
    var replyTo: UserMessageReplyPreview?
    var reactions: UserMessageReactions?
    var photos: [UserMessagePhoto]?
    var service: UserMessageService?

    init(
        localId: String,
        messageId: Int?,
        chatId: Int,
        senderUserId: String,
        clientMessageId: String?,
        body: String?,
        messageType: String,
        sentAt: Date,
        deliveredAt: Date?,
        readAt: Date?,
        editedAt: Date?,
        deletedAt: Date?,
        version: Int,
        isDeleted: Bool,
        localFailure: String?,
        replyToMessageId: Int? = nil,
        replyTo: UserMessageReplyPreview? = nil,
        reactions: UserMessageReactions? = nil,
        photos: [UserMessagePhoto]? = nil,
        service: UserMessageService? = nil
    ) {
        self.localId = localId
        self.messageId = messageId
        self.chatId = chatId
        self.senderUserId = senderUserId
        self.clientMessageId = clientMessageId
        self.body = body
        self.messageType = messageType
        self.sentAt = sentAt
        self.deliveredAt = deliveredAt
        self.readAt = readAt
        self.editedAt = editedAt
        self.deletedAt = deletedAt
        self.version = version
        self.isDeleted = isDeleted
        self.localFailure = localFailure
        self.replyToMessageId = replyToMessageId
        self.replyTo = replyTo
        self.reactions = reactions
        self.photos = photos
        self.service = service
    }

    var id: String { localId }

    var isService: Bool { service != nil || messageType == "service" }

    var album: [UserMessagePhoto] { photos ?? [] }

    var hasPhotos: Bool { !(photos?.isEmpty ?? true) }

    var canBeRepliedTo: Bool {
        messageId != nil && !isDeleted && !isService
    }

    var canBeReactedTo: Bool {
        messageId != nil && !isDeleted && !isService
    }

    var deliveryState: MessageDeliveryState {
        if localFailure != nil {
            return .failed
        }
        if messageId == nil {
            return .pending
        }
        if readAt != nil {
            return .read
        }
        if deliveredAt != nil {
            return .delivered
        }
        return .sent
    }

    var previewText: String {
        if isDeleted {
            return "Сообщение удалено"
        }
        if isService {
            return service.map(UserMessageServiceText.neutral) ?? "Изменение в группе"
        }
        if hasPhotos {
            return UserMessagePhotoText.summary(album: album, caption: body)
        }
        let trimmedBody = body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmedBody.isEmpty ? "Пустое сообщение" : trimmedBody
    }
}

nonisolated struct UserChatUnseenReaction: Codable, Hashable {
    let messageId: Int
    let userId: String
    let emoji: String
    let reactedAt: Date
    let messageBody: String?
    var messagePhotoCount: Int? = nil
    var messageIsVideo: Bool? = nil
}

nonisolated struct UserChat: Identifiable, Codable, Hashable {
    let id: Int
    let chatType: String
    var peer: UserChatPeer
    var lastMessage: UserMessage?
    var unreadCount: Int
    var lastEventId: Int?
    let createdAt: Date
    var updatedAt: Date
    var isMarkedUnread: Bool = false
    var unseenReaction: UserChatUnseenReaction?
    var members: [UserChatPeer] = []
    var group: UserChatGroupInfo?
    var isMuted: Bool = false

    var isGroup: Bool { group != nil }

    var displayTitle: String { group?.title ?? peer.displayName }

    func member(withId userId: String) -> UserChatPeer? {
        if peer.userId == userId { return peer }
        return members.first { $0.userId == userId }
    }

    var listActivityDate: Date {
        lastMessage?.sentAt ?? createdAt
    }

    var hasUnreadIndicator: Bool {
        unreadCount > 0 || isMarkedUnread || unseenReaction != nil
    }
}

nonisolated extension UserChat {
    private enum CodingKeys: String, CodingKey {
        case id, chatType, peer, lastMessage, unreadCount, lastEventId, createdAt, updatedAt, isMarkedUnread
        case unseenReaction, members, group, isMuted
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        chatType = try container.decode(String.self, forKey: .chatType)
        peer = try container.decode(UserChatPeer.self, forKey: .peer)
        lastMessage = try container.decodeIfPresent(UserMessage.self, forKey: .lastMessage)
        unreadCount = try container.decode(Int.self, forKey: .unreadCount)
        lastEventId = try container.decodeIfPresent(Int.self, forKey: .lastEventId)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        isMarkedUnread = try container.decodeIfPresent(Bool.self, forKey: .isMarkedUnread) ?? false
        unseenReaction = try container.decodeIfPresent(UserChatUnseenReaction.self, forKey: .unseenReaction)
        members = try container.decodeIfPresent([UserChatPeer].self, forKey: .members) ?? []
        group = try container.decodeIfPresent(UserChatGroupInfo.self, forKey: .group)
        isMuted = try container.decodeIfPresent(Bool.self, forKey: .isMuted) ?? false
    }
}

nonisolated struct UserDraftChatState: Codable, Hashable {
    let localChatId: Int
    var peer: UserChatPeer
}

nonisolated struct PendingMessageMutation: Identifiable, Codable, Hashable {
    let id: String
    let kind: PendingMessageMutationKind
    var chatId: Int
    var peerUserId: String?
    let localMessageId: String
    let clientMessageId: String?
    let messageId: Int?
    let body: String?
    let createdAt: Date
    var retryCount: Int
    var lastError: String?
    var replyToMessageId: Int?
    var reactionEmoji: String?
    var photos: [PendingMessagePhoto]?

    init(
        id: String,
        kind: PendingMessageMutationKind,
        chatId: Int,
        peerUserId: String?,
        localMessageId: String,
        clientMessageId: String?,
        messageId: Int?,
        body: String?,
        createdAt: Date,
        retryCount: Int,
        lastError: String?,
        replyToMessageId: Int? = nil,
        reactionEmoji: String? = nil,
        photos: [PendingMessagePhoto]? = nil
    ) {
        self.id = id
        self.kind = kind
        self.chatId = chatId
        self.peerUserId = peerUserId
        self.localMessageId = localMessageId
        self.clientMessageId = clientMessageId
        self.messageId = messageId
        self.body = body
        self.createdAt = createdAt
        self.retryCount = retryCount
        self.lastError = lastError
        self.replyToMessageId = replyToMessageId
        self.reactionEmoji = reactionEmoji
        self.photos = photos
    }

    var isMessageContentMutation: Bool {
        kind != .react
    }
}

nonisolated struct MessagingSyncState: Codable, Hashable {
    var cursor: Int
    var connectionState: UserMessagingConnectionState
    var hydratedUserId: String?

    static let empty = MessagingSyncState(
        cursor: 0,
        connectionState: .disconnected,
        hydratedUserId: nil
    )
}

nonisolated struct UserChatPaginationState: Codable, Hashable {
    var nextBeforeMessageId: Int?
    var hasLoadedInitialPage: Bool
    var isLoadingMore: Bool
    var reachedHistoryEnd: Bool

    static let empty = UserChatPaginationState(
        nextBeforeMessageId: nil,
        hasLoadedInitialPage: false,
        isLoadingMore: false,
        reachedHistoryEnd: false
    )
}

nonisolated struct UserMessagingSnapshot: Codable, Hashable {
    var chats: [UserChat]
    var draftChatsByPeerUserId: [String: UserDraftChatState]
    var messagesByChat: [String: [UserMessage]]
    var paginationByChat: [String: UserChatPaginationState]
    var pendingOperations: [PendingMessageMutation]
    var syncState: MessagingSyncState

    init(
        chats: [UserChat],
        draftChatsByPeerUserId: [String: UserDraftChatState] = [:],
        messagesByChat: [String: [UserMessage]],
        paginationByChat: [String: UserChatPaginationState],
        pendingOperations: [PendingMessageMutation],
        syncState: MessagingSyncState
    ) {
        self.chats = chats
        self.draftChatsByPeerUserId = draftChatsByPeerUserId
        self.messagesByChat = messagesByChat
        self.paginationByChat = paginationByChat
        self.pendingOperations = pendingOperations
        self.syncState = syncState
    }

    private enum CodingKeys: String, CodingKey {
        case chats
        case draftChatsByPeerUserId
        case messagesByChat
        case paginationByChat
        case pendingOperations
        case syncState
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        chats = try container.decode([UserChat].self, forKey: .chats)
        draftChatsByPeerUserId = try container.decodeIfPresent([String: UserDraftChatState].self, forKey: .draftChatsByPeerUserId) ?? [:]
        messagesByChat = try container.decodeIfPresent([String: [UserMessage]].self, forKey: .messagesByChat) ?? [:]
        paginationByChat = try container.decodeIfPresent([String: UserChatPaginationState].self, forKey: .paginationByChat) ?? [:]
        pendingOperations = try container.decodeIfPresent([PendingMessageMutation].self, forKey: .pendingOperations) ?? []
        syncState = try container.decode(MessagingSyncState.self, forKey: .syncState)
    }

    static let empty = UserMessagingSnapshot(
        chats: [],
        draftChatsByPeerUserId: [:],
        messagesByChat: [:],
        paginationByChat: [:],
        pendingOperations: [],
        syncState: .empty
    )
}

nonisolated struct UserDirectChatResolution: Hashable {
    let route: UserMessagingRoute
    let chat: UserChat?
    let peer: UserChatPeer
    let isDraft: Bool
}

nonisolated struct UserDirectMessageSendResult: Hashable {
    let chat: UserChat
    let message: UserMessage
}

nonisolated struct UserMessagingSyncPage: Hashable {
    let events: [RealtimeEventEnvelopeDTO]
    let nextCursor: Int
    let hasMore: Bool
}

nonisolated struct UserMessagingReactionState: Hashable {
    let chatId: Int
    let messageId: Int
    let reactions: UserMessageReactions
}

nonisolated struct UserMessagingMessagesPage: Hashable {
    let chatId: Int
    let messages: [UserMessage]
    let nextBeforeMessageId: Int?
}

nonisolated struct UserMessagingRoute: Hashable, Identifiable {
    let chatId: Int?
    let peerUserId: String
    let initialPeer: UserChatPeer?

    var id: String {
        if let chatId {
            return "chat-\(chatId)"
        }
        return "draft-\(peerUserId)"
    }

    init(chatId: Int?, peerUserId: String, initialPeer: UserChatPeer? = nil) {
        self.chatId = chatId
        self.peerUserId = peerUserId
        self.initialPeer = initialPeer
    }

    static func == (lhs: UserMessagingRoute, rhs: UserMessagingRoute) -> Bool {
        lhs.chatId == rhs.chatId && lhs.peerUserId == rhs.peerUserId
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(chatId)
        hasher.combine(peerUserId)
    }
}

nonisolated enum UserMessagingDateFormatter {
    private static let isoFormatterWithFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let serverTimeZone: TimeZone = TimeZone(identifier: "Europe/Moscow")
        ?? TimeZone(secondsFromGMT: 3 * 3_600)
        ?? .gmt

    private static let zonedFallbackFormatters: [DateFormatter] = makeFormatters(
        formats: [
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd'T'HH:mm:ss.SSSZ",
            "yyyy-MM-dd'T'HH:mm:ss.SSSSSSZ",
            "yyyy-MM-dd'T'HH:mm:ssXXXXX",
            "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX",
            "yyyy-MM-dd'T'HH:mm:ss.SSSSSSXXXXX"
        ],
        timeZone: .gmt
    )

    private static let zonelessFallbackFormatters: [DateFormatter] = makeFormatters(
        formats: [
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm:ss.SSS",
            "yyyy-MM-dd HH:mm:ss.SSSSSS",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm:ss.SSS",
            "yyyy-MM-dd'T'HH:mm:ss.SSSSSS",
            "yyyy-MM-dd"
        ],
        timeZone: serverTimeZone
    )

    private static func makeFormatters(formats: [String], timeZone: TimeZone) -> [DateFormatter] {
        formats.map { format in
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = timeZone
            formatter.dateFormat = format
            return formatter
        }
    }

    static func parse(_ rawValue: String?) -> Date? {
        guard let rawValue else { return nil }

        let normalizedValue = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedValue.isEmpty else { return nil }

        if let numericValue = Double(normalizedValue) {
            let timestamp = normalizedValue.count > 10 ? numericValue / 1_000 : numericValue
            return Date(timeIntervalSince1970: timestamp)
        }

        if let date = isoFormatterWithFractional.date(from: normalizedValue) ?? isoFormatter.date(from: normalizedValue) {
            return date
        }

        for formatter in zonedFallbackFormatters {
            if let date = formatter.date(from: normalizedValue) {
                return date
            }
        }

        for formatter in zonelessFallbackFormatters {
            if let date = formatter.date(from: normalizedValue) {
                return date
            }
        }

        return nil
    }

}
