import Foundation

@MainActor
final class DatingRemoteBackend: DatingBackend {
    private let client = APIClient.shared
    private static let timeout: TimeInterval = 20

    func me() async throws -> DatingOwnProfile? {
        let response: OwnEnvelope = try await request("dating/me", method: "GET")
        return try response.profile?.model()
    }

    func save(_ draft: DatingProfileDraft) async throws -> DatingOwnProfile {
        let normalized = DatingRules.normalized(draft)
        if let issue = DatingRules.issues(normalized).first {
            throw DatingError.refused(message: issue.message)
        }
        let response: OwnEnvelope = try await request("dating/me", method: "PUT", body: ProfileBody(normalized))
        guard let profile = try response.profile?.model() else { throw DatingError.unavailable }
        return profile
    }

    func uploadPhoto(_ photo: PreparedPhoto) async throws -> DatingPhoto {
        do {
            let dto: PhotoDTO = try await client.performMultipartUpload(
                endpoint: "dating/photos",
                files: [MultipartFormFile(fieldName: "file", fileName: "photo.jpg", mimeType: "image/jpeg", data: photo.uploadData)],
                successfulStatusCodes: [201],
                progress: { _ in }
            )
            let model = dto.model
            ImageCacheService.shared.store(photo.displayImage, for: model.url)
            return model
        } catch {
            throw Self.datingError(for: error)
        }
    }

    func setPaused(_ paused: Bool) async throws -> DatingOwnProfile {
        struct Body: Encodable { let paused: Bool }
        let response: OwnEnvelope = try await request("dating/me/paused", method: "PUT", body: Body(paused: paused))
        guard let profile = try response.profile?.model() else { throw DatingError.profileRequired }
        return profile
    }

    func deleteProfile() async throws {
        let _: Ack = try await request("dating/me", method: "DELETE")
    }

    func deck(mode: DatingMode?, filters: DatingFilters, cursor: String?) async throws -> DatingDeckPage {
        var query = [
            URLQueryItem(name: "ageMin", value: String(filters.ageMin)),
            URLQueryItem(name: "ageMax", value: String(filters.ageMax)),
        ]
        if let mode { query.append(URLQueryItem(name: "mode", value: mode.rawValue)) }
        if filters.verifiedOnly { query.append(URLQueryItem(name: "verifiedOnly", value: "true")) }
        if !filters.courses.isEmpty {
            query.append(URLQueryItem(name: "courses", value: filters.courses.sorted().map(String.init).joined(separator: ",")))
        }
        if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
        let dto: DeckDTO = try await request("dating/deck", method: "GET", queryItems: query)
        return DatingDeckPage(
            profiles: dto.profiles.map(\.model),
            nextCursor: dto.nextCursor,
            quota: try dto.quota.model(),
            hasSkipped: dto.hasSkipped
        )
    }

    func like(userID: String, target: DatingLikeTarget, comment: String?, mode: DatingMode?) async throws -> DatingLikeResult {
        struct Body: Encodable {
            let userId: String
            let target: TargetDTO
            let comment: String?
            let mode: String?
        }
        let dto: LikeResultDTO = try await request(
            "dating/likes", method: "POST",
            body: Body(userId: userID, target: TargetDTO(target), comment: comment, mode: mode?.rawValue)
        )
        let quota = try dto.quota.model()
        if dto.result == "matched", let match = dto.match {
            return .matched(try match.model(), quota)
        }
        return .sent(quota)
    }

    func skip(userID: String) async throws {
        struct Body: Encodable { let userId: String }
        let _: Ack = try await request("dating/skips", method: "POST", body: Body(userId: userID))
    }

    func undoSkip(userID: String) async throws {
        let _: Ack = try await request("dating/skips/\(Self.path(userID))", method: "DELETE")
    }

    func resetSkipped() async throws {
        let _: Ack = try await request("dating/skips", method: "DELETE")
    }

    func incomingLikes(cursor: String?) async throws -> DatingLikesPage {
        let query = cursor.map { [URLQueryItem(name: "cursor", value: $0)] }
        let dto: IncomingPageDTO = try await request("dating/likes/incoming", method: "GET", queryItems: query)
        return DatingLikesPage(likes: try dto.likes.map { try $0.model() }, nextCursor: dto.nextCursor)
    }

    func markLikesSeen(_ ids: [String]) async throws {
        guard !ids.isEmpty else { return }
        struct Body: Encodable { let ids: [String] }
        let _: Ack = try await request("dating/likes/incoming/seen", method: "POST", body: Body(ids: ids))
    }

    func dismissLike(id: String) async throws {
        let _: Ack = try await request("dating/likes/incoming/\(Self.path(id))", method: "DELETE")
    }

    func matches() async throws -> [DatingMatch] {
        struct Response: Decodable { let matches: [MatchDTO] }
        let response: Response = try await request("dating/matches", method: "GET")
        return try response.matches.map { try $0.model() }
    }

    func sentLikes() async throws -> [DatingSentLike] {
        struct Response: Decodable { let likes: [SentLikeDTO] }
        let response: Response = try await request("dating/likes/sent", method: "GET")
        return try response.likes.map { try $0.model() }
    }

    func withdrawLike(userID: String) async throws {
        let _: Ack = try await request("dating/likes/sent/\(Self.path(userID))", method: "DELETE")
    }

    func block(userID: String) async throws {
        let _: Ack = try await request("dating/blocks/\(Self.path(userID))", method: "PUT")
    }

    func unblock(userID: String) async throws {
        let _: Ack = try await request("dating/blocks/\(Self.path(userID))", method: "DELETE")
    }

    func blocked() async throws -> [DatingProfile] {
        struct Response: Decodable { let profiles: [ProfileDTO] }
        let response: Response = try await request("dating/blocks", method: "GET")
        return response.profiles.map(\.model)
    }

    private struct EmptyBody: Encodable {}
    private struct Ack: Decodable {}

    private static func path(_ component: String) -> String {
        component.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? component
    }

    private func request<Response: Decodable>(
        _ endpoint: String,
        method: String,
        queryItems: [URLQueryItem]? = nil
    ) async throws -> Response {
        try await request(endpoint, method: method, body: nil as EmptyBody?, queryItems: queryItems)
    }

    private func request<Response: Decodable, Body: Encodable>(
        _ endpoint: String,
        method: String,
        body: Body?,
        queryItems: [URLQueryItem]? = nil
    ) async throws -> Response {
        do {
            return try await client.performRequest(
                endpoint: endpoint,
                method: method,
                body: body,
                queryItems: queryItems,
                timeoutInterval: Self.timeout,
                requiresAuthenticatedSession: true
            )
        } catch {
            throw Self.datingError(for: error)
        }
    }

    private struct RefusalDTO: Decodable {
        struct Detail: Decodable {
            let code: String
            let message: String
            let resetsAt: String?
        }

        let detail: Detail
    }

    static func datingError(for error: Error) -> Error {
        if error.isCancellation { return CancellationError() }
        if error is DatingError { return error }
        if error is URLError || error is DecodingError { return DatingError.unavailable }
        guard let apiError = error as? APIClientError else { return error }
        switch apiError {
        case .missingSession, .sessionExpired:
            return DatingError.signInRequired
        case let .rateLimited(notice):
            return DatingError.refused(message: notice.message)
        case .unsupported:
            return DatingError.unavailable
        case let .httpStatus(status, body):
            if let data = body?.data(using: .utf8),
               let refusal = try? JSONDecoder().decode(RefusalDTO.self, from: data) {
                switch refusal.detail.code {
                case "profile_required":
                    return DatingError.profileRequired
                case "profile_not_found":
                    return DatingError.notFound
                case "quota_exhausted":
                    let resetsAt = refusal.detail.resetsAt.flatMap(DatingWire.date)
                        ?? DatingRules.nextReset(after: Date())
                    return DatingError.quotaExhausted(resetsAt: resetsAt)
                default:
                    return DatingError.refused(message: refusal.detail.message)
                }
            }
            switch status {
            case 401: return DatingError.signInRequired
            case 404: return DatingError.notFound
            case 413: return DatingError.refused(message: "Фото слишком большое.")
            case 400..<500 where status != 408 && status != 429:
                return DatingError.refused(message: "Сервер отклонил запрос.")
            default:
                return DatingError.unavailable
            }
        }
    }
}

nonisolated enum DatingWire {
    private static let withFraction: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let plain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func date(_ raw: String) -> Date? {
        plain.date(from: raw) ?? withFraction.date(from: raw)
    }

    static func requiredDate(_ raw: String?) throws -> Date {
        guard let raw, let date = date(raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Неверная дата: \(raw ?? "nil")"))
        }
        return date
    }

    static func birthDate(_ raw: String?) -> DatingBirthDate? {
        guard let parts = raw?.split(separator: "-").compactMap({ Int($0) }), parts.count == 3 else { return nil }
        return DatingBirthDate(year: parts[0], month: parts[1], day: parts[2])
    }

    static func birthDateString(_ value: DatingBirthDate) -> String {
        String(format: "%04d-%02d-%02d", value.year, value.month, value.day)
    }

    static func modes(_ raw: [String]) -> [DatingMode] {
        raw.compactMap(DatingMode.init(rawValue:))
    }
}

private struct PhotoDTO: Decodable {
    let id: String
    let url: URL

    var model: DatingPhoto { DatingPhoto(id: id, url: url) }
}

nonisolated private struct AnswerDTO: Codable {
    let promptId: String
    let answer: String

    init(_ answer: DatingPromptAnswer) {
        promptId = answer.promptID
        self.answer = answer.answer
    }

    var model: DatingPromptAnswer { DatingPromptAnswer(promptID: promptId, answer: answer) }
}

private struct AcademicDTO: Decodable {
    let faculty: String?
    let course: Int?

    var model: DatingAcademic? {
        let value = DatingAcademic(faculty: faculty, course: course)
        return value.isEmpty ? nil : value
    }
}

private struct TargetDTO: Codable {
    let kind: String
    let id: String

    init(_ target: DatingLikeTarget) {
        switch target {
        case let .photo(id): kind = "photo"; self.id = id
        case let .prompt(id): kind = "prompt"; self.id = id
        }
    }

    var model: DatingLikeTarget { kind == "prompt" ? .prompt(id: id) : .photo(id: id) }
}

private struct QuotaDTO: Decodable {
    let limit: Int
    let remaining: Int
    let resetsAt: String

    func model() throws -> DatingQuota {
        DatingQuota(limit: limit, remaining: remaining, resetsAt: try DatingWire.requiredDate(resetsAt))
    }
}

private struct ProfileDTO: Decodable {
    let id: String
    let firstName: String
    let age: Int
    let modes: [String]
    let photos: [PhotoDTO]
    let about: String
    let answers: [AnswerDTO]
    let interestIds: [String]
    let academic: AcademicDTO?
    let isVerifiedStudent: Bool

    var model: DatingProfile {
        DatingProfile(
            id: id,
            firstName: firstName,
            age: age,
            modes: DatingWire.modes(modes),
            photos: photos.map(\.model),
            about: about,
            answers: answers.map(\.model),
            interestIDs: interestIds,
            academic: academic?.model,
            isVerifiedStudent: isVerifiedStudent
        )
    }
}

private struct OwnEnvelope: Decodable {
    let profile: OwnProfileDTO?
}

private struct OwnProfileDTO: Decodable {
    struct Content: Decodable {
        let modes: [String]
        let birthDate: String?
        let gender: String?
        let audience: String?
        let photos: [PhotoDTO]
        let answers: [AnswerDTO]
        let interestIds: [String]
        let about: String
        let showsAcademic: Bool
        let hidesFromClassmates: Bool
    }

    let userId: String
    let firstName: String
    let content: Content
    let status: String
    let moderationReason: String?
    let academic: AcademicDTO?
    let isVerifiedStudent: Bool
    let createdAt: String?

    func model() throws -> DatingOwnProfile {
        var draft = DatingProfileDraft()
        draft.modes = DatingWire.modes(content.modes)
        draft.birthDate = DatingWire.birthDate(content.birthDate)
        draft.gender = content.gender.flatMap(DatingGender.init(rawValue:))
        draft.audience = content.audience.flatMap(DatingAudience.init(rawValue:))
        draft.photos = content.photos.map(\.model)
        draft.answers = content.answers.map(\.model)
        draft.interestIDs = content.interestIds
        draft.about = content.about
        draft.showsAcademic = content.showsAcademic
        draft.hidesFromClassmates = content.hidesFromClassmates

        let profileStatus: DatingProfileStatus
        switch status {
        case "paused": profileStatus = .paused
        case "hidden": profileStatus = .hiddenByModeration(reason: moderationReason ?? "Анкета скрыта модерацией.")
        default: profileStatus = .active
        }
        return DatingOwnProfile(
            userID: userId,
            firstName: firstName,
            content: draft,
            status: profileStatus,
            academic: academic?.model,
            isVerifiedStudent: isVerifiedStudent,
            createdAt: createdAt.flatMap(DatingWire.date) ?? Date()
        )
    }
}

private struct ProfileBody: Encodable {
    let modes: [String]
    let birthDate: String?
    let gender: String?
    let audience: String?
    let photoIds: [String]
    let answers: [AnswerDTO]
    let interestIds: [String]
    let about: String
    let showsAcademic: Bool
    let hidesFromClassmates: Bool

    init(_ draft: DatingProfileDraft) {
        modes = draft.modes.map(\.rawValue)
        birthDate = draft.birthDate.map(DatingWire.birthDateString)
        gender = draft.gender?.rawValue
        audience = draft.audience?.rawValue
        photoIds = draft.photos.map(\.id)
        answers = draft.answers.map(AnswerDTO.init)
        interestIds = draft.interestIDs
        about = draft.about
        showsAcademic = draft.showsAcademic
        hidesFromClassmates = draft.hidesFromClassmates
    }
}

private struct DeckDTO: Decodable {
    let profiles: [ProfileDTO]
    let nextCursor: String?
    let quota: QuotaDTO
    let hasSkipped: Bool
}

private struct MatchDTO: Decodable {
    let id: String
    let profile: ProfileDTO
    let target: TargetDTO
    let startedByMe: Bool
    let comment: String?
    let mode: String
    let peerUserId: String
    let createdAt: String

    func model() throws -> DatingMatch {
        DatingMatch(
            id: id,
            profile: profile.model,
            target: target.model,
            startedByMe: startedByMe,
            comment: comment,
            mode: DatingMode(rawValue: mode) ?? .friendship,
            peerUserID: peerUserId,
            createdAt: try DatingWire.requiredDate(createdAt)
        )
    }
}

private struct LikeResultDTO: Decodable {
    let result: String
    let match: MatchDTO?
    let quota: QuotaDTO
}

private struct IncomingLikeDTO: Decodable {
    let id: String
    let profile: ProfileDTO
    let target: TargetDTO
    let comment: String?
    let mode: String
    let createdAt: String
    let isNew: Bool

    func model() throws -> DatingIncomingLike {
        DatingIncomingLike(
            id: id,
            profile: profile.model,
            target: target.model,
            comment: comment,
            mode: DatingMode(rawValue: mode) ?? .friendship,
            createdAt: try DatingWire.requiredDate(createdAt),
            isNew: isNew
        )
    }
}

private struct IncomingPageDTO: Decodable {
    let likes: [IncomingLikeDTO]
    let nextCursor: String?
}

private struct SentLikeDTO: Decodable {
    let id: String
    let profile: ProfileDTO
    let target: TargetDTO
    let comment: String?
    let mode: String
    let createdAt: String

    func model() throws -> DatingSentLike {
        DatingSentLike(
            id: id,
            profile: profile.model,
            target: target.model,
            comment: comment,
            mode: DatingMode(rawValue: mode) ?? .friendship,
            createdAt: try DatingWire.requiredDate(createdAt)
        )
    }
}
