import Foundation
import SwiftUI

struct NotificationFeedItem: Identifiable, Hashable, Codable {
    let id: Int
    let kind: String
    let title: String
    let body: String
    let link: String?
    let occurrences: Int
    let createdAt: Date
    var readAt: Date?

    var isUnread: Bool { readAt == nil }

    var deepLink: DeepLink? {
        guard let link, !link.isEmpty else { return nil }
        return DeepLink(urlString: link)
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, title, body, link
        case occurrences
        case createdAt = "created_at"
        case readAt = "read_at"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        kind = try container.decode(String.self, forKey: .kind)
        title = try container.decode(String.self, forKey: .title)
        body = (try? container.decode(String.self, forKey: .body)) ?? ""
        link = try container.decodeIfPresent(String.self, forKey: .link)
        occurrences = (try? container.decode(Int.self, forKey: .occurrences)) ?? 1

        let rawCreated = try container.decode(String.self, forKey: .createdAt)
        guard let created = ServerTimestamp.parse(rawCreated) else {
            throw DecodingError.dataCorruptedError(
                forKey: .createdAt,
                in: container,
                debugDescription: "Не удалось разобрать дату события: \(rawCreated)"
            )
        }
        createdAt = created
        readAt = (try? container.decodeIfPresent(String.self, forKey: .readAt))
            .flatMap { $0 }
            .flatMap(ServerTimestamp.parse)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(kind, forKey: .kind)
        try container.encode(title, forKey: .title)
        try container.encode(body, forKey: .body)
        try container.encodeIfPresent(link, forKey: .link)
        try container.encode(occurrences, forKey: .occurrences)
        try container.encode(ServerTimestamp.string(from: createdAt), forKey: .createdAt)
        try container.encodeIfPresent(readAt.map(ServerTimestamp.string(from:)), forKey: .readAt)
    }

    init(
        id: Int,
        kind: String,
        title: String,
        body: String,
        link: String? = nil,
        occurrences: Int = 1,
        createdAt: Date,
        readAt: Date? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.body = body
        self.link = link
        self.occurrences = occurrences
        self.createdAt = createdAt
        self.readAt = readAt
    }
}

struct NotificationFeedPage: Decodable {
    let items: [NotificationFeedItem]
    let hasMore: Bool
    let unreadCount: Int

    private enum CodingKeys: String, CodingKey {
        case items
        case hasMore = "has_more"
        case unreadCount = "unread_count"
    }
}

struct NotificationFeedCounters: Decodable {
    let unreadCount: Int

    private enum CodingKeys: String, CodingKey {
        case unreadCount = "unread_count"
    }
}

nonisolated enum ServerTimestamp {
    static func parse(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let parsed = isoWithFraction.date(from: trimmed) ?? iso.date(from: trimmed) {
            return parsed
        }
        return naiveUTC.date(from: String(trimmed.prefix(19)).replacingOccurrences(of: "T", with: " "))
    }

    static func string(from date: Date) -> String {
        iso.string(from: date)
    }

    private static let iso: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let isoWithFraction: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let naiveUTC: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Formatters.posixLocale
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()
}

enum NotificationKind {
    static let scheduleChange = "schedule_change"
    static let autoMark = "auto_mark"
    static let lkMessage = "lk_message"
    static let lkGroupFiles = "lk_group_files"
    static let lkZachetka = "lk_zachetka"
    static let lkAttestation = "lk_attestation"
    static let lkDiary = "lk_diary"
    static let lkAbsence = "lk_absence"
    static let reviewComment = "review_comment"
    static let wallPost = "wall_post"
    static let wallComment = "wall_comment"
    static let feedReply = "feed_reply"
    static let socialRequest = "social_request"
    static let socialFriend = "social_friend"
    static let suggestionStatus = "suggestion_status"
    static let award = "award"
    static let suggestion = "suggestion"
    static let roomPhotoReport = "room_photo_report"
    static let groupAnnouncement = "group_announcement"
    static let groupHomework = "group_homework"
    static let groupHomeworkDigest = "group_homework_digest"
    static let groupProposal = "group_proposal"
    static let groupProposalResolved = "group_proposal_resolved"

    struct Appearance {
        let icon: String
        let tint: Color
        let category: NotificationCategory
    }

    static func appearance(for kind: String) -> Appearance {
        switch kind {
        case scheduleChange:
            return Appearance(icon: "arrow.triangle.2.circlepath", tint: .orange, category: .schedule)
        case autoMark:
            return Appearance(icon: "checkmark.seal.fill", tint: .green, category: .schedule)
        case lkZachetka:
            return Appearance(icon: "list.bullet.rectangle.portrait.fill", tint: .purple, category: .study)
        case lkAttestation:
            return Appearance(icon: "checklist", tint: .indigo, category: .study)
        case lkDiary:
            return Appearance(icon: "rosette", tint: .purple, category: .study)
        case lkAbsence:
            return Appearance(icon: "xmark.circle.fill", tint: .red, category: .study)
        case lkMessage:
            return Appearance(icon: "envelope.fill", tint: .teal, category: .messages)
        case lkGroupFiles:
            return Appearance(icon: "folder.fill", tint: .blue, category: .messages)
        case reviewComment:
            return Appearance(icon: "bubble.left.and.bubble.right.fill", tint: .mint, category: .app)
        case wallPost:
            return Appearance(icon: "square.and.pencil", tint: .orange, category: .messages)
        case wallComment:
            return Appearance(icon: "bubble.left.and.bubble.right.fill", tint: .teal, category: .messages)
        case feedReply:
            return Appearance(icon: "arrowshape.turn.up.left.fill", tint: .blue, category: .messages)
        case socialRequest:
            return Appearance(icon: "person.badge.plus", tint: .green, category: .messages)
        case socialFriend:
            return Appearance(icon: "person.2.fill", tint: .green, category: .messages)
        case suggestionStatus, suggestion:
            return Appearance(icon: "lightbulb.max.fill", tint: .yellow, category: .app)
        case award:
            return Appearance(icon: "medal.fill", tint: .pink, category: .app)
        case roomPhotoReport:
            return Appearance(icon: "exclamationmark.triangle.fill", tint: .red, category: .app)
        case groupAnnouncement:
            return Appearance(icon: "megaphone.fill", tint: .indigo, category: .study)
        case groupHomework, groupHomeworkDigest:
            return Appearance(icon: "book.closed.fill", tint: .indigo, category: .study)
        case groupProposal, groupProposalResolved:
            return Appearance(icon: "person.2.fill", tint: .indigo, category: .study)
        default:
            return Appearance(icon: "bell.fill", tint: .gray, category: .app)
        }
    }
}

enum NotificationCategory: String, CaseIterable, Identifiable, Hashable {
    case schedule
    case study
    case messages
    case app

    var id: String { rawValue }

    var title: String {
        switch self {
        case .schedule: return "Расписание"
        case .study: return "Учёба"
        case .messages: return "Сообщения"
        case .app: return "Приложение"
        }
    }

    var icon: String {
        switch self {
        case .schedule: return "calendar"
        case .study: return "graduationcap.fill"
        case .messages: return "message.fill"
        case .app: return "iphone"
        }
    }
}
