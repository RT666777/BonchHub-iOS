import Foundation

nonisolated struct SocialRelation: Decodable, Equatable, Hashable {
    enum Status: String, Decodable {
        case none, following, follower, friends
    }

    let status: Status
    let following: Bool
    let followedBy: Bool
    let isFriend: Bool
    let hasIncomingRequest: Bool
    let requestDismissed: Bool

    private enum CodingKeys: String, CodingKey {
        case status, following, followedBy, isFriend, hasIncomingRequest, requestDismissed
    }

    init(following: Bool, followedBy: Bool, requestDismissed: Bool = false) {
        self.following = following
        self.followedBy = followedBy
        self.requestDismissed = requestDismissed
        switch (following, followedBy) {
        case (true, true): status = .friends
        case (true, false): status = .following
        case (false, true): status = .follower
        case (false, false): status = .none
        }
        isFriend = status == .friends
        hasIncomingRequest = status == .follower && !requestDismissed
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        following = try container.decode(Bool.self, forKey: .following)
        followedBy = try container.decode(Bool.self, forKey: .followedBy)
        requestDismissed = try container.decodeIfPresent(Bool.self, forKey: .requestDismissed) ?? false
        let fallback = Self(following: following, followedBy: followedBy, requestDismissed: requestDismissed)
        let raw = try container.decodeIfPresent(String.self, forKey: .status)
        status = raw.flatMap(Status.init(rawValue:)) ?? fallback.status
        isFriend = try container.decodeIfPresent(Bool.self, forKey: .isFriend) ?? fallback.isFriend
        hasIncomingRequest = try container.decodeIfPresent(Bool.self, forKey: .hasIncomingRequest)
            ?? fallback.hasIncomingRequest
    }

    func toggledFollowing() -> SocialRelation {
        SocialRelation(following: !following, followedBy: followedBy, requestDismissed: requestDismissed)
    }
}

nonisolated struct SocialProfileSummary: Decodable, Equatable {
    struct Denial: Decodable, Equatable {
        let code: String
        let message: String
    }

    struct Counts: Decodable, Equatable {
        var friends: Int
        var followers: Int
        var following: Int
    }

    let userId: String
    var relation: SocialRelation
    let canFollow: Bool
    let followDenial: Denial?
    var counts: Counts

    func applying(_ newRelation: SocialRelation) -> SocialProfileSummary {
        var copy = self
        if relation.following != newRelation.following {
            let delta = newRelation.following ? 1 : -1
            if relation.followedBy {
                copy.counts.friends = max(0, counts.friends + delta)
            } else {
                copy.counts.followers = max(0, counts.followers + delta)
            }
        }
        copy.relation = newRelation
        return copy
    }
}

nonisolated struct SocialMe: Decodable, Equatable {
    var friends: Int
    var followers: Int
    var following: Int
    var incomingRequests: Int
    var unseenRequests: Int

    static let zero = SocialMe(friends: 0, followers: 0, following: 0, incomingRequests: 0, unseenRequests: 0)
}

nonisolated struct SocialPerson: Decodable, Equatable, Hashable, Identifiable {
    let userId: String
    let name: String
    let username: String?
    let avatarUrl: String?
    var since: Date? = nil
    var isSelf: Bool = false
    var relation: SocialRelation? = nil
    var isNew: Bool = false
    var group: String? = nil
    var mutualFriends: Int? = nil

    var id: String { userId }

    private enum CodingKeys: String, CodingKey {
        case userId, name, username, avatarUrl, since, isSelf, relation, isNew, group, mutualFriends
    }

    init(
        userId: String,
        name: String,
        username: String?,
        avatarUrl: String?,
        since: Date? = nil,
        isSelf: Bool = false,
        relation: SocialRelation? = nil,
        isNew: Bool = false,
        group: String? = nil,
        mutualFriends: Int? = nil
    ) {
        self.userId = userId
        self.name = name
        self.username = username
        self.avatarUrl = avatarUrl
        self.since = since
        self.isSelf = isSelf
        self.relation = relation
        self.isNew = isNew
        self.group = group
        self.mutualFriends = mutualFriends
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        userId = try container.decode(String.self, forKey: .userId)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Студент"
        username = try container.decodeIfPresent(String.self, forKey: .username)
        avatarUrl = try container.decodeIfPresent(String.self, forKey: .avatarUrl)
        since = try container.decodeIfPresent(String.self, forKey: .since).flatMap(ServerTimestamp.parse)
        isSelf = try container.decodeIfPresent(Bool.self, forKey: .isSelf) ?? false
        relation = try container.decodeIfPresent(SocialRelation.self, forKey: .relation)
        isNew = try container.decodeIfPresent(Bool.self, forKey: .isNew) ?? false
        group = try container.decodeIfPresent(String.self, forKey: .group)
        mutualFriends = try container.decodeIfPresent(Int.self, forKey: .mutualFriends)
    }

    var firstName: String {
        name.split(separator: " ").first.map(String.init) ?? name
    }
}

nonisolated struct SocialPeoplePage: Decodable, Equatable {
    let users: [SocialPerson]
    let nextOffset: Int?
    let hasMore: Bool?
}

nonisolated enum SocialListKind: String, CaseIterable, Hashable {
    case friends, followers, following
}

nonisolated enum SocialRequestDirection: String, Hashable {
    case incoming, outgoing
}

nonisolated enum SocialAction: Hashable {
    case follow
    case unfollow
    case dismissRequest
    case removeFollower
}

final class SocialService {
    static let shared = SocialService()

    nonisolated static let pageSize = 30

    private let client = APIClient.shared
    private var summaries: [String: SocialProfileSummary] = [:]

    func cachedSummary(userId: String) -> SocialProfileSummary? {
        summaries[userId]
    }

    func summary(userId: String) async throws -> SocialProfileSummary {
        if DemoModeStore.isEnabled {
            let summary = SocialDemoGraph.shared.summary(userId: userId)
            summaries[userId] = summary
            return summary
        }
        let summary: SocialProfileSummary = try await client.performRequest(
            endpoint: "social/users/\(Self.pathComponent(userId))",
            method: "GET",
            body: nil as EmptyBody?
        )
        summaries[userId] = summary
        return summary
    }

    func setFollowing(userId: String, following: Bool) async throws -> SocialRelation {
        try await perform(following ? .follow : .unfollow, userId: userId)
    }

    func perform(_ action: SocialAction, userId: String) async throws -> SocialRelation {
        let relation: SocialRelation
        if DemoModeStore.isEnabled {
            relation = SocialDemoGraph.shared.perform(action, userId: userId)
        } else {
            let (endpoint, method): (String, String)
            let id = Self.pathComponent(userId)
            switch action {
            case .follow: (endpoint, method) = ("social/follows/\(id)", "PUT")
            case .unfollow: (endpoint, method) = ("social/follows/\(id)", "DELETE")
            case .dismissRequest: (endpoint, method) = ("social/requests/\(id)/dismiss", "POST")
            case .removeFollower: (endpoint, method) = ("social/followers/\(id)", "DELETE")
            }
            let response: FollowResponse = try await client.performRequest(
                endpoint: endpoint,
                method: method,
                body: nil as EmptyBody?,
                requiresAuthenticatedSession: true
            )
            relation = response.relation
        }
        if let cached = summaries[userId] {
            summaries[userId] = cached.applying(relation)
        }
        return relation
    }

    func me() async throws -> SocialMe {
        if DemoModeStore.isEnabled { return SocialDemoGraph.shared.me() }
        return try await client.performRequest(
            endpoint: "social/me",
            method: "GET",
            body: nil as EmptyBody?,
            requiresAuthenticatedSession: true
        )
    }

    func markRequestsSeen() async throws -> SocialMe {
        if DemoModeStore.isEnabled { return SocialDemoGraph.shared.markRequestsSeen() }
        return try await client.performRequest(
            endpoint: "social/requests/seen",
            method: "POST",
            body: nil as EmptyBody?,
            requiresAuthenticatedSession: true
        )
    }

    func requests(_ direction: SocialRequestDirection, offset: Int, limit: Int = pageSize) async throws -> SocialPeoplePage {
        if DemoModeStore.isEnabled {
            return SocialDemoGraph.shared.requests(direction, offset: offset, limit: limit)
        }
        return try await client.performRequest(
            endpoint: "social/me/requests",
            method: "GET",
            body: nil as EmptyBody?,
            queryItems: [
                URLQueryItem(name: "direction", value: direction.rawValue),
                URLQueryItem(name: "offset", value: String(offset)),
                URLQueryItem(name: "limit", value: String(limit))
            ],
            requiresAuthenticatedSession: true
        )
    }

    func list(
        _ kind: SocialListKind,
        userId: String,
        offset: Int,
        limit: Int = pageSize
    ) async throws -> SocialPeoplePage {
        if DemoModeStore.isEnabled {
            return SocialDemoGraph.shared.list(kind, userId: userId, offset: offset, limit: limit)
        }
        return try await client.performRequest(
            endpoint: "social/users/\(Self.pathComponent(userId))/\(kind.rawValue)",
            method: "GET",
            body: nil as EmptyBody?,
            queryItems: [
                URLQueryItem(name: "offset", value: String(offset)),
                URLQueryItem(name: "limit", value: String(limit))
            ]
        )
    }

    func all(_ kind: SocialListKind, userId: String, cap: Int = 1000) async throws -> [SocialPerson] {
        var people: [SocialPerson] = []
        var seen: Set<String> = []
        var offset = 0
        while people.count < cap {
            let page: SocialPeoplePage
            do {
                page = try await list(kind, userId: userId, offset: offset, limit: 100)
            } catch where !people.isEmpty && !error.isCancellation {
                break
            }
            for person in page.users where seen.insert(person.userId).inserted {
                people.append(person)
            }
            guard page.hasMore == true, let next = page.nextOffset, next > offset, !page.users.isEmpty else { break }
            offset = next
        }
        return Array(people.prefix(cap))
    }

    func friends(userId: String, cap: Int = 1000) async throws -> [SocialPerson] {
        if DemoModeStore.isEnabled { return [] }
        return try await all(.friends, userId: userId, cap: cap)
    }

    func forget(userId: String) {
        summaries[userId] = nil
    }

    private nonisolated struct FollowResponse: Decodable {
        let relation: SocialRelation
    }

    private static func pathComponent(_ userId: String) -> String {
        userId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? userId
    }
}
