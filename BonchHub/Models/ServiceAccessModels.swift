import Foundation

nonisolated struct ServiceAccessResponse: Codable, Hashable {
    let wifiNetworks: [WifiNetwork]
    let serviceLogin: String?
    let updatedAt: String?
    let isCached: Bool

    enum CodingKeys: String, CodingKey {
        case wifiNetworks = "wifi_networks"
        case serviceLogin = "service_login"
        case updatedAt = "updated_at"
        case isCached = "is_cached"
    }

    var updatedDate: Date? {
        guard let updatedAt, !updatedAt.isEmpty else { return nil }

        let iso = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [
            [.withInternetDateTime, .withFractionalSeconds],
            [.withInternetDateTime]
        ] {
            iso.formatOptions = options
            if let date = iso.date(from: updatedAt) { return date }
        }

        let naive = DateFormatter()
        naive.locale = Locale(identifier: "en_US_POSIX")
        naive.timeZone = TimeZone(identifier: "Europe/Moscow")
        for format in ["yyyy-MM-dd'T'HH:mm:ss.SSSSSS", "yyyy-MM-dd'T'HH:mm:ss"] {
            naive.dateFormat = format
            if let date = naive.date(from: updatedAt) { return date }
        }
        return nil
    }
}

nonisolated struct WifiNetwork: Codable, Hashable, Identifiable {
    let ssid: String
    let label: String
    let password: String?
    let security: String?
    let eapMethods: [String]
    let webAuth: Bool
    let validateServerCertificate: Bool?

    enum CodingKeys: String, CodingKey {
        case ssid
        case label
        case password
        case security
        case eapMethods = "eap_methods"
        case webAuth = "web_auth"
        case validateServerCertificate = "validate_server_certificate"
    }

    var id: String { ssid }

    var authentication: WifiAuthentication {
        let isEnterprise = security?.localizedCaseInsensitiveContains("enterprise") == true
            || !eapMethods.isEmpty
        if isEnterprise {
            return .personalLogin(
                WifiEnterpriseSettings(
                    security: security,
                    outerMethod: eapMethods.first.map(Self.displayName(ofEAPMethod:)),
                    innerMethod: eapMethods.dropFirst().first.map(Self.displayName(ofEAPMethod:)),
                    validatesServerCertificate: validateServerCertificate
                )
            )
        }
        if let password, !password.isEmpty {
            return .sharedKey(password)
        }
        return .unrecognized
    }

    static func displayName(ofEAPMethod method: String) -> String {
        let trimmed = method.trimmingCharacters(in: .whitespaces)
        guard trimmed.uppercased().hasPrefix("EAP-") else { return trimmed }
        return String(trimmed.dropFirst(4))
    }
}

nonisolated enum WifiAuthentication: Hashable {
    case sharedKey(String)
    case personalLogin(WifiEnterpriseSettings)
    case unrecognized
}

nonisolated struct WifiEnterpriseSettings: Hashable {
    let security: String?
    let outerMethod: String?
    let innerMethod: String?
    let validatesServerCertificate: Bool?
}
