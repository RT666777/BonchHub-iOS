import Foundation

nonisolated enum UserMessagingCapabilities {
    static let groups = "groups"

    static let declared: [String] = [groups]

    static var queryValue: String { declared.joined(separator: ",") }
}

nonisolated enum UserChatMemberRole: String, Codable, Hashable, Sendable {
    case owner
    case admin
    case member

    init(serverValue: String?) {
        self = serverValue.flatMap(UserChatMemberRole.init(rawValue:)) ?? .member
    }

    init(from decoder: Decoder) throws {
        self.init(serverValue: try decoder.singleValueContainer().decode(String.self))
    }

    var canEditInfo: Bool { self != .member }

    var canManageRoles: Bool { self == .owner }

    var canDeleteOthersMessages: Bool { self != .member }

    func canRemove(_ target: UserChatMemberRole) -> Bool {
        switch self {
        case .owner: return target != .owner
        case .admin: return target == .member
        case .member: return false
        }
    }
}

nonisolated struct UserChatGroupInfo: Codable, Hashable {
    var title: String
    var avatar: UserMessagePhoto?
    var memberCount: Int
    var viewerRole: UserChatMemberRole
    var createdByUserId: String?
    var roles: [String: UserChatMemberRole]

    init(
        title: String,
        avatar: UserMessagePhoto? = nil,
        memberCount: Int,
        viewerRole: UserChatMemberRole,
        createdByUserId: String? = nil,
        roles: [String: UserChatMemberRole] = [:]
    ) {
        self.title = title
        self.avatar = avatar
        self.memberCount = memberCount
        self.viewerRole = viewerRole
        self.createdByUserId = createdByUserId
        self.roles = roles
    }

    func role(of userId: String) -> UserChatMemberRole {
        roles[userId] ?? .member
    }

    var ownerUserId: String? {
        roles.first { $0.value == .owner }?.key
    }
}

nonisolated extension UserChat {
    func canDelete(_ message: UserMessage, currentUserId: String?) -> Bool {
        guard !message.isDeleted, !message.isService, let currentUserId else { return false }
        if message.senderUserId == currentUserId { return true }
        return group?.viewerRole.canDeleteOthersMessages ?? false
    }
}

nonisolated enum UserGroupInvitePolicy: String, Codable, Hashable, Sendable, CaseIterable {
    case everyone
    case friends
    case nobody

    init(serverValue: String?) {
        self = serverValue.flatMap(UserGroupInvitePolicy.init(rawValue:)) ?? .everyone
    }
}

nonisolated struct UserMessagingSettings: Hashable, Sendable {
    static let groupInvitesKey = "messaging.groupInvites"

    var groupInvites: UserGroupInvitePolicy
    var groupInvitesVersion: Int

    init(groupInvites: UserGroupInvitePolicy = .everyone, groupInvitesVersion: Int = 0) {
        self.groupInvites = groupInvites
        self.groupInvitesVersion = groupInvitesVersion
    }
}

nonisolated extension UserChatPeer {
    private static let groupUserIdPrefix = "group:"

    static func groupUserId(chatId: Int) -> String {
        "\(groupUserIdPrefix)\(chatId)"
    }

    static func group(chatId: Int, title: String) -> UserChatPeer {
        UserChatPeer(
            userId: groupUserId(chatId: chatId),
            firstName: title,
            lastName: nil,
            avatarURL: nil,
            status: nil,
            emojiId: nil,
            isPublic: false
        )
    }

    var isGroupPlaceholder: Bool {
        userId.hasPrefix(Self.groupUserIdPrefix)
    }
}

nonisolated extension UserMessagingRoute {
    static func group(chatId: Int, title: String) -> UserMessagingRoute {
        UserMessagingRoute(
            chatId: chatId,
            peerUserId: UserChatPeer.groupUserId(chatId: chatId),
            initialPeer: .group(chatId: chatId, title: title)
        )
    }

    init(chat: UserChat) {
        self.init(chatId: chat.id, peerUserId: chat.peer.userId, initialPeer: chat.peer)
    }
}

nonisolated struct UserMessageService: Codable, Hashable {
    enum Action: String, Codable, Hashable, Sendable {
        case groupCreated = "group_created"
        case membersAdded = "members_added"
        case memberRemoved = "member_removed"
        case memberLeft = "member_left"
        case titleChanged = "title_changed"
        case avatarChanged = "avatar_changed"
        case avatarRemoved = "avatar_removed"
        case unknown

        init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            self = Action(rawValue: raw) ?? .unknown
        }
    }

    let action: Action
    var targetUserIds: [String] = []
    var title: String?
    var photo: UserMessagePhoto?
}

nonisolated enum UserMessageServiceText {
    static func neutral(_ service: UserMessageService) -> String {
        switch service.action {
        case .groupCreated:
            return "Группа создана"
        case .membersAdded:
            return service.targetUserIds.count > 1 ? "В группе новые участники" : "В группе новый участник"
        case .memberRemoved:
            return "Участник исключён"
        case .memberLeft:
            return "Участник вышел из группы"
        case .titleChanged:
            return service.title.map { "Новое название: «\($0)»" } ?? "Название изменено"
        case .avatarChanged:
            return "Фото группы обновлено"
        case .avatarRemoved:
            return "Фото группы удалено"
        case .unknown:
            return "Изменение в группе"
        }
    }

    static func text(
        for service: UserMessageService,
        actorUserId: String,
        currentUserId: String?,
        name: (String) -> String?
    ) -> String {
        let isMine = actorUserId == currentUserId
        guard let actor = isMine ? "Вы" : name(actorUserId) else { return neutral(service) }
        func verb(_ stem: String) -> String { isMine ? "\(stem)и" : "\(stem)(а)" }

        let targets = service.targetUserIds
        let includesMe = currentUserId.map(targets.contains) ?? false
        var named = targets.filter { $0 != currentUserId }.compactMap(name)
        if includesMe { named.insert("вас", at: 0) }
        let whom = named.count == targets.count && !named.isEmpty ? list(named) : nil

        switch service.action {
        case .groupCreated:
            return "\(actor) \(verb("создал")) группу" + (service.title.map { " «\($0)»" } ?? "")
        case .membersAdded:
            return whom.map { "\(actor) \(verb("добавил")) \($0)" } ?? neutral(service)
        case .memberRemoved:
            return whom.map { "\(actor) \(verb("исключил")) \($0)" } ?? neutral(service)
        case .memberLeft:
            return isMine ? "Вы вышли из группы" : "\(actor) вышел(ла) из группы"
        case .titleChanged:
            return service.title.map { "\(actor) \(verb("изменил")) название на «\($0)»" } ?? neutral(service)
        case .avatarChanged:
            return "\(actor) \(verb("обновил")) фото группы"
        case .avatarRemoved:
            return "\(actor) \(verb("удалил")) фото группы"
        case .unknown:
            return neutral(service)
        }
    }

    private static func list(_ names: [String]) -> String {
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        default: return names.dropLast().joined(separator: ", ") + " и " + names[names.count - 1]
        }
    }
}

nonisolated struct UserMessagingMembersUnavailable: LocalizedError, Hashable {
    let userIds: [String]

    var errorDescription: String? {
        userIds.count > 1
            ? "Этих людей нельзя добавить в группу."
            : "Этого человека нельзя добавить в группу."
    }

    static func parse(body: String?) -> UserMessagingMembersUnavailable? {
        guard let data = body?.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let detail = json["detail"] as? [String: Any],
              detail["code"] as? String == "members_unavailable" else {
            return nil
        }
        return UserMessagingMembersUnavailable(userIds: detail["userIds"] as? [String] ?? [])
    }
}

nonisolated enum GroupTitleRule {
    static let maxLength = 128

    static func serverLength(_ title: String) -> Int {
        var count = 0
        var pendingSpace = false
        for scalar in title.unicodeScalars {
            if scalar.properties.isWhitespace {
                pendingSpace = count > 0
                continue
            }
            guard isKept(scalar) else { continue }
            if pendingSpace { count += 1 }
            pendingSpace = false
            count += 1
        }
        return count
    }

    static func clamped(_ title: String) -> String {
        var title = title
        while serverLength(title) > maxLength, !title.isEmpty {
            title.removeLast()
        }
        return title
    }

    private static func isKept(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.value == 0x200C || scalar.value == 0x200D || (0xE0020...0xE007F).contains(scalar.value) {
            return true
        }
        switch scalar.properties.generalCategory {
        case .control, .format, .surrogate, .privateUse, .unassigned,
             .lineSeparator, .paragraphSeparator, .spaceSeparator:
            return false
        default:
            return true
        }
    }
}
