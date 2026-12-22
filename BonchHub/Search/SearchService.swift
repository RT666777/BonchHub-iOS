import Foundation

enum SearchService {
    static let maximumQueryLength = 200

    static func search(
        _ query: String,
        scope: SearchSectionID? = nil,
        limit: Int? = nil,
        cursor: String? = nil
    ) async throws -> SearchResponse {
        var items = [URLQueryItem(name: "q", value: String(query.prefix(maximumQueryLength)))]
        if let scope {
            items.append(URLQueryItem(name: "scope", value: scope.rawValue))
        }
        if let limit {
            items.append(URLQueryItem(name: "limit", value: String(limit)))
        }
        if let cursor {
            items.append(URLQueryItem(name: "cursor", value: cursor))
        }
        return try await APIClient.shared.performRequest(
            endpoint: "search",
            method: "GET",
            body: nil as EmptyBody?,
            queryItems: items,
            timeoutInterval: 15,
            requiresAuthenticatedSession: true
        )
    }
}

@MainActor
final class SearchHistoryStore {
    static let shared = SearchHistoryStore()

    private static let keyPrefix = "search.recents."
    private static let capacity = 8

    private let defaults = UserDefaults.standard

    func items(for userId: String) -> [SearchItem] {
        guard let data = defaults.data(forKey: Self.key(userId)),
              let items = try? JSONDecoder().decode(LossyArray<SearchItem>.self, from: data) else {
            return []
        }
        return items.elements
    }

    func record(_ item: SearchItem, for userId: String) {
        var items = items(for: userId)
        items.removeAll { $0.id == item.id }
        items.insert(item.forHistory, at: 0)
        save(Array(items.prefix(Self.capacity)), for: userId)
    }

    func remove(_ item: SearchItem, for userId: String) {
        save(items(for: userId).filter { $0.id != item.id }, for: userId)
    }

    func clear(for userId: String) {
        defaults.removeObject(forKey: Self.key(userId))
    }

    func reset() {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(Self.keyPrefix) {
            defaults.removeObject(forKey: key)
        }
    }

    private func save(_ items: [SearchItem], for userId: String) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        defaults.set(data, forKey: Self.key(userId))
    }

    private static func key(_ userId: String) -> String {
        keyPrefix + (userId.isEmpty ? "guest" : userId)
    }
}
