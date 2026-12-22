import Foundation

enum UserMessagingListOutgoingStatus: Hashable {
    case none
    case pending
    case sent
    case read
    case failed
}

struct UserMessagingListItem: Identifiable, Hashable {
    let chatId: Int
    let peerUserId: String
    let title: String
    let emojiId: String?
    let avatarURL: String?
    let colorSeed: String
    let timestampText: String?
    let previewText: String
    let previewThumbnail: ChatBubbleThumbnail?
    let currentUserId: String?
    let unreadCount: Int
    let isMarkedUnread: Bool
    let hasUnseenReaction: Bool
    let isMuted: Bool
    let outgoingStatus: UserMessagingListOutgoingStatus
    let isGroup: Bool
    let avatarPlaceholder: Data?
    let previewAuthor: String?

    var id: Int { chatId }

    var hasUnreadIndicator: Bool {
        unreadCount > 0 || isMarkedUnread || hasUnseenReaction
    }

    init(
        chat: UserChat,
        peer: UserChatPeer,
        currentUserId: String?,
        isMuted: Bool,
        senderName: (String) -> String? = { _ in nil },
        serviceText: String? = nil
    ) {
        if let group = chat.group {
            self.init(
                groupChat: chat,
                group: group,
                peer: peer,
                currentUserId: currentUserId,
                isMuted: isMuted,
                senderName: senderName,
                serviceText: serviceText
            )
        } else {
            self.init(directChat: chat, peer: peer, currentUserId: currentUserId, isMuted: isMuted)
        }
    }

    private init(
        groupChat chat: UserChat,
        group: UserChatGroupInfo,
        peer: UserChatPeer,
        currentUserId: String?,
        isMuted: Bool,
        senderName: (String) -> String?,
        serviceText: String?
    ) {
        self.chatId = chat.id
        self.peerUserId = peer.userId
        self.title = group.title
        self.emojiId = nil
        self.avatarURL = group.avatar?.thumbnailURL.absoluteString
        self.avatarPlaceholder = group.avatar?.placeholder
        self.colorSeed = group.title
        self.isGroup = true
        if let sentAt = chat.lastMessage?.sentAt {
            self.timestampText = ChatDateFormatter.listTimestamp(for: sentAt, rawDate: "", rawTime: "")
        } else {
            self.timestampText = nil
        }

        let lastMessage = chat.lastMessage
        let isOutgoing = lastMessage.map { $0.senderUserId == currentUserId } ?? false
        if let reaction = chat.unseenReaction,
           reaction.reactedAt >= (lastMessage?.sentAt ?? .distantPast) {
            self.previewAuthor = senderName(reaction.userId)
            self.previewText = Self.previewText(for: reaction)
            self.previewThumbnail = nil
        } else if let lastMessage, lastMessage.isService {
            self.previewAuthor = nil
            self.previewText = serviceText ?? lastMessage.previewText
            self.previewThumbnail = lastMessage.service?.photo.map(ChatBubbleThumbnail.init(userPhoto:))
        } else if let lastMessage {
            self.previewAuthor = isOutgoing ? "Вы" : senderName(lastMessage.senderUserId)
            self.previewText = lastMessage.previewText
            self.previewThumbnail = lastMessage.isDeleted
                ? nil
                : lastMessage.album.first.map(ChatBubbleThumbnail.init(userPhoto:))
        } else {
            self.previewAuthor = nil
            self.previewText = "Группа создана"
            self.previewThumbnail = nil
        }
        self.currentUserId = currentUserId
        self.unreadCount = chat.unreadCount
        self.isMarkedUnread = chat.isMarkedUnread
        self.hasUnseenReaction = chat.unseenReaction != nil
        self.isMuted = isMuted
        if let lastMessage, isOutgoing, !lastMessage.isService {
            self.outgoingStatus = Self.outgoingStatus(for: lastMessage)
        } else {
            self.outgoingStatus = .none
        }
    }

    private init(directChat chat: UserChat, peer: UserChatPeer, currentUserId: String?, isMuted: Bool) {
        self.isGroup = false
        self.avatarPlaceholder = nil
        self.previewAuthor = nil
        self.chatId = chat.id
        self.peerUserId = peer.userId
        self.title = peer.displayName
        self.emojiId = peer.emojiId
        self.avatarURL = peer.avatarURL
        self.colorSeed = peer.displayName
        if let sentAt = chat.lastMessage?.sentAt {
            self.timestampText = ChatDateFormatter.listTimestamp(for: sentAt, rawDate: "", rawTime: "")
        } else {
            self.timestampText = nil
        }
        let isOutgoing = chat.lastMessage.map { $0.senderUserId == currentUserId } ?? false
        if let reaction = chat.unseenReaction,
           reaction.reactedAt >= (chat.lastMessage?.sentAt ?? .distantPast) {
            self.previewText = Self.previewText(for: reaction)
            self.previewThumbnail = nil
        } else if let lastMessage = chat.lastMessage {
            let prefix = isOutgoing ? "Вы: " : ""
            self.previewText = prefix + lastMessage.previewText
            self.previewThumbnail = lastMessage.isDeleted
                ? nil
                : lastMessage.album.first.map(ChatBubbleThumbnail.init(userPhoto:))
        } else {
            self.previewText = "Диалог создан"
            self.previewThumbnail = nil
        }
        self.currentUserId = currentUserId
        self.unreadCount = chat.unreadCount
        self.isMarkedUnread = chat.isMarkedUnread
        self.hasUnseenReaction = chat.unseenReaction != nil
        self.isMuted = isMuted

        if let lastMessage = chat.lastMessage, isOutgoing {
            self.outgoingStatus = Self.outgoingStatus(for: lastMessage)
        } else {
            self.outgoingStatus = .none
        }
    }

    private static func outgoingStatus(for lastMessage: UserMessage) -> UserMessagingListOutgoingStatus {
        guard !lastMessage.isDeleted else { return .none }
        switch lastMessage.deliveryState {
        case .pending:
            return .pending
        case .sent, .delivered:
            return .sent
        case .read:
            return .read
        case .failed:
            return .failed
        }
    }

    static func previewText(for reaction: UserChatUnseenReaction) -> String {
        let emoji = ChatReactionCatalog.display(for: reaction.emoji)
        let body = reaction.messageBody?
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let photoCount = reaction.messagePhotoCount ?? 0
        guard !body.isEmpty else {
            if photoCount > 0 {
                let subject = photoCount > 1 ? "ваш альбом" : (reaction.messageIsVideo == true ? "ваше видео" : "ваше фото")
                return "Реакция \(emoji) на \(subject)"
            }
            return "Реакция \(emoji) на ваше сообщение"
        }
        return "Реакция \(emoji) на «\(body)»"
    }
}

struct UserMessagingTimelineReply: Hashable {
    let messageId: Int
    let authorName: String
    let body: String?
    let isDeleted: Bool
    var photo: UserMessagePhoto? = nil
    var photoCount: Int = 0
    var videoCount: Int = 0
}

struct UserMessagingTimelineReaction: Hashable {
    let emoji: String
    let count: Int
    let isMine: Bool
    let reactors: [ChatReactionPeer]
}

struct UserMessagingTimelineSender: Hashable {
    let userId: String
    let name: String
    let avatarURL: String?
}

struct UserMessagingTimelineGroupSender: Hashable {
    let sender: UserMessagingTimelineSender
    let showsName: Bool
    let showsAvatar: Bool
}

struct UserMessagingTimelineServiceItem: Identifiable, Hashable {
    let message: UserMessage
    let text: String
    let photo: UserMessagePhoto?

    var id: String { message.localId }
}

struct UserMessagingTimelineGroupContext {
    let sender: (String) -> UserMessagingTimelineSender
    let serviceText: (UserMessage) -> String
}

struct UserMessagingTimelineMessageItem: Identifiable, Hashable {
    let message: UserMessage
    let pendingMutation: PendingMessageMutation?
    let isOutgoing: Bool
    let bubblePosition: ChatBubblePosition
    let reply: UserMessagingTimelineReply?
    let reactions: [UserMessagingTimelineReaction]
    let groupSender: UserMessagingTimelineGroupSender?

    init(
        message: UserMessage,
        pendingMutation: PendingMessageMutation?,
        isOutgoing: Bool,
        bubblePosition: ChatBubblePosition,
        reply: UserMessagingTimelineReply? = nil,
        reactions: [UserMessagingTimelineReaction] = [],
        groupSender: UserMessagingTimelineGroupSender? = nil
    ) {
        self.message = message
        self.pendingMutation = pendingMutation
        self.isOutgoing = isOutgoing
        self.bubblePosition = bubblePosition
        self.reply = reply
        self.reactions = reactions
        self.groupSender = groupSender
    }

    var myReaction: String? {
        reactions.first(where: \.isMine)?.emoji
    }

    var id: String { message.localId }

    var text: String {
        message.hasPhotos && !message.isDeleted ? (message.body ?? "") : message.previewText
    }

    var timestampText: String {
        ChatDateFormatter.bubbleTimestamp(for: message.sentAt, rawTime: "")
    }

    var dayTitle: String {
        ChatDateFormatter.sectionTitle(for: message.sentAt, rawDate: "")
    }

    var dayIdentifier: String {
        UserMessagingTimelineBuilder.dayIdentifier(for: message.sentAt, calendar: .current)
    }

    var canRetry: Bool {
        pendingMutation?.lastError != nil
    }

    var canEditOrDelete: Bool {
        isOutgoing && message.messageId != nil && !message.isDeleted
    }

    var prefersDetachedIncomingCorners: Bool {
        guard !isOutgoing, !message.hasPhotos else { return false }

        let normalizedText = text
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !normalizedText.isEmpty else { return false }
        return normalizedText.count <= 24
    }
}

enum UserMessagingTimelineItem: Identifiable, Hashable {
    case dateHeader(id: String, title: String)
    case message(UserMessagingTimelineMessageItem)
    case service(UserMessagingTimelineServiceItem)

    var id: String {
        switch self {
        case let .dateHeader(id, _):
            return id
        case let .message(item):
            return item.id
        case let .service(item):
            return item.id
        }
    }
}

enum UserMessagingTimelineBuilder {
    static func makeItems(
        messages: [UserMessage],
        pendingOperations: [PendingMessageMutation],
        currentUserId: String?,
        authorName: (String) -> String = { _ in "" },
        reactor: (String) -> ChatReactionPeer = { ChatReactionPeer(id: $0, name: "", avatarURL: nil) },
        group: UserMessagingTimelineGroupContext? = nil
    ) -> [UserMessagingTimelineItem] {
        let pendingByMessageId = Dictionary(
            pendingOperations.filter(\.isMessageContentMutation).map { ($0.localMessageId, $0) },
            uniquingKeysWith: { _, latest in latest }
        )
        let reactionOperations = pendingOperations.filter { $0.kind == .react }
        var messagesByServerId: [Int: UserMessage] = [:]
        messagesByServerId.reserveCapacity(messages.count)
        for message in messages {
            if let messageId = message.messageId {
                messagesByServerId[messageId] = message
            }
        }

        let sortedMessages = messages.sorted { lhs, rhs in
            if lhs.sentAt != rhs.sentAt {
                return lhs.sentAt < rhs.sentAt
            }

            if lhs.messageId != rhs.messageId {
                return (lhs.messageId ?? Int.max) < (rhs.messageId ?? Int.max)
            }

            return lhs.localId < rhs.localId
        }

        let baseItems = sortedMessages.map { message in
            UserMessagingTimelineMessageItem(
                message: message,
                pendingMutation: pendingByMessageId[message.localId],
                isOutgoing: message.senderUserId == currentUserId,
                bubblePosition: .single,
                reply: resolveReply(
                    for: message,
                    loaded: messagesByServerId,
                    authorName: authorName
                ),
                reactions: resolveReactions(
                    for: message,
                    pendingOperations: reactionOperations,
                    currentUserId: currentUserId,
                    reactor: reactor,
                    isGroup: group != nil
                )
            )
        }

        guard !baseItems.isEmpty else { return [] }

        let calendar = Calendar.current
        let dayIdentifiers = baseItems.map {
            dayIdentifier(for: $0.message.sentAt, calendar: calendar)
        }

        var timeline: [UserMessagingTimelineItem] = []
        timeline.reserveCapacity(baseItems.count + 8)

        var dayStart = 0
        while dayStart < baseItems.count {
            let dayIdentifier = dayIdentifiers[dayStart]
            var dayEnd = dayStart + 1
            while dayEnd < baseItems.count, dayIdentifiers[dayEnd] == dayIdentifier {
                dayEnd += 1
            }

            timeline.append(
                .dateHeader(
                    id: "date-\(dayIdentifier)",
                    title: baseItems[dayStart].dayTitle
                )
            )

            var runStart = dayStart
            while runStart < dayEnd {
                if baseItems[runStart].message.isService {
                    let message = baseItems[runStart].message
                    timeline.append(
                        .service(
                            UserMessagingTimelineServiceItem(
                                message: message,
                                text: group?.serviceText(message) ?? message.previewText,
                                photo: message.service?.photo
                            )
                        )
                    )
                    runStart += 1
                    continue
                }

                let isOutgoing = baseItems[runStart].isOutgoing
                let senderUserId = baseItems[runStart].message.senderUserId
                var runEnd = runStart + 1
                while runEnd < dayEnd,
                      baseItems[runEnd].isOutgoing == isOutgoing,
                      !baseItems[runEnd].message.isService,
                      group == nil || baseItems[runEnd].message.senderUserId == senderUserId {
                    runEnd += 1
                }
                let runSender = group != nil && !isOutgoing ? group?.sender(senderUserId) : nil

                let runCount = runEnd - runStart
                let useDetachedIncomingCorners = !isOutgoing
                    && runCount > 1
                    && baseItems[runStart..<runEnd].allSatisfy(\.prefersDetachedIncomingCorners)

                for offset in 0..<runCount {
                    let item = baseItems[runStart + offset]
                    timeline.append(
                        .message(
                            UserMessagingTimelineMessageItem(
                                message: item.message,
                                pendingMutation: item.pendingMutation,
                                isOutgoing: item.isOutgoing,
                                bubblePosition: ChatBubblePosition.position(
                                    offset: offset,
                                    runCount: runCount,
                                    detached: useDetachedIncomingCorners
                                ),
                                reply: item.reply,
                                reactions: item.reactions,
                                groupSender: runSender.map { sender in
                                    UserMessagingTimelineGroupSender(
                                        sender: sender,
                                        showsName: offset == 0,
                                        showsAvatar: offset == runCount - 1
                                    )
                                }
                            )
                        )
                    )
                }

                runStart = runEnd
            }

            dayStart = dayEnd
        }

        return timeline
    }

    private static func resolveReactions(
        for message: UserMessage,
        pendingOperations: [PendingMessageMutation],
        currentUserId: String?,
        reactor: (String) -> ChatReactionPeer,
        isGroup: Bool
    ) -> [UserMessagingTimelineReaction] {
        guard !message.isDeleted,
              let reactions = UserMessageReactions.displayed(
                  for: message,
                  pendingOperations: pendingOperations,
                  currentUserId: currentUserId
              ) else {
            return []
        }
        let isCrowded = isGroup
            && reactions.items.reduce(0) { $0 + $1.count } > ChatReactionLayout.maxAvatars
        return reactions.items.map { item in
            let knowsEveryone = item.userIds.count == item.count && !isCrowded
            var reactors = knowsEveryone ? item.userIds.map(reactor) : []
            if let currentUserId, let index = reactors.firstIndex(where: { $0.id == currentUserId }), index > 0 {
                reactors.insert(reactors.remove(at: index), at: 0)
            }
            return UserMessagingTimelineReaction(
                emoji: item.emoji,
                count: item.count,
                isMine: currentUserId.map(item.userIds.contains) ?? false,
                reactors: reactors
            )
        }
    }

    private static func resolveReply(
        for message: UserMessage,
        loaded: [Int: UserMessage],
        authorName: (String) -> String
    ) -> UserMessagingTimelineReply? {
        guard !message.isDeleted, let replyToMessageId = message.replyToMessageId else { return nil }

        if let original = loaded[replyToMessageId] {
            let album = original.isDeleted ? [] : original.album
            return UserMessagingTimelineReply(
                messageId: replyToMessageId,
                authorName: authorName(original.senderUserId),
                body: original.isDeleted ? nil : original.body,
                isDeleted: original.isDeleted,
                photo: album.first,
                photoCount: album.count,
                videoCount: album.filter { $0.video != nil }.count
            )
        }

        let snippet = message.replyTo
        let isDeleted = snippet?.isDeleted ?? true
        return UserMessagingTimelineReply(
            messageId: replyToMessageId,
            authorName: snippet?.senderUserId.map(authorName) ?? "",
            body: isDeleted ? nil : snippet?.body,
            isDeleted: isDeleted,
            photo: isDeleted ? nil : snippet?.photo,
            photoCount: isDeleted ? 0 : (snippet?.photoCount ?? 0),
            videoCount: !isDeleted && snippet?.photoCount == 1 && snippet?.photo?.video != nil ? 1 : 0
        )
    }

    static func dayIdentifier(for date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }
}
