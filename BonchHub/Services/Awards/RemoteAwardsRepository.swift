import Foundation

nonisolated struct RemoteAwardsRepository: AwardsRepository {
    func profile(userId: String) async throws -> AwardsProfile {
        let isOwner = await APIClient.shared.authenticatedUserId == userId
        let endpoint = isOwner ? "awards/me" : "awards/users/\(AwardsAPI.pathComponent(userId))"
        let response: AwardsProfileDTO = try await AwardsAPI.request(endpoint, method: "GET", requiresSession: isOwner)
        return response.profile
    }

    func setPinned(_ isPinned: Bool, userAwardId: UserAward.ID) async throws -> UserAward {
        try await change("awards/me/\(userAwardId)/pinned", body: PinnedBody(pinned: isPinned))
    }

    func setHidden(_ isHidden: Bool, userAwardId: UserAward.ID) async throws -> UserAward {
        try await change("awards/me/\(userAwardId)/hidden", body: HiddenBody(hidden: isHidden))
    }

    func setCardStickers(_ layout: [(userAwardId: UserAward.ID, placement: AwardCardPlacement)]) async throws -> AwardsProfile {
        let body = AwardCardStickersBody(stickers: layout.map { item in
            AwardCardStickersBody.Item(
                userAwardId: item.userAwardId,
                x: item.placement.x,
                y: item.placement.y,
                size: item.placement.size,
                rotation: item.placement.rotation
            )
        })
        let response: AwardsProfileDTO = try await AwardsAPI.request(
            "awards/me/card-stickers",
            method: "PUT",
            body: body,
            requiresSession: true
        )
        return response.profile
    }

    private func change<Body: Encodable & Sendable>(_ endpoint: String, body: Body) async throws -> UserAward {
        let response: AwardOwnerChangeDTO = try await AwardsAPI.request(
            endpoint,
            method: "PUT",
            body: body,
            requiresSession: true
        )
        guard let award = response.award.userAward else { throw AwardsError.awardNotFound }
        return award
    }
}

nonisolated enum AwardsAPI {
    static let timeout: TimeInterval = 15

    static func request<Response: Decodable & Sendable, Body: Encodable & Sendable>(
        _ endpoint: String,
        method: String,
        body: Body? = nil as NoBody?,
        requiresSession: Bool = false,
        successfulStatusCodes: Set<Int> = [200]
    ) async throws -> Response {
        do {
            return try await APIClient.shared.performRequest(
                endpoint: endpoint,
                method: method,
                body: body,
                timeoutInterval: timeout,
                successfulStatusCodes: successfulStatusCodes,
                requiresAuthenticatedSession: requiresSession
            )
        } catch {
            throw translate(error)
        }
    }

    static func translate(_ error: Error) -> Error {
        if error is CancellationError { return error }
        if let urlError = error as? URLError {
            return urlError.code == .cancelled ? CancellationError() : AwardsError.unavailable
        }
        if error is DecodingError { return AwardsError.unavailable }

        guard let apiError = error as? APIClientError else { return error }
        switch apiError {
        case .missingSession, .sessionExpired, .rateLimited:
            return apiError
        case .unsupported:
            return AwardsError.unavailable
        case .httpStatus(_, let body):
            if let refusal = AwardsRefusalDTO.decode(from: body) {
                switch refusal.code {
                case "pin_limit":
                    return AwardsError.pinLimitReached(refusal.limit ?? UserAward.defaultPinLimit)
                case "award_not_owned", "award_not_found":
                    return AwardsError.awardNotFound
                case "card_sticker_limit":
                    return AwardsError.cardStickerLimitReached(refusal.limit ?? AwardCardPlacement.defaultLimit)
                default:
                    return AwardsError.refused(refusal.message)
                }
            }
            return AwardsError.unavailable
        }
    }

    static func pathComponent(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_."))) ?? value
    }

    struct NoBody: Encodable, Sendable {}
}

private nonisolated struct PinnedBody: Encodable, Sendable {
    let pinned: Bool
}

private nonisolated struct HiddenBody: Encodable, Sendable {
    let hidden: Bool
}
