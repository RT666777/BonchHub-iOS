import Foundation

struct FeedAuthor: Hashable, Identifiable {
    let id: String
    let name: String
    let username: String?
    let avatarURL: String?
    let group: String?
    let isOfficial: Bool
    let profile: PublicProfileRoute?
}

struct FeedPoll: Hashable {
    struct Option: Hashable, Identifiable {
        let id: Int
        var title: String
        var votes: Int
    }

    var options: [Option]
    var votedOptionID: Int?
    var closesAt: Date?
    var isClosedOnServer = false

    var totalVotes: Int { options.reduce(0) { $0 + $1.votes } }
    var hasVoted: Bool { votedOptionID != nil }

    func isClosed(now: Date = .now) -> Bool {
        isClosedOnServer || closesAt.map { now >= $0 } == true
    }

    func deadline(now: Date = .now) -> String {
        guard let closesAt else { return "" }
        if isClosed(now: now) { return "завершён" }
        let hours = Int(closesAt.timeIntervalSince(now) / 3600)
        if hours < 1 { return "меньше часа" }
        if hours < 24 { return "ещё \(hours) \(FeedFormat.plural(hours, "час", "часа", "часов"))" }
        let days = (hours + 12) / 24
        return "ещё \(days) \(FeedFormat.plural(days, "день", "дня", "дней"))"
    }

    func share(of option: Option) -> Double {
        guard totalVotes > 0 else { return 0 }
        return Double(option.votes) / Double(totalVotes)
    }
}

struct FeedLessonRef: Hashable {
    let subject: String
    let kind: String
    let when: String
    let room: String

    var details: String {
        [kind, when, room].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

enum FeedAudience: String, CaseIterable, Identifiable {
    case everyone, group, followers

    var id: Self { self }

    var title: String {
        switch self {
        case .everyone: "Все студенты"
        case .group: "Моя группа"
        case .followers: "Подписчики"
        }
    }

    var symbol: String {
        switch self {
        case .everyone: "globe"
        case .group: "person.3"
        case .followers: "person.2"
        }
    }
}

enum FeedReplyPolicy: String, CaseIterable, Identifiable {
    case everyone, followers, nobody

    var id: Self { self }

    var title: String {
        switch self {
        case .everyone: "Все"
        case .followers: "Подписчики"
        case .nobody: "Никто"
        }
    }
}

struct FeedReply: Hashable, Identifiable {
    struct Addressee: Hashable {
        let replyID: Int
        let author: FeedAuthor

        var mention: String {
            "@\(author.username ?? author.name)"
        }
    }

    let id: Int
    let author: FeedAuthor
    var body: String
    let createdAt: Date
    var reactions: ReactionSummary = .none
    var replyTo: Addressee?
    var children: [FeedReply] = []
    var rootID: Int?
    var isDeleted = false

    var reactionsTotal: Int { reactions.counts.reduce(0) { $0 + $1.count } }
}

struct FeedCapabilities: Hashable {
    var isMine = false
    var isModerator = false
    var canReply = false
    var replyDenial: String?
    var canReact = false
    var canDelete = false
    var followsAuthor = false

    static let own = FeedCapabilities(isMine: true, canReply: true, canReact: true, canDelete: true)
}

enum FeedReplyPreviewReason: String, Hashable {
    case friend
    case answered
    case following
    case author
    case popular

    var caption: String? {
        switch self {
        case .friend: "Ответ друга"
        case .answered: "Автор ответил"
        case .following: "Из ваших подписок"
        case .author, .popular: nil
        }
    }

    var systemImage: String {
        switch self {
        case .friend: "person.2.fill"
        case .answered: "checkmark.bubble.fill"
        case .following: "person.fill.checkmark"
        case .author, .popular: "bubble.left.fill"
        }
    }
}

struct FeedPost: Hashable, Identifiable {
    let id: Int
    let author: FeedAuthor
    let createdAt: Date
    var editedAt: Date?
    var editableUntil: Date?
    var body: String
    var photos: [PostPhoto] = []
    var poll: FeedPoll?
    var lesson: FeedLessonRef?
    var reactions: ReactionSummary = .none
    var views: Int
    var replyCount = 0
    var topReply: FeedReply?
    var topReplyChildCount = 0
    var topReplyReason: FeedReplyPreviewReason?
    var replies: [FeedReply] = []
    var audience: FeedAudience = .everyone
    var replyPolicy: FeedReplyPolicy = .everyone
    var capabilities = FeedCapabilities()
    var isSeen = false

    var acceptsReplies: Bool { capabilities.canReply }

    func isEditable(now: Date = .now) -> Bool {
        capabilities.isMine && editableUntil.map { now < $0 } == true
    }
}

enum FeedScope: String, CaseIterable {
    case forYou, following
}

enum FeedSection: String, CaseIterable, Identifiable {
    case forYou, following, walls

    var id: Self { self }

    var title: String {
        switch self {
        case .forYou: "Для вас"
        case .following: "Подписки"
        case .walls: "Стены"
        }
    }

    var postScope: FeedScope? {
        switch self {
        case .forYou: .forYou
        case .following: .following
        case .walls: nil
        }
    }
}

enum FeedFormat {
    static func relative(_ date: Date, now: Date = .now) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        switch seconds {
        case ..<60: return "сейчас"
        case ..<3600: return "\(Int(seconds / 60)) мин"
        case ..<86_400: return "\(Int(seconds / 3600)) ч"
        default: return "\(Int(seconds / 86_400)) дн"
        }
    }

    static func count(_ value: Int) -> String {
        guard value >= 1000 else { return "\(value)" }
        let thousands = (Double(value) / 1000 * 10).rounded() / 10
        return thousands.formatted(.number.precision(.fractionLength(0...1)).locale(Formatters.ruLocale)) + " тыс."
    }

    static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let mod10 = n % 10, mod100 = n % 100
        if mod10 == 1 && mod100 != 11 { return one }
        if (2...4).contains(mod10) && !(12...14).contains(mod100) { return few }
        return many
    }

    static func replies(_ n: Int) -> String {
        "\(n) \(plural(n, "ответ", "ответа", "ответов"))"
    }
}
