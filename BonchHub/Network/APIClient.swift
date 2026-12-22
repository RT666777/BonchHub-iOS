import CryptoKit
import Foundation
import Security

enum APIClientError: LocalizedError {
    case httpStatus(Int, body: String?)
    case rateLimited(RateLimitNotice)
    case missingSession
    case unsupported(String)
    case sessionExpired

    var errorDescription: String? {
        switch self {
        case let .httpStatus(statusCode, body):
            if let body, !body.isEmpty {
                let serverMessage = APIClient.presentableServerMessage(from: body) ?? body
                return "HTTP \(statusCode): \(serverMessage)"
            }
            if statusCode == 503 {
                return "Сервис временно перегружен. Попробуйте ещё раз."
            }
            return "HTTP \(statusCode)"
        case let .rateLimited(notice):
            return notice.summary()
        case .missingSession:
            return "Требуется вход в аккаунт."
        case let .unsupported(message):
            return message
        case .sessionExpired:
            return "Сессия истекла. Войдите заново."
        }
    }

    var statusCode: Int {
        switch self {
        case let .httpStatus(statusCode, _):
            return statusCode
        case .rateLimited:
            return 429
        case .missingSession, .sessionExpired:
            return 401
        case .unsupported:
            return 400
        }
    }

    var isTransient: Bool {
        switch self {
        case let .httpStatus(statusCode, _):
            return statusCode == 408 || statusCode == 429 || statusCode >= 500
        case .rateLimited:
            return true
        case .missingSession, .sessionExpired, .unsupported:
            return false
        }
    }
}

extension Notification.Name {
    static let apiClientSessionExpired = Notification.Name("APIClientSessionExpired")
}

private actor TokenRefreshCoordinator {
    private var inFlight: Task<AuthSessionResponse, Error>?

    func refresh(using operation: @escaping @Sendable () async throws -> AuthSessionResponse) async throws -> AuthSessionResponse {
        if let inFlight {
            return try await inFlight.value
        }

        let task = Task { try await operation() }
        inFlight = task
        defer { inFlight = nil }
        return try await task.value
    }
}

struct MultipartFormFile {
    let fieldName: String
    let fileName: String
    let mimeType: String
    let data: Data
}

class APIClient {
    nonisolated static let shared = APIClient()
    let baseURL = (Bundle.main.object(forInfoDictionaryKey: "ServiceURL") as? String).flatMap { $0.hasPrefix("https://") && $0.count > 8 ? $0 : nil } ?? "https://demo.invalid"
    var protectedHosts: Set<String> { [URL(string: baseURL)?.host ?? "demo.invalid"] }
    private let accessTokenService = "auth.access_token"
    private let accessTokenAccount = "current"
    private let refreshTokenService = "auth.refresh_token"
    private let refreshTokenAccount = "current"
    private let accessTokenExpiryDefaultsKey = "authAccessTokenExpiresAt"
    private let authenticatedUserDefaultsKey = "authenticatedUserId"
    private let sessionDelegate = PinnedSessionDelegate()
    private(set) var accessToken: String?
    private(set) var refreshToken: String?
    private(set) var authenticatedUserId: String?
    private(set) var accessTokenExpiresAt: Date?
    private let refreshCoordinator = TokenRefreshCoordinator()

    private let accessTokenRefreshLeeway: TimeInterval = 120
    lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.waitsForConnectivity = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 120
        return URLSession(configuration: configuration, delegate: sessionDelegate, delegateQueue: nil)
    }()
    
    var hasAuthenticatedSession: Bool {
        guard let accessToken, !accessToken.isEmpty,
              let authenticatedUserId, !authenticatedUserId.isEmpty else {
            return false
        }

        return true
    }

    nonisolated private init() {
        accessToken = KeychainHelper.standard.read(service: accessTokenService, account: accessTokenAccount)
        refreshToken = KeychainHelper.standard.read(service: refreshTokenService, account: refreshTokenAccount)
        authenticatedUserId = UserDefaults.standard.string(forKey: authenticatedUserDefaultsKey)

        let storedExpiry = UserDefaults.standard.double(forKey: accessTokenExpiryDefaultsKey)
        accessTokenExpiresAt = storedExpiry > 0 ? Date(timeIntervalSince1970: storedExpiry) : nil
    }

    func applyAuthSession(_ session: AuthSessionResponse) {
        accessToken = session.access_token
        authenticatedUserId = session.user_id
        KeychainHelper.standard.save(session.access_token, service: accessTokenService, account: accessTokenAccount)
        UserDefaults.standard.set(session.user_id, forKey: authenticatedUserDefaultsKey)

        if let newRefreshToken = session.refresh_token, !newRefreshToken.isEmpty {
            refreshToken = newRefreshToken
            KeychainHelper.standard.save(newRefreshToken, service: refreshTokenService, account: refreshTokenAccount)
        }

        if let expiresIn = session.expires_in, expiresIn > 0 {
            let expiry = Date().addingTimeInterval(TimeInterval(expiresIn))
            accessTokenExpiresAt = expiry
            UserDefaults.standard.set(expiry.timeIntervalSince1970, forKey: accessTokenExpiryDefaultsKey)
        } else {
            accessTokenExpiresAt = nil
            UserDefaults.standard.removeObject(forKey: accessTokenExpiryDefaultsKey)
        }
    }

    func clearRefreshToken() {
        refreshToken = nil
        accessTokenExpiresAt = nil
        KeychainHelper.standard.delete(service: refreshTokenService, account: refreshTokenAccount)
        UserDefaults.standard.removeObject(forKey: accessTokenExpiryDefaultsKey)
    }

    func clearAuthSession() {
        accessToken = nil
        refreshToken = nil
        authenticatedUserId = nil
        accessTokenExpiresAt = nil
        KeychainHelper.standard.delete(service: accessTokenService, account: accessTokenAccount)
        KeychainHelper.standard.delete(service: refreshTokenService, account: refreshTokenAccount)
        UserDefaults.standard.removeObject(forKey: authenticatedUserDefaultsKey)
        UserDefaults.standard.removeObject(forKey: accessTokenExpiryDefaultsKey)
    }

    private var accessTokenNeedsRefresh: Bool {
        guard let accessTokenExpiresAt else { return false }
        return Date().addingTimeInterval(accessTokenRefreshLeeway) >= accessTokenExpiresAt
    }

    func ensureFreshAccessToken() async {
        guard accessTokenNeedsRefresh, refreshToken != nil else { return }
        _ = try? await refreshSession()
    }

    @discardableResult
    func refreshSession() async throws -> AuthSessionResponse {
        guard refreshToken?.isEmpty == false else {
            throw APIClientError.sessionExpired
        }

        do {
            return try await refreshCoordinator.refresh { [weak self] in
                guard let self else { throw APIClientError.sessionExpired }

                guard let currentRefreshToken = await self.refreshToken,
                      !currentRefreshToken.isEmpty else {
                    throw APIClientError.sessionExpired
                }

                let session = try await self.performRefreshRequest(refreshToken: currentRefreshToken)
                await self.applyAuthSession(session)
                return session
            }
        } catch let error as APIClientError {
            if error.statusCode == 401 {
                clearAuthSession()
                NotificationCenter.default.post(name: .apiClientSessionExpired, object: nil)
                throw APIClientError.sessionExpired
            }
            throw error
        }
    }

    private func performRefreshRequest(refreshToken: String) async throws -> AuthSessionResponse {
        guard let url = URL(string: "\(baseURL)/auth/refresh") else {
            throw URLError(.badURL)
        }

        var request = prepareRequest(url: url, method: "POST", contentType: "application/json", attachAccessToken: false)
        request.httpBody = try JSONEncoder().encode(RefreshTokenRequest(refresh_token: refreshToken))

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        guard httpResponse.statusCode == 200 else {
            throw rejection(httpResponse, data: data, endpoint: "auth/refresh")
        }

        return try JSONDecoder().decode(AuthSessionResponse.self, from: data)
    }

    func resolvedCurrentUserId(fallback userId: String? = nil) throws -> String {
        if let userId, !userId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return userId
        }

        guard let authenticatedUserId, !authenticatedUserId.isEmpty else {
            throw APIClientError.missingSession
        }

        return authenticatedUserId
    }

    func prepareRequest(
        url: URL,
        method: String,
        contentType: String? = nil,
        timeoutInterval: TimeInterval? = nil,
        attachAccessToken: Bool = true
    ) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.networkServiceType = .responsiveData

        if let timeoutInterval {
            request.timeoutInterval = timeoutInterval
        }

        if let contentType {
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }

        if let origin = URL(string: baseURL), url.scheme == "https",
           url.host == origin.host, url.port == origin.port,
           let name = Bundle.main.object(forInfoDictionaryKey: "ServiceHeaderName") as? String,
           let value = Bundle.main.object(forInfoDictionaryKey: "ServiceHeaderValue") as? String,
           !name.isEmpty, !value.isEmpty {
            request.setValue(value, forHTTPHeaderField: name)
        }

        if attachAccessToken, let accessToken, !accessToken.isEmpty {
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }

        if isServiceURL(to: url) {
            request.setValue(UUID().uuidString, forHTTPHeaderField: "X-Request-ID")
        }

        return request
    }

    func isServiceURL(to url: URL) -> Bool {
        guard let host = url.host?.lowercased() else {
            return false
        }

        return isProtected(host: host) || isPrivateNetworkHost(host: host)
    }

    func isProtected(host: String) -> Bool {
        let normalizedHost = host.lowercased()
        return protectedHosts.contains(normalizedHost) || protectedHosts.contains { normalizedHost.hasSuffix(".\($0)") }
    }

    private func isPrivateNetworkHost(host: String) -> Bool {
        let normalizedHost = host.lowercased()

        if normalizedHost.hasPrefix("192.168.") || normalizedHost.hasPrefix("10.") {
            return true
        }

        let parts = normalizedHost.split(separator: ".")
        guard parts.count == 4,
              parts.allSatisfy({ Int($0) != nil }),
              Int(parts[0]) == 172,
              let secondOctet = Int(parts[1]) else {
            return false
        }

        return (16 ... 31).contains(secondOctet)
    }

    func rejection(_ response: HTTPURLResponse, data: Data, endpoint: String) -> APIClientError {
        if let notice = RateLimitNotice(response: response, body: data) {
            print("API rate limited (\(response.statusCode)) \(endpoint): \(notice.scope)")
            RateLimitAlertPresenter.shared.report(notice)
            return .rateLimited(notice)
        }

        let errorText = String(data: data, encoding: .utf8)
        print("API Error (\(response.statusCode)) \(endpoint)")
        return .httpStatus(response.statusCode, body: errorText)
    }

    fileprivate static func presentableServerMessage(from body: String) -> String? {
        guard let data = body.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        if let detail = json["detail"] as? String, !detail.isEmpty {
            return detail
        }

        if let detail = json["detail"] as? [String: Any],
           let message = detail["message"] as? String, !message.isEmpty {
            return message
        }

        if let message = json["message"] as? String, !message.isEmpty {
            return message
        }

        return nil
    }
    
    func performRequest<T: Decodable, B: Encodable>(
        endpoint: String,
        method: String = "POST",
        body: B? = nil,
        queryItems: [URLQueryItem]? = nil,
        timeoutInterval: TimeInterval = 60.0,
        successfulStatusCodes: Set<Int> = [200],
        requiresAuthenticatedSession: Bool = false,
        headers: [String: String] = [:]
    ) async throws -> T {
        let data = try await performDataRequest(
            endpoint: endpoint,
            method: method,
            body: body,
            queryItems: queryItems,
            timeoutInterval: timeoutInterval,
            successfulStatusCodes: successfulStatusCodes,
            requiresAuthenticatedSession: requiresAuthenticatedSession,
            headers: headers
        )
        return try JSONDecoder().decode(T.self, from: data)
    }

    func performDataRequest<B: Encodable>(
        endpoint: String,
        method: String = "POST",
        body: B? = nil,
        queryItems: [URLQueryItem]? = nil,
        timeoutInterval: TimeInterval = 60.0,
        successfulStatusCodes: Set<Int> = [200],
        requiresAuthenticatedSession: Bool = false,
        headers: [String: String] = [:]
    ) async throws -> Data {
        if requiresAuthenticatedSession && !hasAuthenticatedSession {
            throw APIClientError.missingSession
        }

        guard var urlComponents = URLComponents(string: "\(baseURL)/\(endpoint)") else {
            throw URLError(.badURL)
        }

        if let queryItems = queryItems {
            urlComponents.queryItems = queryItems
            urlComponents.percentEncodedQuery = urlComponents.percentEncodedQuery?
                .replacingOccurrences(of: "+", with: "%2B")
        }

        guard let url = urlComponents.url else {
            throw URLError(.badURL)
        }

        let encodedBody: Data?
        if let body = body, method.uppercased() != "GET" {
            encodedBody = try JSONEncoder().encode(body)
        } else {
            encodedBody = nil
        }

        await ensureFreshAccessToken()

        func send() async throws -> (Data, HTTPURLResponse) {
            var request = prepareRequest(
                url: url,
                method: method,
                contentType: "application/json",
                timeoutInterval: timeoutInterval
            )
            for (field, value) in headers {
                request.setValue(value, forHTTPHeaderField: field)
            }
            request.httpBody = encodedBody

            let (data, response) = try await session.data(for: request, delegate: endpoint == "link_lk_sut" ? CredentialRequestDelegate() : nil)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            return (data, httpResponse)
        }

        var (data, httpResponse) = try await send()

        if endpoint != "link_lk_sut", httpResponse.statusCode == 401, refreshToken != nil, accessToken != nil {
            do {
                try await refreshSession()
                (data, httpResponse) = try await send()
            } catch let error as APIClientError where error.statusCode == 401 {
                throw APIClientError.sessionExpired
            }
        }

        guard successfulStatusCodes.contains(httpResponse.statusCode) else {
            throw rejection(httpResponse, data: data, endpoint: endpoint)
        }

        return data
    }
    
    func performRequestWithoutResponse<B: Encodable>(endpoint: String, method: String = "POST", body: B? = nil, queryItems: [URLQueryItem]? = nil) async throws {
        guard var urlComponents = URLComponents(string: "\(baseURL)/\(endpoint)") else {
            throw URLError(.badURL)
        }
        
        if let queryItems = queryItems {
            urlComponents.queryItems = queryItems
        }
        
        guard let url = urlComponents.url else {
            throw URLError(.badURL)
        }
        
        let encodedBody: Data?
        if let body = body, method.uppercased() != "GET" {
            encodedBody = try JSONEncoder().encode(body)
        } else {
            encodedBody = nil
        }

        await ensureFreshAccessToken()

        func send() async throws -> (Data, HTTPURLResponse) {
            var request = prepareRequest(url: url, method: method, contentType: "application/json")
            request.httpBody = encodedBody

            let (data, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            return (data, httpResponse)
        }

        var (data, httpResponse) = try await send()

        if httpResponse.statusCode == 401, refreshToken != nil, accessToken != nil {
            do {
                try await refreshSession()
                (data, httpResponse) = try await send()
            } catch let error as APIClientError where error.statusCode == 401 {
                throw APIClientError.sessionExpired
            }
        }

        guard httpResponse.statusCode == 200 || httpResponse.statusCode == 202 else {
            throw rejection(httpResponse, data: data, endpoint: endpoint)
        }
    }
    
    func performMultipartUpload(endpoint: String, userId: String? = nil, fileData: Data, fileName: String = "avatar.jpg", mimeType: String = "image/jpeg") async throws -> Data {
        let resolvedUserId = try resolvedCurrentUserId(fallback: userId)
        return try await performMultipartDataRequest(
            endpoint: endpoint,
            parameters: ["user_id": resolvedUserId],
            files: [
                MultipartFormFile(
                    fieldName: "file",
                    fileName: fileName,
                    mimeType: mimeType,
                    data: fileData
                )
            ]
        )
    }
    
    func performRawRequest(endpoint: String, queryItems: [URLQueryItem]? = nil) async throws -> Data {
        guard var urlComponents = URLComponents(string: "\(baseURL)/\(endpoint)") else {
            throw URLError(.badURL)
        }
        
        if let queryItems = queryItems {
            urlComponents.queryItems = queryItems
        }
        
        guard let url = urlComponents.url else {
            throw URLError(.badURL)
        }
        
        await ensureFreshAccessToken()

        func send() async throws -> (Data, HTTPURLResponse) {
            let request = prepareRequest(url: url, method: "GET")
            let (data, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            return (data, httpResponse)
        }

        var (data, httpResponse) = try await send()

        if httpResponse.statusCode == 401, refreshToken != nil, accessToken != nil {
            _ = try? await refreshSession()
            (data, httpResponse) = try await send()
        }

        guard httpResponse.statusCode == 200 else {
            throw rejection(httpResponse, data: data, endpoint: endpoint)
        }

        return data
    }

    func performMultipartRequest<T: Decodable>(
        endpoint: String,
        parameters: [String: String],
        files: [MultipartFormFile] = []
    ) async throws -> T {
        let data = try await performMultipartDataRequest(
            endpoint: endpoint,
            parameters: parameters,
            files: files
        )
        return try JSONDecoder().decode(T.self, from: data)
    }

    func performMultipartRequest(endpoint: String, parameters: [String: Any], fileData: Data? = nil, fileName: String? = nil, mimeType: String? = nil) async throws {
        var stringParameters: [String: String] = [:]
        for (key, value) in parameters {
            stringParameters[key] = String(describing: value)
        }

        let files: [MultipartFormFile]
        if let fileData, let fileName, let mimeType {
            files = [
                MultipartFormFile(
                    fieldName: "file",
                    fileName: fileName,
                    mimeType: mimeType,
                    data: fileData
                )
            ]
        } else {
            files = []
        }

        _ = try await performMultipartDataRequest(
            endpoint: endpoint,
            parameters: stringParameters,
            files: files
        )
    }

    func performMultipartUpload<T: Decodable>(
        endpoint: String,
        parameters: [String: String] = [:],
        files: [MultipartFormFile],
        successfulStatusCodes: Set<Int> = [200],
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> T {
        let data = try await performMultipartDataRequest(
            endpoint: endpoint,
            parameters: parameters,
            files: files,
            successfulStatusCodes: successfulStatusCodes,
            progress: progress
        )
        return try JSONDecoder().decode(T.self, from: data)
    }

    func performRawBodyRequest(
        endpoint: String,
        method: String,
        queryItems: [URLQueryItem]? = nil,
        body: Data,
        contentType: String = "application/octet-stream",
        successfulStatusCodes: Set<Int> = [200],
        timeoutInterval: TimeInterval = 120,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> Data {
        guard var components = URLComponents(string: "\(baseURL)/\(endpoint)") else {
            throw URLError(.badURL)
        }
        components.queryItems = queryItems
        guard let url = components.url else { throw URLError(.badURL) }

        await ensureFreshAccessToken()

        func send() async throws -> (Data, HTTPURLResponse) {
            let request = prepareRequest(url: url, method: method, contentType: contentType, timeoutInterval: timeoutInterval)
            let (data, response): (Data, URLResponse)
            if let progress {
                (data, response) = try await session.upload(
                    for: request,
                    from: body,
                    delegate: UploadProgressDelegate(onProgress: progress)
                )
            } else {
                (data, response) = try await session.upload(for: request, from: body)
            }
            guard let httpResponse = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            return (data, httpResponse)
        }

        var (data, httpResponse) = try await send()
        if httpResponse.statusCode == 401, refreshToken != nil, accessToken != nil {
            do {
                try await refreshSession()
                (data, httpResponse) = try await send()
            } catch let error as APIClientError where error.statusCode == 401 {
                throw APIClientError.sessionExpired
            }
        }
        guard successfulStatusCodes.contains(httpResponse.statusCode) else {
            throw rejection(httpResponse, data: data, endpoint: endpoint)
        }
        return data
    }

    private func performMultipartDataRequest(
        endpoint: String,
        parameters: [String: String],
        files: [MultipartFormFile] = [],
        successfulStatusCodes: Set<Int> = [200],
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> Data {
        guard let url = URL(string: "\(baseURL)/\(endpoint)") else {
            throw URLError(.badURL)
        }

        let boundary = "Boundary-\(UUID().uuidString)"

        var body = Data()

        for (key, value) in parameters {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(key)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }

        for file in files {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(file.fieldName)\"; filename=\"\(file.fileName)\"\r\n".data(using: .utf8)!)
            body.append("Content-Type: \(file.mimeType)\r\n\r\n".data(using: .utf8)!)
            body.append(file.data)
            body.append("\r\n".data(using: .utf8)!)
        }

        body.append("--\(boundary)--\r\n".data(using: .utf8)!)

        await ensureFreshAccessToken()

        func send() async throws -> (Data, HTTPURLResponse) {
            var request = prepareRequest(
                url: url,
                method: "POST",
                contentType: "multipart/form-data; boundary=\(boundary)"
            )

            let (data, response): (Data, URLResponse)
            if let progress {
                (data, response) = try await session.upload(
                    for: request,
                    from: body,
                    delegate: UploadProgressDelegate(onProgress: progress)
                )
            } else {
                request.httpBody = body
                (data, response) = try await session.data(for: request)
            }
            guard let httpResponse = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            return (data, httpResponse)
        }

        var (data, httpResponse) = try await send()

        if httpResponse.statusCode == 401, refreshToken != nil, accessToken != nil {
            do {
                try await refreshSession()
                (data, httpResponse) = try await send()
            } catch let error as APIClientError where error.statusCode == 401 {
                throw APIClientError.sessionExpired
            }
        }

        guard successfulStatusCodes.contains(httpResponse.statusCode) else {
            throw rejection(httpResponse, data: data, endpoint: endpoint)
        }

        return data
    }
}

nonisolated private final class UploadProgressDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    private let onProgress: @Sendable (Double) -> Void

    init(onProgress: @escaping @Sendable (Double) -> Void) {
        self.onProgress = onProgress
    }

    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        guard totalBytesExpectedToSend > 0 else { return }
        onProgress(min(1, Double(totalBytesSent) / Double(totalBytesExpectedToSend)))
    }
}

enum UploadLimits {
    static let avatarBytes = 10 * 1024 * 1024
    static let roomPhotoBytes = 8 * 1024 * 1024
    static let emojiBytes = 1 * 1024 * 1024

    static let suggestionImageBytes = 2 * 1024 * 1024
    static let suggestionImageCount = 5
    static let suggestionVideoCount = 3

    static func describe(_ limitBytes: Int) -> String {
        "\(limitBytes / (1024 * 1024)) МБ"
    }
}

extension APIClient {
    func validateUploadSize(_ data: Data, limitBytes: Int, what: String) throws {
        guard data.count <= limitBytes else {
            throw APIClientError.unsupported(
                "\(what) слишком большой. Максимум \(UploadLimits.describe(limitBytes))."
            )
        }
    }
}

extension Data {
    var looksLikeSupportedImage: Bool {
        let prefix = [UInt8](self.prefix(12))
        guard prefix.count >= 12 else { return false }

        if prefix.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return true }
        if prefix.starts(with: [0xFF, 0xD8, 0xFF]) { return true }
        if prefix.starts(with: Array("GIF87a".utf8)) || prefix.starts(with: Array("GIF89a".utf8)) { return true }
        if prefix.starts(with: Array("RIFF".utf8)), Array(prefix[8..<12]) == Array("WEBP".utf8) { return true }
        if Array(prefix[4..<8]) == Array("ftyp".utf8) {
            let brand = String(bytes: prefix[8..<12], encoding: .ascii) ?? ""
            return ["heic", "heix", "hevc", "hevx", "heif", "heim", "heis", "mif1", "msf1"].contains(brand)
        }

        return false
    }
}

struct EmptyBody: Encodable {}

func emojiURL(for emojiId: String) -> String {
    "\(APIClient.shared.baseURL)/get_media?file_path=media/statuses/\(emojiId)"
}

private final class PinnedSessionDelegate: NSObject, URLSessionDelegate {
    private let isrgRootCertificateHashes = Set([
        "lrzsBiZJdvN0YHeazyjFp8/oo8Cq4RqP/O4FwL3fCMY=",
        "aXKbjhWobvwXelevtxcd/GSt0owvyozxUH40RTzLFHA=",
        "5Xt+bxUMQZEC6NXAVXKf+We50agpvwDOyJymBOv0qG8=",
        "4U/8rVsAJXMQBsqkOhIaItjpcA9Puc+FLwKnCKpdVmY="
    ])

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }

        let host = challenge.protectionSpace.host.lowercased()
        guard APIClient.shared.isProtected(host: host) else {
            completionHandler(.performDefaultHandling, nil)
            return
        }

        let sslPolicy = SecPolicyCreateSSL(true, host as CFString)
        SecTrustSetPolicies(trust, sslPolicy)

        var error: CFError?
        guard SecTrustEvaluateWithError(trust, &error) else {
            print("TLS evaluation failed for \(host): \(error?.localizedDescription ?? "unknown trust error")")
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }

        let certificateChain = (SecTrustCopyCertificateChain(trust) as? [SecCertificate]) ?? []
        let hasPinnedRoot = certificateChain.contains { certificate in
            let certificateData = SecCertificateCopyData(certificate) as Data
            let certificateHash = Data(SHA256.hash(data: certificateData)).base64EncodedString()
            return isrgRootCertificateHashes.contains(certificateHash)
        }

        guard hasPinnedRoot else {
            print("Root pinning failed for \(host)")
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }

        completionHandler(.useCredential, URLCredential(trust: trust))
    }
}
