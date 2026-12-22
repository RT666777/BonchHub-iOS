import Combine
import Foundation

@MainActor
final class LKAccess: ObservableObject {
    static let shared = LKAccess()

    enum Kind {
        case read
        case idempotentAction
        case action
    }

    static let prefersPhoneKey = "lkDirect.prefersPhone"

    @Published var prefersPhone: Bool {
        didSet { UserDefaults.standard.set(prefersPhone, forKey: Self.prefersPhoneKey) }
    }

    @Published private(set) var hasCredentials = false
    @Published private(set) var credentialsRejected = false
    @Published private(set) var lastPhoneSuccess: Date?
    @Published private(set) var lastPhoneFailure: String?
    @Published private(set) var isServerDegraded = false

    private var serverDegradedUntil: Date?
    private var degradedResetTask: Task<Void, Never>?
    private var lastStalePhoneAttempt: [String: Date] = [:]

    private static let degradedWindow: TimeInterval = 5 * 60
    private static let staleRetryInterval: TimeInterval = 3 * 60

    private init() {
        prefersPhone = UserDefaults.standard.bool(forKey: Self.prefersPhoneKey)
        refreshCredentialsState()
    }

    private var currentUserID: String? {
        guard let id = APIClient.shared.authenticatedUserId?.trimmingCharacters(in: .whitespacesAndNewlines),
              !id.isEmpty else { return nil }
        return id
    }

    var credentials: LKDirectCredentials.Credentials? {
        guard !DemoModeStore.isEnabled, let id = currentUserID else { return nil }
        return LKDirectCredentials.load(userID: id)
    }

    var storedLogin: String? {
        currentUserID.flatMap(LKDirectCredentials.login(userID:))
    }

    func refreshCredentialsState() {
        let current = credentials
        hasCredentials = current != nil
        credentialsRejected = current.map(LKDirectCredentials.isRejected) ?? false
    }

    func rememberLinkedCredentials(userID: String, login: String, password: String) {
        let id = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !login.isEmpty, !password.isEmpty else { return }
        LKDirectCredentials.save(.init(userID: id, login: login, password: password))
        Task { await LKDirectCabinet.shared.forgetSession(userID: id) }
        refreshCredentialsState()
    }

    func verifyAndSave(login: String, password: String) async throws {
        guard let id = currentUserID else { throw APIClientError.missingSession }
        let candidate = LKDirectCredentials.Credentials(
            userID: id,
            login: login.trimmingCharacters(in: .whitespacesAndNewlines),
            password: password
        )
        try await LKDirectCabinet.shared.verify(candidate)
        LKDirectCredentials.save(candidate)
        lastPhoneSuccess = Date()
        lastPhoneFailure = nil
        refreshCredentialsState()
    }

    func forgetCredentials(userID: String? = nil) {
        guard let id = (userID ?? currentUserID)?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else {
            refreshCredentialsState()
            return
        }
        LKDirectCredentials.clear(userID: id)
        Task { await LKDirectCabinet.shared.forgetSession(userID: id) }
        lastPhoneSuccess = nil
        lastPhoneFailure = nil
        refreshCredentialsState()
    }

    func perform<T>(
        _ resource: String,
        kind: Kind = .read,
        server: () async throws -> T,
        phone: (LKDirectCredentials.Credentials) async throws -> T,
        isStale: (T) -> Bool = { _ in false }
    ) async throws -> T {
        guard let credentials, !credentialsRejected else {
            return try await server()
        }

        if prefersPhone || serverIsDegraded {
            do {
                return try await viaPhone(resource, credentials, phone)
            } catch {
                if error.isCancellation { throw error }
                let phoneError = error
                if kind == .action, !Self.phoneSurelyDidNotAct(phoneError) { throw phoneError }
                do {
                    return try await server()
                } catch {
                    if error.isCancellation { throw error }
                    throw prefersPhone ? phoneError : error
                }
            }
        }

        let value: T
        do {
            value = try await server()
        } catch {
            if error.isCancellation { throw error }
            guard Self.serverCouldNotReachCabinet(error, kind: kind) else { throw error }
            markServerDegraded()
            do {
                return try await viaPhone(resource, credentials, phone)
            } catch let phoneError {
                if phoneError.isCancellation { throw phoneError }
                throw error
            }
        }

        if kind == .read, isStale(value), shouldRefreshStale(resource) {
            lastStalePhoneAttempt[resource] = Date()
            if let fresh = try? await viaPhone(resource, credentials, phone) {
                return fresh
            }
        }
        return value
    }

    private func viaPhone<T>(
        _ resource: String,
        _ credentials: LKDirectCredentials.Credentials,
        _ phone: (LKDirectCredentials.Credentials) async throws -> T
    ) async throws -> T {
        do {
            let value = try await phone(credentials)
            lastPhoneSuccess = Date()
            lastPhoneFailure = nil
            print("ЛК с телефона: \(resource) — ок")
            return value
        } catch {
            if !error.isCancellation {
                lastPhoneFailure = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                print("ЛК с телефона: \(resource) — \(error)")
                if (error as? LKDirectError) == .credentialsRejected {
                    refreshCredentialsState()
                }
            }
            throw error
        }
    }

    private var serverIsDegraded: Bool {
        guard let until = serverDegradedUntil else { return false }
        return until > Date()
    }

    private func markServerDegraded() {
        serverDegradedUntil = Date().addingTimeInterval(Self.degradedWindow)
        isServerDegraded = true
        degradedResetTask?.cancel()
        degradedResetTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.degradedWindow))
            guard !Task.isCancelled else { return }
            self?.isServerDegraded = false
        }
    }

    nonisolated static func isStale(isCached: Bool?, updatedAt: String?, now: Date = Date()) -> Bool {
        guard isCached == true else { return false }
        guard let updated = parseServerDate(updatedAt) else { return true }
        return now.timeIntervalSince(updated) > staleAgeThreshold
    }

    nonisolated static let staleAgeThreshold: TimeInterval = 20 * 60

    nonisolated static func parseServerDate(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime, .withFractionalSeconds], [.withInternetDateTime]] {
            iso.formatOptions = options
            if let date = iso.date(from: value) { return date }
        }
        let naive = DateFormatter()
        naive.locale = Locale(identifier: "en_US_POSIX")
        naive.timeZone = TimeZone(identifier: "Europe/Moscow")
        for format in ["yyyy-MM-dd'T'HH:mm:ss.SSSSSS", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss"] {
            naive.dateFormat = format
            if let date = naive.date(from: value) { return date }
        }
        return nil
    }

    private func shouldRefreshStale(_ resource: String) -> Bool {
        guard let last = lastStalePhoneAttempt[resource] else { return true }
        return Date().timeIntervalSince(last) >= Self.staleRetryInterval
    }

    nonisolated static func phoneSurelyDidNotAct(_ error: Error) -> Bool {
        guard let error = error as? LKDirectError else { return false }
        switch error {
        case .noCredentials, .credentialsRejected, .offline, .blocked, .rejected:
            return true
        case .sessionExpired, .unreachable, .badStatus, .unexpectedPage:
            return false
        }
    }

    static func serverCouldNotReachCabinet(_ error: Error, kind: Kind) -> Bool {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .cancelled:
                return false
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .notConnectedToInternet,
                 .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
                 .appTransportSecurityRequiresSecureConnection:
                return true
            default:
                return kind != .action
            }
        }

        if let apiError = error as? APIClientError {
            switch apiError {
            case let .httpStatus(code, body):
                if code == 401 {
                    return body?.contains("ЛК") == true
                }
                if kind == .action { return [502, 503, 504].contains(code) }
                return code >= 500 || code == 408
            case .rateLimited:
                return true
            case .missingSession, .sessionExpired, .unsupported:
                return false
            }
        }

        if error is DecodingError { return kind == .read }
        return false
    }
}
