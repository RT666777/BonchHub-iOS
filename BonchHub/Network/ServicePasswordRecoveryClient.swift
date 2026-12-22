import Foundation

enum ServicePasswordRecoveryClient {
    enum RequestError: LocalizedError, Equatable {
        case offline
        case blockedByNetwork
        case unreachable
        case rejected(String?)
        case unrecognized
        case badStatus(Int)

        var errorDescription: String? {
            switch self {
            case .offline:
                return "Нет подключения к интернету."
            case .blockedByNetwork:
                return "Сервер вуза отклонил запрос — так бывает с включённым VPN. Выключите VPN и попробуйте ещё раз."
            case .unreachable:
                return "Сервер вуза не отвечает. Если включён VPN, выключите его и попробуйте ещё раз."
            case let .rejected(message):
                return message.map { "Вуз отказал: \($0)" } ?? "Вуз отказал в запросе пароля."
            case .unrecognized:
                return "Не удалось понять ответ вуза. Проверьте почту: письмо могло уйти."
            case let .badStatus(code):
                return "Сервер вуза ответил ошибкой \(code). Попробуйте позже."
            }
        }
    }

    private static let endpoint = URL(string: "https://acc.sut.ru/pubexecuter")!

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 30
        return URLSession(configuration: configuration)
    }()

    static func requestPassword(serviceLogin: String) async throws {
        if DemoModeStore.isEnabled {
            try await Task.sleep(for: .milliseconds(600))
            return
        }

        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "action", value: "SilentRecoveryPsw"),
            URLQueryItem(name: "module", value: "admin"),
            URLQueryItem(name: "contract", value: serviceLogin)
        ]
        let request = URLRequest(url: components.url!)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw map(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw RequestError.unrecognized
        }
        switch http.statusCode {
        case 200:
            break
        case 403:
            throw RequestError.blockedByNetwork
        default:
            throw RequestError.badStatus(http.statusCode)
        }

        let html = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .windowsCP1251)
            ?? ""
        switch ServicePasswordRecoveryPage.outcome(fromHTML: html) {
        case .sent:
            return
        case let .rejected(message):
            throw RequestError.rejected(message)
        case .unrecognized:
            throw RequestError.unrecognized
        }
    }

    private static func map(_ error: URLError) -> Error {
        switch error.code {
        case .cancelled:
            return CancellationError()
        case .notConnectedToInternet, .dataNotAllowed:
            return RequestError.offline
        default:
            return RequestError.unreachable
        }
    }
}
