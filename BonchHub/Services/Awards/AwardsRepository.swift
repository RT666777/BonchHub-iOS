import Foundation

nonisolated protocol AwardsRepository: Sendable {
    func profile(userId: String) async throws -> AwardsProfile

    func setPinned(_ isPinned: Bool, userAwardId: UserAward.ID) async throws -> UserAward

    func setHidden(_ isHidden: Bool, userAwardId: UserAward.ID) async throws -> UserAward

    func setCardStickers(_ layout: [(userAwardId: UserAward.ID, placement: AwardCardPlacement)]) async throws -> AwardsProfile
}

nonisolated enum AwardsError: LocalizedError, Equatable {
    case pinLimitReached(Int)
    case unavailable
    case awardNotFound
    case cardStickerLimitReached(Int)
    case refused(String)

    var errorDescription: String? {
        switch self {
        case .pinLimitReached(let limit):
            "Закрепить можно не больше \(limit) наград — столько видно в профиле. Открепите одну из них, чтобы закрепить эту."
        case .unavailable:
            "Награды сейчас недоступны. Попробуйте позже."
        case .awardNotFound:
            "Этой награды больше нет в профиле."
        case .cardStickerLimitReached(let limit):
            "На карточке помещается не больше \(limit) стикеров."
        case .refused(let message):
            message
        }
    }
}

nonisolated enum AwardsRepositoryProvider {
    static func current() -> any AwardsRepository {
        return DemoModeStore.isEnabled ? UnavailableAwardsRepository() : RemoteAwardsRepository()
    }
}

nonisolated struct UnavailableAwardsRepository: AwardsRepository {
    func profile(userId: String) async throws -> AwardsProfile {
        AwardsProfile(awards: [], pinLimit: UserAward.defaultPinLimit)
    }

    func setPinned(_ isPinned: Bool, userAwardId: UserAward.ID) async throws -> UserAward {
        throw AwardsError.unavailable
    }

    func setHidden(_ isHidden: Bool, userAwardId: UserAward.ID) async throws -> UserAward {
        throw AwardsError.unavailable
    }

    func setCardStickers(_ layout: [(userAwardId: UserAward.ID, placement: AwardCardPlacement)]) async throws -> AwardsProfile {
        throw AwardsError.unavailable
    }
}
