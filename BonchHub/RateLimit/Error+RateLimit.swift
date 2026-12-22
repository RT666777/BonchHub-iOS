import Foundation

extension Error {
    nonisolated var rateLimitNotice: RateLimitNotice? {
        guard case let .rateLimited(notice) = self as? APIClientError else { return nil }
        return notice
    }

    nonisolated var isShownAsRateLimitAlert: Bool {
        rateLimitNotice?.presentation == .alert
    }
}
