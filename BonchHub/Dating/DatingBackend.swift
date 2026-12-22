import Foundation

enum DatingError: LocalizedError, Equatable {
    case signInRequired
    case profileRequired
    case quotaExhausted(resetsAt: Date)
    case notFound
    case refused(message: String)
    case unavailable

    var errorDescription: String? {
        switch self {
        case .signInRequired: return "Войдите в аккаунт, чтобы пользоваться знакомствами."
        case .profileRequired: return "Сначала создайте анкету."
        case .quotaExhausted: return "Лайки на сегодня закончились."
        case .notFound: return "Анкета больше недоступна."
        case let .refused(message): return message
        case .unavailable: return "Не удалось связаться с сервером. Проверьте подключение."
        }
    }
}

@MainActor
protocol DatingBackend: AnyObject {
    func me() async throws -> DatingOwnProfile?
    func save(_ draft: DatingProfileDraft) async throws -> DatingOwnProfile
    func uploadPhoto(_ photo: PreparedPhoto) async throws -> DatingPhoto
    func setPaused(_ paused: Bool) async throws -> DatingOwnProfile
    func deleteProfile() async throws

    func deck(mode: DatingMode?, filters: DatingFilters, cursor: String?) async throws -> DatingDeckPage
    func like(userID: String, target: DatingLikeTarget, comment: String?, mode: DatingMode?) async throws -> DatingLikeResult
    func skip(userID: String) async throws
    func undoSkip(userID: String) async throws
    func resetSkipped() async throws

    func incomingLikes(cursor: String?) async throws -> DatingLikesPage
    func markLikesSeen(_ ids: [String]) async throws
    func dismissLike(id: String) async throws

    func matches() async throws -> [DatingMatch]
    func sentLikes() async throws -> [DatingSentLike]
    func withdrawLike(userID: String) async throws

    func block(userID: String) async throws
    func unblock(userID: String) async throws
    func blocked() async throws -> [DatingProfile]
}

@MainActor
enum DatingBackendFactory {

    static func make(userID: String, viewer: DatingViewerContext) -> any DatingBackend {
        if usesDemo {
            return DatingDemoBackend(userID: userID, viewer: viewer)
        }
        return DatingRemoteBackend()
    }

    static var usesDemo: Bool {
        if DemoModeStore.isEnabled { return true }
        return false
    }

    static var opensRealChats: Bool { DemoModeStore.isEnabled || !usesDemo }
}

struct DatingViewerContext: Equatable {
    var firstName: String
    var academic: DatingAcademic?
    var groupID: String?
    var isVerifiedStudent: Bool
}
