import Foundation

nonisolated struct GroupOverview: Codable, Equatable, Sendable {
    struct Group: Codable, Equatable, Sendable {
        let id: Int
        let name: String?
    }

    struct Staff: Codable, Equatable, Hashable, Sendable, Identifiable {
        let userId: String
        let name: String
        let role: String
        let source: String?

        var id: String { userId }
        var isStarosta: Bool { role == GroupRole.starosta }
    }

    let group: Group?
    let role: String?
    let subgroup: Int?
    let staff: [Staff]
    let memberCount: Int
    let canPublish: Bool
    let canManageAssistants: Bool
    let maxAssistants: Int

    var isStaff: Bool { canPublish }
    var starosta: Staff? { staff.first(where: \.isStarosta) }
    var assistants: [Staff] { staff.filter { !$0.isStarosta } }

    static let empty = GroupOverview(
        group: nil, role: nil, subgroup: nil, staff: [], memberCount: 0,
        canPublish: false, canManageAssistants: false, maxAssistants: 2
    )
}

nonisolated enum GroupRole {
    static let starosta = "starosta"
    static let assistant = "assistant"

    static func title(_ role: String?) -> String {
        role == assistant ? "Помощник старосты" : "Староста"
    }
}

nonisolated struct GroupMember: Codable, Equatable, Hashable, Sendable, Identifiable {
    let userId: String
    let name: String
    let avatarUrl: String?
    let role: String?

    var id: String { userId }
}

nonisolated enum GroupPostKind: String, Codable, Sendable {
    case homework
    case announcement
}

nonisolated enum GroupPostStatus: String, Codable, Sendable {
    case published
    case proposed
    case rejected
}

nonisolated struct GroupPerson: Codable, Equatable, Hashable, Sendable {
    let userId: String
    let name: String
    let role: String?
}

nonisolated struct GroupPost: Codable, Equatable, Hashable, Sendable, Identifiable {
    let id: Int
    let clientID: String
    let groupID: Int
    let kind: GroupPostKind
    var status: GroupPostStatus
    var title: String
    var body: String?
    var subgroup: Int?
    var lesson: TaskLessonLink?
    var isImportant: Bool
    var expiresAt: Date?
    var author: GroupPerson?
    var proposedBy: GroupPerson?
    var attachments: [TaskSharedAttachment]
    var isRead: Bool
    var isHidden: Bool
    var canEdit: Bool
    var canDelete: Bool
    var isMine: Bool
    var readCount: Int?
    var audienceCount: Int?
    var createdAt: Date
    var version: Int
    var seq: Int

    var isAnnouncement: Bool { kind == .announcement }
    var isHomework: Bool { kind == .homework }
    var isPublished: Bool { status == .published }

    func isActive(now: Date) -> Bool {
        guard let expiresAt else { return true }
        return expiresAt > now
    }

    var authorLine: String {
        guard let author else { return GroupRole.title(nil) }
        let first = author.name.split(separator: " ").first.map(String.init) ?? author.name
        return "\(GroupRole.title(author.role)) · \(first)"
    }

    var photoCount: Int { attachments.filter(\.isPhoto).count }

    var authorFirstName: String? {
        guard let author else { return nil }
        return author.name.split(separator: " ").first.map(String.init) ?? author.name
    }

    var authorCaption: String {
        if isMine { return "Вы" }
        let role = GroupRole.title(author?.role).lowercased()
        guard let name = authorFirstName else { return GroupRole.title(author?.role) }
        return "\(name), \(role)"
    }

    var bannerPreview: String {
        let body = body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return body.replacingOccurrences(of: "\n", with: " ")
    }
}

nonisolated struct GroupPostDTO: Decodable, Sendable {
    let id: Int
    let clientId: String?
    let groupId: Int?
    let kind: String?
    let status: String?
    let title: String?
    let body: String?
    let subgroup: Int?
    let lesson: TaskLessonDTO?
    let dueAt: String?
    let isImportant: Bool?
    let expiresAt: String?
    let author: GroupPerson?
    let proposedBy: GroupPerson?
    let attachments: [TaskSharedAttachment]?
    let isRead: Bool?
    let isHidden: Bool?
    let canEdit: Bool?
    let canDelete: Bool?
    let isMine: Bool?
    let readCount: Int?
    let audienceCount: Int?
    let createdAt: String?
    let version: Int
    let seq: Int
    let deleted: Bool?

    var isDeleted: Bool { deleted ?? false }

    var post: GroupPost? {
        guard !isDeleted, let title, let groupId,
              let kind = kind.flatMap(GroupPostKind.init(rawValue:)),
              let status = status.flatMap(GroupPostStatus.init(rawValue:)) else { return nil }
        return GroupPost(
            id: id,
            clientID: clientId ?? "post-\(id)",
            groupID: groupId,
            kind: kind,
            status: status,
            title: title,
            body: body,
            subgroup: subgroup,
            lesson: lesson?.link(dueAt: dueAt),
            isImportant: isImportant ?? false,
            expiresAt: TaskDates.moment(from: expiresAt),
            author: author,
            proposedBy: proposedBy,
            attachments: attachments ?? [],
            isRead: isRead ?? false,
            isHidden: isHidden ?? false,
            canEdit: canEdit ?? false,
            canDelete: canDelete ?? false,
            isMine: isMine ?? false,
            readCount: readCount,
            audienceCount: audienceCount,
            createdAt: TaskDates.moment(from: createdAt) ?? Date(),
            version: version,
            seq: seq
        )
    }
}

nonisolated struct GroupPostsSnapshotDTO: Decodable, Sendable {
    let groupId: Int
    let posts: [GroupPostDTO]
    let cursor: Int
    let full: Bool
    let readIds: [Int]?
    let hiddenIds: [Int]?
}

nonisolated struct GroupPostBody: Encodable, Sendable {
    var clientId: String?
    var kind: GroupPostKind?
    var title: String?
    var body: String??
    var subgroup: Int?
    var lesson: TaskLessonDTO??
    var isImportant: Bool?
    var expiresAt: String??
    var attachmentIds: [Int]?
    var sourceTaskId: Int?
    var approve: Bool?

    private enum CodingKeys: String, CodingKey {
        case clientId, kind, title, body, subgroup, lesson, isImportant, expiresAt, attachmentIds, sourceTaskId, approve
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(clientId, forKey: .clientId)
        try container.encodeIfPresent(kind, forKey: .kind)
        try container.encodeIfPresent(title, forKey: .title)
        if let body { try container.encode(body, forKey: .body) }
        try container.encodeIfPresent(subgroup, forKey: .subgroup)
        if let lesson { try container.encode(lesson, forKey: .lesson) }
        try container.encodeIfPresent(isImportant, forKey: .isImportant)
        if let expiresAt { try container.encode(expiresAt, forKey: .expiresAt) }
        try container.encodeIfPresent(attachmentIds, forKey: .attachmentIds)
        try container.encodeIfPresent(sourceTaskId, forKey: .sourceTaskId)
        try container.encodeIfPresent(approve, forKey: .approve)
    }
}

nonisolated enum GroupBannerQueue {
    enum Slot<Notice> {
        case local(Notice)
        case group(GroupPost, position: Int, total: Int)
        case app(Notice)
    }

    static func announcements(_ posts: [GroupPost], now: Date) -> [GroupPost] {
        posts
            .filter { $0.isAnnouncement && $0.isPublished && !$0.isRead && !$0.isMine && $0.isActive(now: now) }
            .sorted { lhs, rhs in
                if lhs.isImportant != rhs.isImportant { return lhs.isImportant }
                if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
                return lhs.id < rhs.id
            }
    }

    static func head<Notice>(local: Notice?, group: [GroupPost], app: Notice?) -> Slot<Notice>? {
        if let local { return .local(local) }
        if let first = group.first { return .group(first, position: 1, total: group.count) }
        if let app { return .app(app) }
        return nil
    }
}

nonisolated enum GroupBoardRules {
    static func defaultExpiry(lesson: TaskLessonLink?, now: Date, calendar: Calendar = .currentRu) -> Date {
        if let lesson {
            let start = calendar.startOfDay(for: lesson.day)
            let end = calendar.date(byAdding: .day, value: 1, to: start) ?? lesson.startsAt
            return max(end, now.addingTimeInterval(3600))
        }
        return now.addingTimeInterval(7 * 86_400)
    }

    static func menuCount(_ posts: [GroupPost], isStaff: Bool, now: Date) -> Int {
        let unread = GroupBannerQueue.announcements(posts, now: now).count
        let proposals = isStaff ? posts.filter { $0.status == .proposed }.count : 0
        return unread + proposals
    }

    static func merge(
        known: [Int: GroupPost],
        snapshot: [GroupPostDTO],
        full: Bool
    ) -> [Int: GroupPost] {
        var next = full ? [:] : known
        for dto in snapshot {
            if dto.isDeleted {
                next.removeValue(forKey: dto.id)
                continue
            }
            guard let post = dto.post else { continue }
            if let existing = next[post.id], existing.version > post.version, !full { continue }
            next[post.id] = post
        }
        return next
    }

    static func membersLine(_ count: Int) -> String {
        let mod10 = count % 10, mod100 = count % 100
        let word = ((2...4).contains(mod10) && !(12...14).contains(mod100)) ? "человека" : "человек"
        return "В группе \(count) \(word) в приложении."
    }

    static func audienceLine(memberCount: Int, groupName: String?) -> String {
        let mod10 = memberCount % 10, mod100 = memberCount % 100
        let word = (mod10 == 1 && mod100 != 11) ? "человек"
            : ((2...4).contains(mod10) && !(12...14).contains(mod100)) ? "человека" : "человек"
        let group = groupName.map { " из \($0)" } ?? ""
        return "Увидят \(memberCount) \(word)\(group)"
    }
}
