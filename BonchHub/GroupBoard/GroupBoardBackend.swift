import Foundation

enum GroupBoardError: LocalizedError {
    case signInRequired
    case notFound
    case refused(code: String, message: String)
    case unavailable

    var errorDescription: String? {
        switch self {
        case .signInRequired: return "Войдите в аккаунт."
        case .notFound: return "Публикация не найдена — возможно, её удалили."
        case let .refused(_, message): return message
        case .unavailable: return "Не удалось связаться с сервером. Проверьте подключение."
        }
    }

    var isPermanent: Bool {
        switch self {
        case .notFound, .refused: return true
        case .signInRequired, .unavailable: return false
        }
    }
}

@MainActor
protocol GroupBoardBackend: AnyObject {
    var isLive: Bool { get }
    func overview() async throws -> GroupOverview
    func posts(since cursor: Int?, groupID: Int?) async throws -> GroupPostsSnapshotDTO
    func lessonHomework(day: String, pairNumber: String) async throws -> [GroupPostDTO]
    func create(_ body: GroupPostBody) async throws -> GroupPostDTO
    func update(postID: Int, _ body: GroupPostBody) async throws -> GroupPostDTO
    func delete(postID: Int) async throws
    func resolve(postID: Int, _ body: GroupPostBody) async throws -> GroupPostDTO
    func markRead(_ ids: [Int]) async throws
    func restore(postID: Int) async throws -> GroupPostDTO
    func setSubgroup(_ value: Int?) async throws -> GroupOverview
    func members() async throws -> [GroupMember]
    func setAssistant(userID: String, isAssistant: Bool) async throws -> GroupOverview
    func upload(data: Data, fileName: String, mimeType: String,
                progress: @escaping @Sendable (Double) -> Void) async throws -> TaskSharedAttachment
}

@MainActor
enum GroupBoardBackendFactory {
    static func make() -> any GroupBoardBackend {
        if DemoModeStore.isEnabled {
            return GroupBoardDemoBackend.shared
        }
        return GroupBoardRemoteBackend()
    }
}

@MainActor
final class GroupBoardRemoteBackend: GroupBoardBackend {
    private let client = APIClient.shared
    private static let timeout: TimeInterval = 20

    var isLive: Bool { true }

    func overview() async throws -> GroupOverview {
        try await request("group", method: "GET")
    }

    func posts(since cursor: Int?, groupID: Int?) async throws -> GroupPostsSnapshotDTO {
        var query: [URLQueryItem] = []
        if let cursor { query.append(URLQueryItem(name: "since", value: String(cursor))) }
        if let groupID { query.append(URLQueryItem(name: "groupId", value: String(groupID))) }
        return try await request("group/posts", method: "GET", queryItems: query.isEmpty ? nil : query)
    }

    func lessonHomework(day: String, pairNumber: String) async throws -> [GroupPostDTO] {
        struct Response: Decodable { let posts: [GroupPostDTO] }
        let response: Response = try await request(
            "group/posts/lesson", method: "GET",
            queryItems: [URLQueryItem(name: "date", value: day), URLQueryItem(name: "pairNumber", value: pairNumber)]
        )
        return response.posts
    }

    func create(_ body: GroupPostBody) async throws -> GroupPostDTO {
        try await request("group/posts", method: "POST", body: body)
    }

    func update(postID: Int, _ body: GroupPostBody) async throws -> GroupPostDTO {
        try await request("group/posts/\(postID)", method: "PATCH", body: body)
    }

    func delete(postID: Int) async throws {
        let _: GroupPostDTO = try await request("group/posts/\(postID)", method: "DELETE")
    }

    func resolve(postID: Int, _ body: GroupPostBody) async throws -> GroupPostDTO {
        try await request("group/posts/\(postID)/resolve", method: "POST", body: body)
    }

    func markRead(_ ids: [Int]) async throws {
        struct Body: Encodable { let ids: [Int] }
        struct Response: Decodable { let readIds: [Int] }
        let _: Response = try await request("group/posts/read", method: "POST", body: Body(ids: ids))
    }

    func restore(postID: Int) async throws -> GroupPostDTO {
        try await request("group/posts/\(postID)/restore", method: "POST")
    }

    func setSubgroup(_ value: Int?) async throws -> GroupOverview {
        struct Body: Encodable { let subgroup: Int }
        return try await request("group/subgroup", method: "PUT", body: Body(subgroup: value ?? 0))
    }

    func members() async throws -> [GroupMember] {
        struct Response: Decodable { let members: [GroupMember] }
        let response: Response = try await request("group/members", method: "GET")
        return response.members
    }

    func setAssistant(userID: String, isAssistant: Bool) async throws -> GroupOverview {
        let escaped = userID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? userID
        return try await request("group/staff/\(escaped)", method: isAssistant ? "PUT" : "DELETE")
    }

    func upload(data: Data, fileName: String, mimeType: String,
                progress: @escaping @Sendable (Double) -> Void) async throws -> TaskSharedAttachment {
        do {
            return try await client.performMultipartUpload(
                endpoint: "group/uploads",
                parameters: ["fileName": fileName],
                files: [MultipartFormFile(fieldName: "file", fileName: "upload", mimeType: mimeType, data: data)],
                successfulStatusCodes: [201],
                progress: progress
            )
        } catch {
            throw Self.boardError(for: error)
        }
    }

    private struct EmptyBody: Encodable {}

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
            throw Self.boardError(for: error)
        }
    }

    private struct RefusalDTO: Decodable {
        struct Detail: Decodable {
            let code: String
            let message: String
        }

        let detail: Detail
    }

    static func boardError(for error: Error) -> Error {
        if error.isCancellation { return CancellationError() }
        if error is URLError || error is DecodingError { return GroupBoardError.unavailable }
        guard let apiError = error as? APIClientError else { return error }
        switch apiError {
        case .missingSession, .sessionExpired:
            return GroupBoardError.signInRequired
        case .rateLimited, .unsupported:
            return GroupBoardError.unavailable
        case let .httpStatus(status, body):
            if let data = body?.data(using: .utf8),
               let refusal = try? JSONDecoder().decode(RefusalDTO.self, from: data) {
                if refusal.detail.code == "post_not_found" { return GroupBoardError.notFound }
                return GroupBoardError.refused(code: refusal.detail.code, message: refusal.detail.message)
            }
            switch status {
            case 401: return GroupBoardError.signInRequired
            case 404: return GroupBoardError.notFound
            case 413: return GroupBoardError.refused(code: "file_too_large", message: "Файл слишком большой — до 20 МБ.")
            case 400..<500 where status != 408 && status != 429:
                return GroupBoardError.refused(code: "http_\(status)", message: "Сервер отклонил изменение.")
            default: return GroupBoardError.unavailable
            }
        }
    }
}
