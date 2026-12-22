import Foundation

struct WallAuthor: Hashable {
    let userID: String
    let name: String
    let avatarURL: String?
    let username: String?
}

struct WallPost: Identifiable, Hashable {
    let id: Int
    let ownerUserID: String
    let author: WallAuthor
    var body: String
    let createdAt: Date
    var editedAt: Date?
    let editableUntil: Date?
    let clientPostID: String?
    var photos: [PostPhoto]
    var reactions: ReactionSummary
    var commentsCount: Int
    var isPinned: Bool

    func isAuthored(by userID: String?) -> Bool {
        guard let userID, !userID.isEmpty else { return false }
        return author.userID == userID
    }

    func isEditable(by userID: String?, now: Date = Date()) -> Bool {
        guard isAuthored(by: userID), let editableUntil else { return false }
        return now < editableUntil
    }
}

struct WallDenial: Hashable {
    let code: String
    let message: String
}

struct WallCapabilities: Hashable {
    var isOwner: Bool
    var isModerator: Bool
    var canPost: Bool
    var postDenial: WallDenial?
    var canComment: Bool
    var commentDenial: WallDenial?
    var canReact: Bool

    static let unknown = WallCapabilities(
        isOwner: false,
        isModerator: false,
        canPost: false,
        postDenial: nil,
        canComment: false,
        commentDenial: nil,
        canReact: false
    )

    func canDelete(_ post: WallPost, viewerID: String?) -> Bool {
        isOwner || isModerator || post.isAuthored(by: viewerID)
    }
}

enum WallAudience: String, CaseIterable, Hashable {
    case everyone
    case contacts
    case owner
    case nobody
}

struct WallSettings: Hashable {
    var whoCanPost: WallAudience
    var whoCanComment: WallAudience

    static let defaults = WallSettings(whoCanPost: .everyone, whoCanComment: .everyone)
}

struct WallPage {
    let ownerUserID: String
    let capabilities: WallCapabilities
    let settings: WallSettings?
    let pinned: WallPost?
    let posts: [WallPost]
    let postsCount: Int?
    let nextBeforeID: Int?
    let hasMore: Bool
}

enum WallEvent {
    case created(WallPost, postsCount: Int)
    case updated(WallPost)
    case deleted(postID: Int, postsCount: Int)
    case pinned(postID: Int?)
    case reactions(postID: Int, ReactionSummary)
    case commentsCount(postID: Int, count: Int)
    case capabilitiesChanged
}

enum WallError: UserFacingError, Equatable {
    case refused(code: String, message: String)
    case notFound
    case signInRequired
    case photoUnavailable
    case unavailable

    var errorDescription: String? {
        switch self {
        case let .refused(_, message):
            return message
        case .notFound:
            return "Запись удалена или недоступна."
        case .signInRequired:
            return "Войдите в профиль, чтобы писать на стене."
        case .photoUnavailable:
            return "Фото больше недоступно. Выберите его ещё раз."
        case .unavailable:
            return "Нет связи с сервером. Проверьте подключение."
        }
    }
}
