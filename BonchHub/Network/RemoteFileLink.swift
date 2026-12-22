import Foundation

nonisolated enum RemoteFileLink {
    private static let allowedCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~:/?#[]@!$&'()*+,;=%"
    )

    static func resolve(_ rawLink: String?) -> URL? {
        guard let rawLink else { return nil }

        let trimmed = rawLink
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "&amp;", with: "&")
        guard !trimmed.isEmpty else { return nil }

        if let absolute = makeURL(from: trimmed), absolute.scheme != nil {
            return absolute
        }

        guard let baseURL = URL(string: APIClient.shared.baseURL) else {
            return makeURL(from: trimmed)
        }

        let normalizedPath = trimmed.hasPrefix("/") ? trimmed : "/\(trimmed)"
        return makeURL(from: normalizedPath, relativeTo: baseURL)?.absoluteURL
    }

    private static func makeURL(from rawValue: String, relativeTo baseURL: URL? = nil) -> URL? {
        if let url = URL(string: rawValue, relativeTo: baseURL) {
            return url
        }

        guard let encoded = rawValue.addingPercentEncoding(withAllowedCharacters: allowedCharacters) else {
            return nil
        }

        return URL(string: encoded, relativeTo: baseURL)
    }
}

extension RemoteFileLink {
    static func isCabinetFile(_ url: URL) -> Bool {
        guard let host = url.host(percentEncoded: false)?.lowercased(), host == "lk.sut.ru" else { return false }
        let path = url.path(percentEncoded: false)
        return path.hasPrefix("/cabinet/ini/") && !(path as NSString).pathExtension.isEmpty
    }
}
