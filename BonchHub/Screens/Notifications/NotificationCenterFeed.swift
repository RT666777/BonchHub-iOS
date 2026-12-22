import Foundation
import SwiftUI

struct NotificationRow: Identifiable {
    enum Source {
        case event(NotificationFeedItem)
        case announcement(Announcement)
        case chat(UserChat)
    }

    let source: Source
    let id: String
    let date: Date
    let title: String
    let body: String
    let category: NotificationCategory
    let isUnread: Bool
    let chatUnreadCount: Int?
    let repeatCount: Int?
    let icon: String
    let tint: Color
    let peer: UserChatPeer?

    init(event: NotificationFeedItem) {
        let appearance = NotificationKind.appearance(for: event.kind)
        source = .event(event)
        id = "event-\(event.id)"
        date = event.createdAt
        title = event.title
        body = event.body
        category = appearance.category
        isUnread = event.isUnread
        chatUnreadCount = nil
        repeatCount = event.occurrences > 1 ? event.occurrences : nil
        icon = appearance.icon
        tint = appearance.tint
        peer = nil
    }

    init(announcement: Announcement, date: Date, isUnread: Bool) {
        source = .announcement(announcement)
        id = "announcement-\(announcement.id)"
        self.date = date
        title = announcement.title
        body = announcement.description
        category = .app
        self.isUnread = isUnread
        chatUnreadCount = nil
        repeatCount = nil
        icon = "megaphone.fill"
        tint = .accentColor
        peer = nil
    }

    init(chat: UserChat) {
        source = .chat(chat)
        id = "chat-\(chat.id)"
        date = chat.listActivityDate
        title = chat.peer.displayName
        body = chat.lastMessage?.previewText ?? "Новое сообщение"
        category = .messages
        isUnread = false
        chatUnreadCount = chat.unreadCount > 0 ? chat.unreadCount : nil
        repeatCount = nil
        icon = "message.fill"
        tint = .green
        peer = chat.peer
    }

    var deepLink: DeepLink? {
        switch source {
        case let .event(event):
            return event.deepLink
        case let .announcement(announcement):
            if case let .inApp(link) = announcement.linkTarget { return link }
            return nil
        case let .chat(chat):
            return DeepLink(destination: .chat(chatID: chat.id, peerUserID: chat.isGroup ? nil : chat.peer.userId))
        }
    }
}

struct NotificationDay: Identifiable {
    let id: Date
    let title: String
    let rows: [NotificationRow]
}

enum NotificationCenterFeed {
    static func rows(
        events: [NotificationFeedItem],
        announcements: [Announcement],
        readAnnouncements: [Announcement] = [],
        chats: [UserChat],
        includeChats: Bool
    ) -> [NotificationRow] {
        var rows = events.map { NotificationRow(event: $0) }

        func announcementRow(_ announcement: Announcement, isUnread: Bool) -> NotificationRow {
            let date = ServerTimestamp.parse(announcement.created_at) ?? Date()
            return NotificationRow(announcement: announcement, date: date, isUnread: isUnread)
        }

        rows.append(contentsOf: announcements.map { announcementRow($0, isUnread: true) })
        rows.append(contentsOf: readAnnouncements.map { announcementRow($0, isUnread: false) })

        if includeChats {
            rows.append(contentsOf: chats.filter(\.hasUnreadIndicator).map { NotificationRow(chat: $0) })
        }

        return rows.sorted { $0.date > $1.date }
    }

    static func days(from rows: [NotificationRow], calendar: Calendar = .current) -> [NotificationDay] {
        let grouped = Dictionary(grouping: rows) { calendar.startOfDay(for: $0.date) }
        return grouped.keys.sorted(by: >).map { day in
            NotificationDay(
                id: day,
                title: title(for: day, calendar: calendar),
                rows: grouped[day]?.sorted { $0.date > $1.date } ?? []
            )
        }
    }

    private static func title(for day: Date, calendar: Calendar) -> String {
        if calendar.isDateInToday(day) { return "Сегодня" }
        if calendar.isDateInYesterday(day) { return "Вчера" }

        let formatter = calendar.isDate(day, equalTo: Date(), toGranularity: .year)
            ? Formatters.fullDate
            : Formatters.fullDateWithYear
        let text = formatter.string(from: day)
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }
}
