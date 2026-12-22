import Foundation

final class CredentialRequestDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct LKSignIn: Encodable {
    let login: String
    let password: String
    let device_label: String
    let platform = "ios"

    init(login: String, password: String, deviceLabel: String) {
        self.login = login.trimmingCharacters(in: .whitespacesAndNewlines)
        self.password = password
        self.device_label = String(deviceLabel.unicodeScalars.prefix(255))
    }

    static func label(displayName: String, model: String) -> String {
        let suffix = " · " + model
        return String(displayName.unicodeScalars.prefix(max(0, 255 - suffix.unicodeScalars.count))) + suffix
    }

    var isValid: Bool {
        (1...255).contains(login.unicodeScalars.count) && (1...1024).contains(password.unicodeScalars.count)
    }

    static func detailCode(_ data: Data?) -> String? {
        guard let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let detail = json["detail"] as? [String: Any] else { return nil }
        return detail["code"] as? String
    }

    static func unlinkMessage(status: Int, body: String?) -> String {
        let code = detailCode(body.map { Data($0.utf8) })
        if code == "last_sign_in_method" || (code == nil && status == 409) {
            return "Личный кабинет — единственный способ входа в аккаунт. Отвязать его нельзя."
        }
        return "Не удалось отвязать личный кабинет. Попробуйте позже."
    }

    enum Failure: LocalizedError {
        case input, invalid, configuration, unavailable, busy, malformed, conflict

        var errorDescription: String? {
            switch self {
            case .conflict: "Этот личный кабинет уже привязан к другому аккаунту."
            case .input: "Проверьте логин и пароль. Заполните оба поля. Логин — до 255 символов, пароль — до 1024."
            case .invalid: "Неверный логин или пароль"
            case .configuration: "Сервер отклонил эту сборку. Проверьте настройки подключения."
            case .unavailable: "Личный кабинет временно недоступен. Попробуйте позже."
            case .busy: "Слишком много попыток входа. Попробуйте позже."
            case .malformed: "Сервер не вернул данные для входа. Попробуйте ещё раз."
            }
        }
    }

    static func failure(status: Int, data: Data?) -> Failure {
        switch detailCode(data) {
        case "invalid_credentials": return .invalid
        case "lk_unavailable", "sign_in_unavailable": return .unavailable
        case "too_many_attempts": return .busy
        case "lk_already_linked": return .conflict
        default:
            switch status {
            case 401: return .invalid
            case 403, 422: return .configuration
            case 409: return .conflict
            case 429: return .busy
            default: return .unavailable
            }
        }
    }

    func send(request: URLRequest, using session: URLSession) async throws -> AuthSessionResponse {
        guard isValid else { throw Failure.input }
        var request = request
        request.httpBody = try JSONEncoder().encode(self)
        let (data, response) = try await session.data(for: request, delegate: CredentialRequestDelegate())
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Self.failure(status: status, data: data) }
        guard let result = try? JSONDecoder().decode(AuthSessionResponse.self, from: data),
              !result.user_id.isEmpty, !result.access_token.isEmpty,
              result.token_type.lowercased() == "bearer" else { throw Failure.malformed }
        return result
    }
}

extension APIClient {
    var loginOrigin: URL? {
        guard let url = URL(string: baseURL), url.scheme == "https", let host = url.host,
              !host.hasSuffix(".invalid"), url.user == nil, url.password == nil,
              url.path.isEmpty, url.query == nil, url.fragment == nil else { return nil }
        return url
    }

    func signInWithLK(_ credentials: LKSignIn) async throws -> AuthSessionResponse {
        guard credentials.isValid else { throw LKSignIn.Failure.input }
        guard let origin = loginOrigin else { throw LKSignIn.Failure.configuration }
        let request = prepareRequest(url: origin.appending(path: "auth/lk/login"), method: "POST",
                                     contentType: "application/json", attachAccessToken: false)
        return try await credentials.send(request: request, using: session)
    }
}
