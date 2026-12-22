import Foundation

nonisolated struct IdentityLinkRequest: Decodable, Equatable {
    let client: String
    let clientTitle: String
    let scopeSummary: String
    let subjectLabel: String?
    let returnURL: String?
    let student: IdentityLinkStudent
    let isRelink: Bool

    enum CodingKeys: String, CodingKey {
        case client
        case clientTitle = "client_title"
        case scopeSummary = "scope_summary"
        case subjectLabel = "subject_label"
        case returnURL = "return_url"
        case student
        case isRelink = "is_relink"
    }
}

nonisolated struct IdentityLinkStudent: Decodable, Equatable {
    let firstName: String?
    let lastName: String?
    let groupName: String?

    enum CodingKeys: String, CodingKey {
        case firstName = "first_name"
        case lastName = "last_name"
        case groupName = "group_name"
    }

    var displayName: String {
        [lastName, firstName].compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

nonisolated enum IdentityLinkError: LocalizedError, Equatable {
    case cabinetNotLinked(String)
    case requestExpired(String)
    case alreadyLinked(String)
    case notSignedIn
    case refused(String)
    case unavailable

    var errorDescription: String? {
        switch self {
        case let .cabinetNotLinked(message),
             let .requestExpired(message),
             let .alreadyLinked(message),
             let .refused(message):
            return message
        case .notSignedIn:
            return "Войдите в аккаунт, чтобы подтвердить студенческий статус."
        case .unavailable:
            return "Не удалось связаться с сервером. Попробуйте ещё раз."
        }
    }
}

@MainActor
protocol IdentityLinkRequesting {
    func request(code: String) async throws -> IdentityLinkRequest
    func approve(code: String) async throws -> IdentityLinkRequest
    func decline(code: String) async
}

struct IdentityLinkService: IdentityLinkRequesting {
    private let client = APIClient.shared

    func request(code: String) async throws -> IdentityLinkRequest {
        try await perform {
            try await client.performRequest(
                endpoint: "identity/link/requests/\(encoded(code))",
                method: "GET",
                body: nil as EmptyBody?,
                requiresAuthenticatedSession: true
            )
        }
    }

    func approve(code: String) async throws -> IdentityLinkRequest {
        try await perform {
            try await client.performRequest(
                endpoint: "identity/link/requests/\(encoded(code))/approve",
                body: nil as EmptyBody?,
                requiresAuthenticatedSession: true
            )
        }
    }

    func decline(code: String) async {
        _ = try? await client.performRequestWithoutResponse(
            endpoint: "identity/link/requests/\(encoded(code))/decline",
            body: nil as EmptyBody?
        )
    }

    private func encoded(_ code: String) -> String {
        code.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? code
    }

    private func perform(
        _ call: () async throws -> IdentityLinkRequest
    ) async throws -> IdentityLinkRequest {
        do {
            return try await call()
        } catch {
            throw Self.mapped(error)
        }
    }

    static func mapped(_ error: Error) -> IdentityLinkError {
        if let error = error as? IdentityLinkError { return error }

        guard let apiError = error as? APIClientError else { return .unavailable }

        switch apiError {
        case .missingSession, .sessionExpired:
            return .notSignedIn
        case let .httpStatus(statusCode, body):
            let detail = ServerRefusal(body: body)
            switch detail.code {
            case "lk_not_linked":
                return .cabinetNotLinked(detail.message ?? "Сначала привяжите личный кабинет СПбГУТ в профиле.")
            case "request_not_found":
                return .requestExpired(detail.message ?? "Запрос устарел. Начните подтверждение заново.")
            case "request_used":
                return .requestExpired(detail.message ?? "Этот запрос уже обработан.")
            case "account_already_linked", "subject_already_linked":
                return .alreadyLinked(detail.message ?? "Эта привязка занята другим аккаунтом.")
            default:
                break
            }
            if statusCode >= 500 { return .unavailable }
            return .refused(detail.message ?? "Не удалось подтвердить. Попробуйте позже.")
        case let .rateLimited(notice):
            return .refused(notice.summary())
        case .unsupported:
            return .unavailable
        }
    }
}

private struct ServerRefusal {
    let code: String?
    let message: String?

    init(body: String?) {
        guard
            let data = body?.data(using: .utf8),
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let detail = root["detail"] as? [String: Any]
        else {
            self.code = nil
            self.message = nil
            return
        }
        self.code = detail["code"] as? String
        self.message = detail["message"] as? String
    }
}
