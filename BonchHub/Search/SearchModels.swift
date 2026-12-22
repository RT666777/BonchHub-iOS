import Foundation

nonisolated enum SearchSectionID: String, Hashable, Sendable, Codable {
    case settings
    case actions
    case people
    case tasks
    case teachers
    case group
    case messages
}

nonisolated enum SearchItemKind: Hashable, Sendable, Codable {
    case section
    case setting
    case action
    case link
    case person
    case chat
    case message
    case letter
    case teacher
    case task
    case groupPost
    case other(String)

    init(rawValue: String) {
        switch rawValue {
        case "section": self = .section
        case "setting": self = .setting
        case "action": self = .action
        case "link": self = .link
        case "person": self = .person
        case "chat": self = .chat
        case "message": self = .message
        case "letter": self = .letter
        case "teacher": self = .teacher
        case "task": self = .task
        case "group_post": self = .groupPost
        default: self = .other(rawValue)
        }
    }

    var rawValue: String {
        switch self {
        case .section: return "section"
        case .setting: return "setting"
        case .action: return "action"
        case .link: return "link"
        case .person: return "person"
        case .chat: return "chat"
        case .message: return "message"
        case .letter: return "letter"
        case .teacher: return "teacher"
        case .task: return "task"
        case .groupPost: return "group_post"
        case let .other(value): return value
        }
    }

    init(from decoder: Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

nonisolated struct SearchHighlightedText: Hashable, Sendable, Codable {
    let text: String
    let highlights: [SearchRange]
}

nonisolated struct SearchRange: Hashable, Sendable, Codable {
    let lowerBound: Int
    let upperBound: Int

    init(_ lowerBound: Int, _ upperBound: Int) {
        self.lowerBound = lowerBound
        self.upperBound = upperBound
    }

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        lowerBound = try container.decode(Int.self)
        upperBound = try container.decode(Int.self)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(lowerBound)
        try container.encode(upperBound)
    }
}

nonisolated struct SearchItem: Identifiable, Hashable, Sendable, Codable {
    let id: String
    let kind: SearchItemKind
    let title: String
    var titleHighlights: [SearchRange]
    let subtitle: String?
    let path: [String]
    let icon: String?
    let color: String?
    let link: String?
    let action: String?
    let locked: String?
    var snippet: SearchHighlightedText?

    let anchor: String?
    let userId: String?
    let username: String?
    let avatarUrl: String?
    let isFriend: Bool?
    let chatId: Int?
    let isGroup: Bool?
    let messageId: Int?
    let peerUserId: String?
    let sentAt: String?
    let letterId: String?
    let box: String?
    let date: String?
    let time: String?
    let fileName: String?
    let teacherId: Int?
    let photoUrl: String?
    let taskId: Int?
    let isCompleted: Bool?
    let dueAt: String?
    let dueDate: String?
    let postId: Int?

    var isLocked: Bool { locked != nil }

    private enum CodingKeys: String, CodingKey {
        case id, kind, title, titleHighlights, subtitle, path, icon, color, link, action, locked, snippet
        case anchor, userId, username, avatarUrl, isFriend, chatId, isGroup, messageId, peerUserId, sentAt
        case letterId, box, date, time, fileName, teacherId, photoUrl, taskId, isCompleted, dueAt, dueDate, postId
    }

    init(
        id: String,
        kind: SearchItemKind,
        title: String,
        titleHighlights: [SearchRange] = [],
        subtitle: String? = nil,
        path: [String] = [],
        icon: String? = nil,
        color: String? = nil,
        link: String? = nil,
        action: String? = nil,
        locked: String? = nil,
        snippet: SearchHighlightedText? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.titleHighlights = titleHighlights
        self.subtitle = subtitle
        self.path = path
        self.icon = icon
        self.color = color
        self.link = link
        self.action = action
        self.locked = locked
        self.snippet = snippet
        anchor = nil
        userId = nil
        username = nil
        avatarUrl = nil
        isFriend = nil
        chatId = nil
        isGroup = nil
        messageId = nil
        peerUserId = nil
        sentAt = nil
        letterId = nil
        box = nil
        date = nil
        time = nil
        fileName = nil
        teacherId = nil
        photoUrl = nil
        taskId = nil
        isCompleted = nil
        dueAt = nil
        dueDate = nil
        postId = nil
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decode(SearchItemKind.self, forKey: .kind)
        title = try c.decode(String.self, forKey: .title)
        titleHighlights = (try? c.decodeIfPresent([SearchRange].self, forKey: .titleHighlights)) ?? []
        subtitle = Self.text(c, .subtitle)
        path = (try? c.decodeIfPresent([String].self, forKey: .path)) ?? []
        icon = Self.text(c, .icon)
        color = Self.text(c, .color)
        link = Self.text(c, .link)
        action = Self.text(c, .action)
        locked = Self.text(c, .locked)
        snippet = try? c.decodeIfPresent(SearchHighlightedText.self, forKey: .snippet)
        anchor = Self.text(c, .anchor)
        userId = Self.text(c, .userId)
        username = Self.text(c, .username)
        avatarUrl = Self.text(c, .avatarUrl)
        isFriend = try? c.decodeIfPresent(Bool.self, forKey: .isFriend)
        chatId = Self.number(c, .chatId)
        isGroup = try? c.decodeIfPresent(Bool.self, forKey: .isGroup)
        messageId = Self.number(c, .messageId)
        peerUserId = Self.text(c, .peerUserId)
        sentAt = Self.text(c, .sentAt)
        letterId = Self.text(c, .letterId)
        box = Self.text(c, .box)
        date = Self.text(c, .date)
        time = Self.text(c, .time)
        fileName = Self.text(c, .fileName)
        teacherId = Self.number(c, .teacherId)
        photoUrl = Self.text(c, .photoUrl)
        taskId = Self.number(c, .taskId)
        isCompleted = try? c.decodeIfPresent(Bool.self, forKey: .isCompleted)
        dueAt = Self.text(c, .dueAt)
        dueDate = Self.text(c, .dueDate)
        postId = Self.number(c, .postId)
    }

    private static func text(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> String? {
        if let value = try? c.decodeIfPresent(String.self, forKey: key) {
            return value.isEmpty ? nil : value
        }
        if let value = try? c.decodeIfPresent(Int.self, forKey: key) {
            return String(value)
        }
        return nil
    }

    private static func number(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int? {
        if let value = try? c.decodeIfPresent(Int.self, forKey: key) {
            return value
        }
        if let value = try? c.decodeIfPresent(String.self, forKey: key) {
            return Int(value)
        }
        return nil
    }

    var forHistory: SearchItem {
        var copy = self
        copy.snippet = nil
        copy.titleHighlights = []
        return copy
    }
}

nonisolated struct SearchCorrection: Hashable, Sendable, Decodable {
    let text: String
    let kind: String
}

nonisolated struct SearchSection: Identifiable, Hashable, Sendable, Decodable {
    let id: SearchSectionID
    let title: String
    var items: [SearchItem]
    let total: Int
    var hasMore: Bool
    var nextCursor: String?

    private enum CodingKeys: String, CodingKey {
        case id, title, items, total, hasMore, nextCursor
    }

    init(id: SearchSectionID, title: String, items: [SearchItem], total: Int, hasMore: Bool, nextCursor: String? = nil) {
        self.id = id
        self.title = title
        self.items = items
        self.total = total
        self.hasMore = hasMore
        self.nextCursor = nextCursor
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(SearchSectionID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        items = (try c.decodeIfPresent(LossyArray<SearchItem>.self, forKey: .items))?.elements ?? []
        total = (try? c.decodeIfPresent(Int.self, forKey: .total)) ?? items.count
        hasMore = (try? c.decodeIfPresent(Bool.self, forKey: .hasMore)) ?? false
        nextCursor = try? c.decodeIfPresent(String.self, forKey: .nextCursor)
    }
}

nonisolated struct SearchResponse: Hashable, Sendable, Decodable {
    let query: String
    let correction: SearchCorrection?
    let topHit: SearchItem?
    let sections: [SearchSection]
    let partial: [SearchSectionID]

    private enum CodingKeys: String, CodingKey {
        case query, correction, topHit, sections, partial
    }

    init(
        query: String,
        correction: SearchCorrection? = nil,
        topHit: SearchItem? = nil,
        sections: [SearchSection],
        partial: [SearchSectionID] = []
    ) {
        self.query = query
        self.correction = correction
        self.topHit = topHit
        self.sections = sections
        self.partial = partial
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        query = (try? c.decodeIfPresent(String.self, forKey: .query)) ?? ""
        correction = try? c.decodeIfPresent(SearchCorrection.self, forKey: .correction)
        topHit = try? c.decodeIfPresent(SearchItem.self, forKey: .topHit)
        sections = (try c.decodeIfPresent(LossyArray<SearchSection>.self, forKey: .sections))?.elements
            .filter { !$0.items.isEmpty } ?? []
        partial = ((try? c.decodeIfPresent([String].self, forKey: .partial)) ?? [])
            .compactMap(SearchSectionID.init(rawValue:))
    }

    var isEmpty: Bool { topHit == nil && sections.isEmpty }
}

nonisolated struct LossyArray<Element: Decodable>: Decodable {
    let elements: [Element]

    private struct Skip: Decodable {
        init(from decoder: Decoder) throws {}
    }

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var elements: [Element] = []
        while !container.isAtEnd {
            if let element = try? container.decode(Element.self) {
                elements.append(element)
            } else {
                _ = try? container.decode(Skip.self)
            }
        }
        self.elements = elements
    }
}
