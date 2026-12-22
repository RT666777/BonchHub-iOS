import Foundation

private struct UserMessagingPeerDTO: Decodable {
    let userId: String
    let firstName: String?
    let lastName: String?
    let avatarURL: String?
    let status: String?
    let emojiId: String?
    let isPublic: Bool
    let role: String?

    enum CodingKeys: String, CodingKey {
        case role
        case userId
        case user_id
        case firstName
        case first_name
        case lastName
        case last_name
        case avatarURL = "avatar_url"
        case status
        case emojiId = "emoji_id"
        case emojiIdCamel = "emojiId"
        case isPublic = "is_public"
        case isPublicCamel = "isPublic"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        userId = try container.decodeIfPresent(String.self, forKey: .userId)
            ?? container.decodeIfPresent(String.self, forKey: .user_id)
            ?? ""
        firstName = try container.decodeIfPresent(String.self, forKey: .firstName)
            ?? container.decodeIfPresent(String.self, forKey: .first_name)
        lastName = try container.decodeIfPresent(String.self, forKey: .lastName)
            ?? container.decodeIfPresent(String.self, forKey: .last_name)
        avatarURL = try container.decodeIfPresent(String.self, forKey: .avatarURL)
        status = try container.decodeIfPresent(String.self, forKey: .status)
        emojiId = try container.decodeIfPresent(String.self, forKey: .emojiId)
            ?? container.decodeIfPresent(String.self, forKey: .emojiIdCamel)
        isPublic = try container.decodeIfPresent(Bool.self, forKey: .isPublic)
            ?? container.decodeIfPresent(Bool.self, forKey: .isPublicCamel)
            ?? false
        role = try container.decodeIfPresent(String.self, forKey: .role)
    }
}

struct UserMessagingMessageDTO: Decodable, Hashable {
    let messageId: Int
    let chatId: Int
    let senderUserId: String
    let clientMessageId: String?
    let body: String?
    let messageType: String
    let sentAt: String
    let deliveredAt: String?
    let readAt: String?
    let editedAt: String?
    let deletedAt: String?
    let version: Int
    let isDeleted: Bool
    let replyToMessageId: Int?
    let replyTo: UserMessagingReplyPreviewDTO?
    let reactions: [UserMessagingReactionDTO]?
    let reactionsVersion: Int?
    let caption: String?
    let photos: [UserMessagingPhotoDTO]?
    let media: [UserMessagingMediaItemDTO]?
    let service: UserMessagingServiceDTO?
}

struct UserMessagingServiceDTO: Decodable, Hashable {
    let action: String
    let targetUserIds: [String]?
    let title: String?
    let photo: UserMessagingPhotoDTO?
}

struct UserMessagingMediaItemDTO: Decodable, Hashable {
    let type: String?
    let id: Int
    let width: Int
    let height: Int
    let placeholder: String?
    let url: String?
    let previewUrl: String?
    let thumbnailUrl: String?
    let posterUrl: String?
    let durationMs: Int?
    let hasAudio: Bool?
}

struct UserMessagingPhotoDTO: Decodable, Hashable {
    let id: Int
    let url: String
    let previewUrl: String
    let thumbnailUrl: String
    let width: Int
    let height: Int
    let placeholder: String?
}

struct UserMessagingReactionDTO: Decodable, Hashable {
    let emoji: String
    let count: Int
    let userIds: [String]?
}

struct UserMessagingReactionStateDTO: Decodable, Hashable {
    let chatId: Int
    let messageId: Int
    let reactions: [UserMessagingReactionDTO]
    let reactionsVersion: Int
}

struct UserMessagingUnseenReactionDTO: Decodable, Hashable {
    let messageId: Int
    let userId: String
    let emoji: String
    let reactedAt: String?
    let messageBody: String?
    let messageCaption: String?
    let messagePhotoCount: Int?
    let messageMedia: UserMessagingMediaItemDTO?
    let messageMediaCount: Int?
}

struct UserMessagingReplyPreviewDTO: Decodable, Hashable {
    let messageId: Int
    let senderUserId: String?
    let body: String?
    let isDeleted: Bool
    let caption: String?
    let photo: UserMessagingPhotoDTO?
    let photoCount: Int?
    let media: UserMessagingMediaItemDTO?
    let mediaCount: Int?
}

private struct UserMessagingChatDTO: Decodable {
    let chatId: Int?
    let chatType: String
    let peer: UserMessagingPeerDTO?
    let lastMessage: UserMessagingMessageDTO?
    let unreadCount: Int
    let lastEventId: Int?
    let createdAt: String?
    let updatedAt: String?
    let isDraft: Bool?
    let markedUnread: Bool?
    let unseenReaction: UserMessagingUnseenReactionDTO?
    let participants: [FailableDecodable<UserMessagingPeerDTO>]?
    let title: String?
    let avatar: UserMessagingPhotoDTO?
    let memberCount: Int?
    let viewerRole: String?
    let createdByUserId: String?
    let muted: Bool?
}

private struct FailableDecodable<Wrapped: Decodable>: Decodable {
    let value: Wrapped?
    let error: Error?

    init(from decoder: Decoder) throws {
        do {
            value = try Wrapped(from: decoder)
            error = nil
        } catch {
            value = nil
            self.error = error
        }
    }
}

private struct UserMessagingMessagesPageDTO: Decodable {
    let chatId: Int
    let messages: [UserMessagingMessageDTO]
    let nextBeforeMessageId: Int?
}

private struct UserMessagingSendRequest: Encodable {
    let clientMessageId: String
    let body: String
    let replyToMessageId: Int?
    let photoIds: [Int]?
    let media: [PostMediaRef]?
}

private struct UserMessagingEditRequest: Encodable {
    let body: String
}

private struct UserMessagingReadRequest: Encodable {
    let upToMessageId: Int
}

private struct UserMessagingMarkedUnreadRequest: Encodable {
    let markedUnread: Bool
}

private struct UserMessagingReactionRequest: Encodable {
    let emoji: String
}

private struct UserMessagingDirectChatRequest: Encodable {
    let peerUserId: String
}

private struct UserMessagingDirectSendRequest: Encodable {
    let peerUserId: String
    let clientMessageId: String
    let body: String
    let replyToMessageId: Int?
    let photoIds: [Int]?
    let media: [PostMediaRef]?
}

private struct UserMessagingDirectSendResponseDTO: Decodable {
    let chat: UserMessagingChatDTO
    let message: UserMessagingMessageDTO
}

private struct UserMessagingCreateGroupRequest: Encodable {
    let title: String
    let memberUserIds: [String]
    let clientChatId: String
    let avatarPhotoId: Int?
}

private struct UserMessagingRenameGroupRequest: Encodable {
    let title: String
}

private struct UserMessagingGroupAvatarRequest: Encodable {
    let photoId: Int
}

private struct UserMessagingAddMembersRequest: Encodable {
    let userIds: [String]
}

private struct UserMessagingMemberRoleRequest: Encodable {
    let role: String
}

private struct UserMessagingChatMutedRequest: Encodable {
    let muted: Bool
}

private struct UserMessagingLeaveResponseDTO: Decodable {
    let chatId: Int
    let left: Bool
}

private struct AccountPreferenceEntryDTO: Decodable {
    let value: JSONValue?
    let version: Int
    let operationId: String?
}

private struct AccountPreferencesDTO: Decodable {
    let ownerId: String
    let entries: [String: AccountPreferenceEntryDTO]
}

private struct AccountPreferenceOperationDTO: Encodable {
    let id: String
    let key: String
    let baseVersion: Int
    let value: String
}

private struct AccountPreferencesPatchDTO: Encodable {
    let ownerId: String
    let operations: [AccountPreferenceOperationDTO]
}

private struct UserMessagingPushDeviceRequest: Encodable {
    let token: String
    let platform: String
    let capabilities: [String]
}

private struct UserMessagingPushDeviceResponseDTO: Decodable {
    let capabilities: [String]
}

nonisolated struct UserMessagingSettingsUpdate: Hashable, Sendable {
    let settings: UserMessagingSettings
    let applied: Bool
}

private struct UserMessagingBlockRequest: Encodable {
    let userId: String
}

private struct UserMessagingBlockStateDTO: Decodable {
    let userId: String
    let blocked: Bool
}

private struct UserMessagingBlockedUserDTO: Decodable {
    let userId: String
}

private struct UserMessagingMuteRequest: Encodable {
    let userId: String
}

private struct UserMessagingMuteStateDTO: Decodable {
    let userId: String
    let muted: Bool
}

private struct UserMessagingDeleteChatResponseDTO: Decodable {
    let chatId: Int
    let deleted: Bool
}

private struct UserMessagingMutedUserDTO: Decodable {
    let userId: String
}

nonisolated struct RealtimeEventEnvelopeDTO: Decodable, Hashable {
    let eventId: Int
    let eventType: String
    let chatId: Int
    let messageId: Int?
    let actorUserId: String
    let createdAt: String
    let payload: [String: JSONValue]
}

private struct UserMessagingSyncDTO: Decodable {
    let events: [RealtimeEventEnvelopeDTO]
    let nextCursor: Int
    let hasMore: Bool
}

final class UserMessagingAPI {
    private let client = APIClient.shared

    private static let fallbackServerDate = Date(timeIntervalSince1970: 0)

    private static let deletedAccountDisplayName = "Удалённый аккаунт"

    func fetchChats() async throws -> [UserChat] {
        let response: [FailableDecodable<UserMessagingChatDTO>] = try await client.performRequest(
            endpoint: "messaging/chats",
            method: "GET",
            body: nil as EmptyBody?,
            queryItems: [Self.capabilitiesQueryItem]
        )

        var chats: [UserChat] = []
        chats.reserveCapacity(response.count)
        for element in response {
            guard let dto = element.value else {
                print("[UserMessagingAPI] Skipped an undecodable chat: \(String(describing: element.error))")
                continue
            }
            guard dto.chatId != nil else {
                print("[UserMessagingAPI] Skipped a chat without chatId")
                continue
            }
            chats.append(Self.mapChat(dto))
        }
        return chats
    }

    func fetchMessages(chatId: Int, beforeMessageId: Int?, limit: Int) async throws -> UserMessagingMessagesPage {
        var queryItems = [URLQueryItem(name: "limit", value: String(limit))]
        if let beforeMessageId {
            queryItems.append(URLQueryItem(name: "beforeMessageId", value: String(beforeMessageId)))
        }

        let response: UserMessagingMessagesPageDTO = try await client.performRequest(
            endpoint: "messaging/chats/\(chatId)/messages",
            method: "GET",
            body: nil as EmptyBody?,
            queryItems: queryItems
        )

        return UserMessagingMessagesPage(
            chatId: response.chatId,
            messages: response.messages.map { Self.mapMessage($0, fallbackLocalId: "server-\($0.messageId)") }.reversed(),
            nextBeforeMessageId: response.nextBeforeMessageId
        )
    }

    func resolveDirectChat(peerUserId: String) async throws -> UserDirectChatResolution {
        let response: UserMessagingChatDTO = try await client.performRequest(
            endpoint: "messaging/chats/direct/resolve",
            body: UserMessagingDirectChatRequest(peerUserId: peerUserId)
        )
        let normalizedRequestPeerUserId = peerUserId.trimmingCharacters(in: .whitespacesAndNewlines)
        let responsePeer = response.peer
        let normalizedResponsePeerUserId = (responsePeer?.userId ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let peer = UserChatPeer(
            userId: normalizedResponsePeerUserId.isEmpty ? normalizedRequestPeerUserId : normalizedResponsePeerUserId,
            firstName: responsePeer?.firstName,
            lastName: responsePeer?.lastName,
            avatarURL: responsePeer?.avatarURL,
            status: responsePeer?.status,
            emojiId: responsePeer?.emojiId,
            isPublic: responsePeer?.isPublic ?? false
        )

        return UserDirectChatResolution(
            route: UserMessagingRoute(chatId: response.chatId, peerUserId: peer.userId, initialPeer: peer),
            chat: response.chatId.flatMap { _ in Self.mapChat(response) },
            peer: peer,
            isDraft: response.isDraft ?? (response.chatId == nil)
        )
    }

    func sendMessage(
        chatId: Int,
        clientMessageId: String,
        body: String,
        replyToMessageId: Int?,
        photoIds: [Int]? = nil,
        media: [PostMediaRef]? = nil
    ) async throws -> UserMessage {
        let response: UserMessagingMessageDTO = try await client.performRequest(
            endpoint: "messaging/chats/\(chatId)/messages",
            body: UserMessagingSendRequest(
                clientMessageId: clientMessageId,
                body: body,
                replyToMessageId: replyToMessageId,
                photoIds: photoIds,
                media: media
            )
        )
        return Self.mapMessage(response, fallbackLocalId: "server-\(response.messageId)")
    }

    func sendDirectMessage(
        peerUserId: String,
        clientMessageId: String,
        body: String,
        replyToMessageId: Int?,
        photoIds: [Int]? = nil,
        media: [PostMediaRef]? = nil
    ) async throws -> UserDirectMessageSendResult {
        let response: UserMessagingDirectSendResponseDTO = try await client.performRequest(
            endpoint: "messaging/chats/direct/messages",
            body: UserMessagingDirectSendRequest(
                peerUserId: peerUserId,
                clientMessageId: clientMessageId,
                body: body,
                replyToMessageId: replyToMessageId,
                photoIds: photoIds,
                media: media
            )
        )

        return UserDirectMessageSendResult(
            chat: Self.mapChat(response.chat),
            message: Self.mapMessage(response.message, fallbackLocalId: "server-\(response.message.messageId)")
        )
    }

    func editMessage(messageId: Int, body: String) async throws -> UserMessage {
        let response: UserMessagingMessageDTO = try await client.performRequest(
            endpoint: "messaging/messages/\(messageId)",
            method: "PATCH",
            body: UserMessagingEditRequest(body: body)
        )
        return Self.mapMessage(response, fallbackLocalId: "server-\(response.messageId)")
    }

    func uploadPhoto(
        jpegData: Data,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> UserMessagePhoto {
        let response: UserMessagingPhotoDTO = try await client.performMultipartUpload(
            endpoint: "messaging/photos",
            files: [
                MultipartFormFile(
                    fieldName: "file",
                    fileName: "photo.jpg",
                    mimeType: "image/jpeg",
                    data: jpegData
                )
            ],
            successfulStatusCodes: [201],
            progress: progress
        )
        guard let photo = Self.mapPhoto(response) else {
            throw APIClientError.unsupported("Сервер вернул фото без адреса.")
        }
        return photo
    }

    func deleteMessage(messageId: Int) async throws -> UserMessage {
        let response: UserMessagingMessageDTO = try await client.performRequest(
            endpoint: "messaging/messages/\(messageId)",
            method: "DELETE",
            body: nil as EmptyBody?
        )
        return Self.mapMessage(response, fallbackLocalId: "server-\(response.messageId)")
    }

    func deleteChat(chatId: Int) async throws -> Int {
        let response: UserMessagingDeleteChatResponseDTO = try await client.performRequest(
            endpoint: "messaging/chats/\(chatId)",
            method: "DELETE",
            body: nil as EmptyBody?
        )
        guard response.deleted else {
            throw APIClientError.unsupported("Не удалось удалить чат.")
        }
        return response.chatId
    }

    func markRead(chatId: Int, upToMessageId: Int) async throws {
        try await client.performRequestWithoutResponse(
            endpoint: "messaging/chats/\(chatId)/read",
            body: UserMessagingReadRequest(upToMessageId: upToMessageId)
        )
    }

    func setMarkedUnread(chatId: Int, isMarkedUnread: Bool) async throws {
        try await client.performRequestWithoutResponse(
            endpoint: "messaging/chats/\(chatId)/marked-unread",
            method: "PUT",
            body: UserMessagingMarkedUnreadRequest(markedUnread: isMarkedUnread)
        )
    }

    func setReaction(messageId: Int, emoji: String?) async throws -> UserMessagingReactionState {
        let endpoint = "messaging/messages/\(messageId)/reaction"
        let response: UserMessagingReactionStateDTO
        if let emoji {
            response = try await client.performRequest(
                endpoint: endpoint,
                method: "PUT",
                body: UserMessagingReactionRequest(emoji: ChatReactionCatalog.display(for: emoji))
            )
        } else {
            response = try await client.performRequest(
                endpoint: endpoint,
                method: "DELETE",
                body: nil as EmptyBody?
            )
        }
        return Self.mapReactionState(response)
    }

    func markReactionsSeen(chatId: Int) async throws {
        try await client.performRequestWithoutResponse(
            endpoint: "messaging/chats/\(chatId)/reactions/seen",
            body: nil as EmptyBody?
        )
    }

    func sync(cursor: Int, limit: Int = 100) async throws -> UserMessagingSyncPage {
        let response: UserMessagingSyncDTO = try await client.performRequest(
            endpoint: "messaging/sync",
            method: "GET",
            body: nil as EmptyBody?,
            queryItems: [
                URLQueryItem(name: "cursor", value: String(cursor)),
                URLQueryItem(name: "limit", value: String(limit)),
                Self.capabilitiesQueryItem
            ]
        )

        return UserMessagingSyncPage(
            events: response.events,
            nextCursor: response.nextCursor,
            hasMore: response.hasMore
        )
    }

    private static var capabilitiesQueryItem: URLQueryItem {
        URLQueryItem(name: "capabilities", value: UserMessagingCapabilities.queryValue)
    }

    func fetchChat(chatId: Int) async throws -> UserChat {
        let response: UserMessagingChatDTO = try await client.performRequest(
            endpoint: "messaging/chats/\(chatId)",
            method: "GET",
            body: nil as EmptyBody?
        )
        return try Self.mapPersistedChat(response)
    }

    func createGroup(
        title: String,
        memberUserIds: [String],
        clientChatId: String,
        avatarPhotoId: Int?
    ) async throws -> UserChat {
        do {
            let response: UserMessagingChatDTO = try await client.performRequest(
                endpoint: "messaging/chats/group",
                body: UserMessagingCreateGroupRequest(
                    title: title,
                    memberUserIds: memberUserIds,
                    clientChatId: clientChatId,
                    avatarPhotoId: avatarPhotoId
                ),
                successfulStatusCodes: [200, 201]
            )
            return try Self.mapPersistedChat(response)
        } catch {
            throw Self.groupError(error)
        }
    }

    func renameGroup(chatId: Int, title: String) async throws -> UserChat {
        do {
            let response: UserMessagingChatDTO = try await client.performRequest(
                endpoint: "messaging/chats/\(chatId)",
                method: "PATCH",
                body: UserMessagingRenameGroupRequest(title: title)
            )
            return try Self.mapPersistedChat(response)
        } catch {
            throw Self.groupError(error)
        }
    }

    func setGroupAvatar(chatId: Int, photoId: Int?) async throws -> UserChat {
        do {
            let response: UserMessagingChatDTO
            if let photoId {
                response = try await client.performRequest(
                    endpoint: "messaging/chats/\(chatId)/avatar",
                    method: "PUT",
                    body: UserMessagingGroupAvatarRequest(photoId: photoId)
                )
            } else {
                response = try await client.performRequest(
                    endpoint: "messaging/chats/\(chatId)/avatar",
                    method: "DELETE",
                    body: nil as EmptyBody?
                )
            }
            return try Self.mapPersistedChat(response)
        } catch {
            throw Self.groupError(error)
        }
    }

    func addGroupMembers(chatId: Int, userIds: [String]) async throws -> UserChat {
        do {
            let response: UserMessagingChatDTO = try await client.performRequest(
                endpoint: "messaging/chats/\(chatId)/members",
                body: UserMessagingAddMembersRequest(userIds: userIds)
            )
            return try Self.mapPersistedChat(response)
        } catch {
            throw Self.groupError(error)
        }
    }

    func removeGroupMember(chatId: Int, userId: String) async throws -> UserChat {
        do {
            let response: UserMessagingChatDTO = try await client.performRequest(
                endpoint: "messaging/chats/\(chatId)/members/\(Self.pathComponent(userId))",
                method: "DELETE",
                body: nil as EmptyBody?
            )
            return try Self.mapPersistedChat(response)
        } catch {
            throw Self.groupError(error)
        }
    }

    func setGroupMemberRole(chatId: Int, userId: String, role: UserChatMemberRole) async throws -> UserChat {
        do {
            let response: UserMessagingChatDTO = try await client.performRequest(
                endpoint: "messaging/chats/\(chatId)/members/\(Self.pathComponent(userId))/role",
                method: "PUT",
                body: UserMessagingMemberRoleRequest(role: role.rawValue)
            )
            return try Self.mapPersistedChat(response)
        } catch {
            throw Self.groupError(error)
        }
    }

    func leaveGroup(chatId: Int) async throws {
        let response: UserMessagingLeaveResponseDTO = try await client.performRequest(
            endpoint: "messaging/chats/\(chatId)/leave",
            body: nil as EmptyBody?
        )
        guard response.left else {
            throw APIClientError.unsupported("Не удалось выйти из группы.")
        }
    }

    func setChatMuted(chatId: Int, isMuted: Bool) async throws {
        try await client.performRequestWithoutResponse(
            endpoint: "messaging/chats/\(chatId)/muted",
            method: "PUT",
            body: UserMessagingChatMutedRequest(muted: isMuted)
        )
    }

    func fetchMessagingSettings(ownerId: String) async throws -> UserMessagingSettings {
        let response: AccountPreferencesDTO = try await client.performRequest(
            endpoint: "account/preferences",
            method: "GET",
            body: nil as EmptyBody?
        )
        return try Self.mapMessagingSettings(response, ownerId: ownerId)
    }

    func setGroupInvitePolicy(
        _ policy: UserGroupInvitePolicy,
        baseVersion: Int,
        ownerId: String
    ) async throws -> UserMessagingSettingsUpdate {
        let operationId = UUID().uuidString.lowercased()
        let response: AccountPreferencesDTO = try await client.performRequest(
            endpoint: "account/preferences",
            method: "PATCH",
            body: AccountPreferencesPatchDTO(
                ownerId: ownerId,
                operations: [
                    AccountPreferenceOperationDTO(
                        id: operationId,
                        key: UserMessagingSettings.groupInvitesKey,
                        baseVersion: baseVersion,
                        value: policy.rawValue
                    )
                ]
            )
        )
        let settings = try Self.mapMessagingSettings(response, ownerId: ownerId)
        let entry = response.entries[UserMessagingSettings.groupInvitesKey]
        return UserMessagingSettingsUpdate(
            settings: settings,
            applied: entry?.operationId?.lowercased() == operationId
        )
    }

    private static func mapMessagingSettings(
        _ dto: AccountPreferencesDTO,
        ownerId: String
    ) throws -> UserMessagingSettings {
        guard dto.ownerId == ownerId else {
            throw APIClientError.unsupported("Настройки пришли для другого аккаунта.")
        }
        let entry = dto.entries[UserMessagingSettings.groupInvitesKey]
        return UserMessagingSettings(
            groupInvites: UserGroupInvitePolicy(serverValue: entry?.value?.stringValue),
            groupInvitesVersion: entry?.version ?? 0
        )
    }

    func registerPushDevice(token: String) async throws -> Set<String> {
        let response: UserMessagingPushDeviceResponseDTO = try await client.performRequest(
            endpoint: "messaging/push-device",
            method: "PUT",
            body: UserMessagingPushDeviceRequest(
                token: token,
                platform: "ios",
                capabilities: UserMessagingCapabilities.declared
            )
        )
        return Set(response.capabilities)
    }

    private static func groupError(_ error: Error) -> Error {
        if case let APIClientError.httpStatus(403, body) = error,
           let unavailable = UserMessagingMembersUnavailable.parse(body: body) {
            return unavailable
        }
        return error
    }

    private static func mapPersistedChat(_ dto: UserMessagingChatDTO) throws -> UserChat {
        guard dto.chatId != nil else {
            throw APIClientError.unsupported("Сервер вернул чат без идентификатора.")
        }
        return mapChat(dto)
    }

    private static func pathComponent(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? value
    }

    func fetchBlockedUserIds() async throws -> Set<String> {
        let response: [UserMessagingBlockedUserDTO] = try await client.performRequest(
            endpoint: "messaging/blocks",
            method: "GET",
            body: nil as EmptyBody?
        )
        return Set(response.map(\.userId))
    }

    func blockUser(userId: String) async throws -> Bool {
        let response: UserMessagingBlockStateDTO = try await client.performRequest(
            endpoint: "messaging/blocks",
            body: UserMessagingBlockRequest(userId: userId)
        )
        return response.blocked
    }

    func unblockUser(userId: String) async throws -> Bool {
        let response: UserMessagingBlockStateDTO = try await client.performRequest(
            endpoint: "messaging/blocks/\(userId)",
            method: "DELETE",
            body: nil as EmptyBody?
        )
        return response.blocked
    }

    func fetchMutedUserIds() async throws -> Set<String> {
        let response: [UserMessagingMutedUserDTO] = try await client.performRequest(
            endpoint: "messaging/mutes",
            method: "GET",
            body: nil as EmptyBody?
        )
        return Set(response.map(\.userId))
    }

    func muteUser(userId: String) async throws -> Bool {
        let response: UserMessagingMuteStateDTO = try await client.performRequest(
            endpoint: "messaging/mutes",
            body: UserMessagingMuteRequest(userId: userId)
        )
        return response.muted
    }

    func unmuteUser(userId: String) async throws -> Bool {
        let response: UserMessagingMuteStateDTO = try await client.performRequest(
            endpoint: "messaging/mutes/\(userId)",
            method: "DELETE",
            body: nil as EmptyBody?
        )
        return response.muted
    }

    private static func mapChat(_ dto: UserMessagingChatDTO) -> UserChat {
        guard let chatId = dto.chatId else {
            preconditionFailure("Expected persisted chat to have a numeric chatId")
        }
        let peer = dto.peer
        let mappedLastMessage = dto.lastMessage.map { mapMessage($0, fallbackLocalId: "server-\($0.messageId)") }
        let createdAt = UserMessagingDateFormatter.parse(dto.createdAt)
            ?? mappedLastMessage?.sentAt
            ?? fallbackServerDate
        let updatedAt = UserMessagingDateFormatter.parse(dto.updatedAt)
            ?? mappedLastMessage?.sentAt
            ?? createdAt

        let participants = (dto.participants ?? []).compactMap(\.value)
        let group = mapGroup(dto, participants: participants)

        return UserChat(
            id: chatId,
            chatType: dto.chatType,
            peer: group.map { .group(chatId: chatId, title: $0.title) } ?? UserChatPeer(
                userId: peer?.userId ?? "",
                firstName: peer?.firstName ?? (peer == nil ? Self.deletedAccountDisplayName : nil),
                lastName: peer?.lastName,
                avatarURL: peer?.avatarURL,
                status: peer?.status,
                emojiId: peer?.emojiId,
                isPublic: peer?.isPublic ?? false
            ),
            lastMessage: mappedLastMessage,
            unreadCount: dto.unreadCount,
            lastEventId: dto.lastEventId,
            createdAt: createdAt,
            updatedAt: max(updatedAt, mappedLastMessage?.sentAt ?? fallbackServerDate),
            isMarkedUnread: dto.markedUnread ?? false,
            unseenReaction: dto.unseenReaction.flatMap { mapUnseenReaction($0) },
            members: participants.map { mapPeer($0) },
            group: group,
            isMuted: dto.muted ?? false
        )
    }

    private static let groupChatType = "group"

    private static func mapGroup(
        _ dto: UserMessagingChatDTO,
        participants: [UserMessagingPeerDTO]
    ) -> UserChatGroupInfo? {
        guard dto.chatType == groupChatType else { return nil }
        let title = dto.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var roles: [String: UserChatMemberRole] = [:]
        for participant in participants {
            let role = UserChatMemberRole(serverValue: participant.role)
            if role != .member { roles[participant.userId] = role }
        }
        return UserChatGroupInfo(
            title: title.isEmpty ? "Группа" : title,
            avatar: dto.avatar.flatMap(mapPhoto),
            memberCount: dto.memberCount ?? participants.count,
            viewerRole: UserChatMemberRole(serverValue: dto.viewerRole),
            createdByUserId: dto.createdByUserId,
            roles: roles
        )
    }

    nonisolated static func mapService(_ dto: UserMessagingServiceDTO) -> UserMessageService {
        UserMessageService(
            action: UserMessageService.Action(rawValue: dto.action) ?? .unknown,
            targetUserIds: dto.targetUserIds ?? [],
            title: dto.title,
            photo: dto.photo.flatMap(mapPhoto)
        )
    }

    private static func mapPeer(_ dto: UserMessagingPeerDTO) -> UserChatPeer {
        UserChatPeer(
            userId: dto.userId,
            firstName: dto.firstName,
            lastName: dto.lastName,
            avatarURL: dto.avatarURL,
            status: dto.status,
            emojiId: dto.emojiId,
            isPublic: dto.isPublic
        )
    }

    static func mapReactions(_ dtos: [UserMessagingReactionDTO], version: Int) -> UserMessageReactions {
        UserMessageReactions(
            items: dtos.map {
                UserMessageReaction(
                    emoji: ChatReactionCatalog.canonical($0.emoji),
                    count: $0.count,
                    userIds: $0.userIds ?? []
                )
            },
            version: version
        )
    }

    static func mapReactionState(_ dto: UserMessagingReactionStateDTO) -> UserMessagingReactionState {
        UserMessagingReactionState(
            chatId: dto.chatId,
            messageId: dto.messageId,
            reactions: mapReactions(dto.reactions, version: dto.reactionsVersion)
        )
    }

    static func mapUnseenReaction(_ dto: UserMessagingUnseenReactionDTO) -> UserChatUnseenReaction? {
        guard let reactedAt = UserMessagingDateFormatter.parse(dto.reactedAt) else { return nil }
        let photoCount = dto.messageMediaCount ?? dto.messagePhotoCount ?? 0
        return UserChatUnseenReaction(
            messageId: dto.messageId,
            userId: dto.userId,
            emoji: ChatReactionCatalog.canonical(dto.emoji),
            reactedAt: reactedAt,
            messageBody: photoCount > 0 ? dto.messageCaption : dto.messageBody,
            messagePhotoCount: photoCount > 0 ? photoCount : nil,
            messageIsVideo: dto.messageMediaCount == 1 && dto.messageMedia?.type == "video" ? true : nil
        )
    }

    nonisolated static func mapMediaItem(_ dto: UserMessagingMediaItemDTO) -> UserMessagePhoto? {
        if dto.type == "video" {
            guard let poster = dto.posterUrl.flatMap(URL.init(string:)) else { return nil }
            let thumbnail = dto.thumbnailUrl.flatMap(URL.init(string:)) ?? poster
            return UserMessagePhoto(
                source: .remote(id: dto.id, full: poster, preview: poster, thumbnail: thumbnail),
                pixelWidth: dto.width,
                pixelHeight: dto.height,
                placeholder: dto.placeholder.flatMap { Data(base64Encoded: $0) },
                video: UserMessageVideo(durationMs: dto.durationMs ?? 0, hasAudio: dto.hasAudio ?? true)
            )
        }
        guard let url = dto.url, let previewUrl = dto.previewUrl, let thumbnailUrl = dto.thumbnailUrl else { return nil }
        return mapPhoto(UserMessagingPhotoDTO(
            id: dto.id,
            url: url,
            previewUrl: previewUrl,
            thumbnailUrl: thumbnailUrl,
            width: dto.width,
            height: dto.height,
            placeholder: dto.placeholder
        ))
    }

    nonisolated static func mapUploadedVideo(_ payload: VideoMediaPayload) -> UserMessagePhoto? {
        mapMediaItem(UserMessagingMediaItemDTO(
            type: "video",
            id: payload.id,
            width: payload.width,
            height: payload.height,
            placeholder: payload.placeholder,
            url: nil,
            previewUrl: nil,
            thumbnailUrl: payload.thumbnailUrl,
            posterUrl: payload.posterUrl,
            durationMs: payload.durationMs,
            hasAudio: payload.hasAudio
        ))
    }

    nonisolated static func mapPhoto(_ dto: UserMessagingPhotoDTO) -> UserMessagePhoto? {
        guard let full = URL(string: dto.url),
              let preview = URL(string: dto.previewUrl),
              let thumbnail = URL(string: dto.thumbnailUrl) else {
            return nil
        }
        return UserMessagePhoto(
            source: .remote(id: dto.id, full: full, preview: preview, thumbnail: thumbnail),
            pixelWidth: dto.width,
            pixelHeight: dto.height,
            placeholder: dto.placeholder.flatMap { Data(base64Encoded: $0) }
        )
    }

    static func mapMessage(_ dto: UserMessagingMessageDTO, fallbackLocalId: String) -> UserMessage {
        let sentAt = UserMessagingDateFormatter.parse(dto.sentAt)
            ?? UserMessagingDateFormatter.parse(dto.editedAt)
            ?? UserMessagingDateFormatter.parse(dto.deliveredAt)
            ?? UserMessagingDateFormatter.parse(dto.readAt)
            ?? fallbackServerDate

        return UserMessage(
            localId: fallbackLocalId,
            messageId: dto.messageId,
            chatId: dto.chatId,
            senderUserId: dto.senderUserId,
            clientMessageId: dto.clientMessageId,
            body: dto.photos != nil || dto.media != nil ? dto.caption : dto.body,
            messageType: dto.messageType,
            sentAt: sentAt,
            deliveredAt: UserMessagingDateFormatter.parse(dto.deliveredAt),
            readAt: UserMessagingDateFormatter.parse(dto.readAt),
            editedAt: UserMessagingDateFormatter.parse(dto.editedAt),
            deletedAt: UserMessagingDateFormatter.parse(dto.deletedAt),
            version: dto.version,
            isDeleted: dto.isDeleted,
            localFailure: nil,
            replyToMessageId: dto.replyToMessageId,
            replyTo: dto.replyTo.map { reply in
                let photoCount = reply.mediaCount ?? reply.photoCount ?? 0
                return UserMessageReplyPreview(
                    messageId: reply.messageId,
                    senderUserId: reply.senderUserId,
                    body: photoCount > 0 ? reply.caption : reply.body,
                    isDeleted: reply.isDeleted,
                    photo: reply.media.flatMap(mapMediaItem) ?? reply.photo.flatMap(mapPhoto),
                    photoCount: photoCount > 0 ? photoCount : nil
                )
            },
            reactions: dto.reactions.map { mapReactions($0, version: dto.reactionsVersion ?? 0) },
            photos: dto.media.map { $0.compactMap(mapMediaItem) } ?? dto.photos.map { $0.compactMap(mapPhoto) },
            service: dto.service.map(mapService)
                ?? (dto.messageType == "service" ? UserMessageService(action: .unknown) : nil)
        )
    }
}
