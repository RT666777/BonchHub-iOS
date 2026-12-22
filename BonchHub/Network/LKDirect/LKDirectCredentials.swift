import CryptoKit
import Foundation

nonisolated enum LKDirectCredentials {
    struct Credentials: Sendable, Equatable {
        let userID: String
        let login: String
        let password: String

        var fingerprint: String {
            let digest = SHA256.hash(data: Data("\(login.lowercased())\u{0}\(password)".utf8))
            return digest.map { String(format: "%02x", $0) }.joined()
        }
    }

    private static let loginService = "lk.direct.login"
    private static let passwordService = "lk.direct.password"
    private static let midenService = "lk.direct.miden"
    private static let rejectedKeyPrefix = "lkDirect.rejectedFingerprint"

    static func load(userID: String) -> Credentials? {
        let id = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty,
              let login = KeychainHelper.standard.read(service: loginService, account: id), !login.isEmpty,
              let password = KeychainHelper.standard.read(service: passwordService, account: id), !password.isEmpty
        else { return nil }
        return Credentials(userID: id, login: login, password: password)
    }

    static func login(userID: String) -> String? {
        KeychainHelper.standard.read(service: loginService, account: userID)
    }

    @discardableResult
    static func save(_ credentials: Credentials) -> Bool {
        let savedLogin = KeychainHelper.standard.save(credentials.login, service: loginService, account: credentials.userID)
        let savedPassword = KeychainHelper.standard.save(credentials.password, service: passwordService, account: credentials.userID)
        if rejectedFingerprint(userID: credentials.userID) != credentials.fingerprint {
            UserDefaults.standard.removeObject(forKey: rejectedKey(credentials.userID))
        }
        clearSession(userID: credentials.userID)
        return savedLogin && savedPassword
    }

    static func clear(userID: String) {
        KeychainHelper.standard.delete(service: loginService, account: userID)
        KeychainHelper.standard.delete(service: passwordService, account: userID)
        clearSession(userID: userID)
        UserDefaults.standard.removeObject(forKey: rejectedKey(userID))
    }

    static func session(userID: String) -> String? {
        KeychainHelper.standard.read(service: midenService, account: userID)
    }

    static func saveSession(_ miden: String, userID: String) {
        KeychainHelper.standard.save(miden, service: midenService, account: userID)
    }

    static func clearSession(userID: String) {
        KeychainHelper.standard.delete(service: midenService, account: userID)
    }

    static func isRejected(_ credentials: Credentials) -> Bool {
        rejectedFingerprint(userID: credentials.userID) == credentials.fingerprint
    }

    static func markRejected(_ credentials: Credentials) {
        UserDefaults.standard.set(credentials.fingerprint, forKey: rejectedKey(credentials.userID))
    }

    private static func rejectedFingerprint(userID: String) -> String? {
        UserDefaults.standard.string(forKey: rejectedKey(userID))
    }

    private static func rejectedKey(_ userID: String) -> String {
        "\(rejectedKeyPrefix).\(userID)"
    }
}
