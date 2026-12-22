import Foundation

struct NotificationFeedService {
    private let client = APIClient.shared

    func page(limit: Int = 30, beforeId: Int? = nil) async throws -> NotificationFeedPage {
        if DemoModeStore.isEnabled {
            return DemoDataFactory.notificationFeed(beforeId: beforeId)
        }

        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if let beforeId {
            query.append(URLQueryItem(name: "before_id", value: String(beforeId)))
        }

        return try await client.performRequest(
            endpoint: "me/notifications/feed",
            method: "GET",
            body: Optional<EmptyBody>.none,
            queryItems: query,
            requiresAuthenticatedSession: true
        )
    }

    @discardableResult
    func markRead(ids: [Int]) async throws -> Int {
        try await act(endpoint: "me/notifications/feed/read", body: .init(ids: ids, all: false))
    }

    @discardableResult
    func markAllRead() async throws -> Int {
        try await act(endpoint: "me/notifications/feed/read", body: .init(ids: [], all: true))
    }

    @discardableResult
    func dismiss(ids: [Int]) async throws -> Int {
        try await act(endpoint: "me/notifications/feed/dismiss", body: .init(ids: ids, all: false))
    }

    @discardableResult
    func clear() async throws -> Int {
        try await act(endpoint: "me/notifications/feed/dismiss", body: .init(ids: [], all: true))
    }

    private func act(endpoint: String, body: NotificationFeedActionRequest) async throws -> Int {
        if DemoModeStore.isEnabled { return 0 }

        let counters: NotificationFeedCounters = try await client.performRequest(
            endpoint: endpoint,
            body: body,
            requiresAuthenticatedSession: true
        )
        return counters.unreadCount
    }
}

private struct NotificationFeedActionRequest: Encodable {
    let ids: [Int]
    let all: Bool
}
