import Foundation

@MainActor
final class SocialDemoGraph {
    static let shared = SocialDemoGraph()

    private struct Edge: Hashable {
        let follower: String
        let followee: String
    }

    private var follows: [Edge: Date] = [:]
    private var dismissed: Set<Edge> = []
    private var seen: Set<Edge> = []

    private var myId: String { DemoModeStore.reviewUserId }

    private var people: [String: PublicUserResponse] {
        Dictionary(DemoDataFactory.publicUsers.map { ($0.userId, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private init() {
        seed()
    }

    private func seed() {
        let now = Date()
        var age: TimeInterval = 0
        func link(_ follower: String, _ followee: String) {
            age += 3 * 3600
            follows[Edge(follower: follower, followee: followee)] = now.addingTimeInterval(-age)
        }
        func friends(_ a: String, _ b: String) {
            link(a, b)
            link(b, a)
        }
        let myId = self.myId
        for id in ["demo-user-1", "demo-user-2", "demo-user-3", "demo-user-8", "demo-user-9"] {
            friends(myId, id)
        }
        follows[Edge(follower: "demo-user-6", followee: myId)] = now.addingTimeInterval(-20 * 60)
        follows[Edge(follower: "demo-user-7", followee: myId)] = now.addingTimeInterval(-2 * 3600)
        for id in ["demo-user-5", "demo-user-12"] {
            link(id, myId)
            dismissed.insert(Edge(follower: id, followee: myId))
            seen.insert(Edge(follower: id, followee: myId))
        }
        link(myId, "demo-user-4")
        follows[Edge(follower: myId, followee: "demo-user-11")] = now.addingTimeInterval(-3 * 86_400)
        friends("demo-user-1", "demo-user-2")
        friends("demo-user-1", "demo-user-8")
        friends("demo-user-1", "demo-user-6")
        friends("demo-user-1", "demo-user-4")
        friends("demo-user-2", "demo-user-9")
        friends("demo-user-2", "demo-user-6")
        friends("demo-user-3", "demo-user-8")
        friends("demo-user-4", "demo-user-11")
        friends("demo-user-6", "demo-user-7")
        friends("demo-user-6", "demo-user-9")
        friends("demo-user-7", "demo-user-10")
        friends("demo-user-8", "demo-user-9")
        link("demo-user-10", "demo-user-1")
        link("demo-user-12", "demo-user-1")
        link("demo-user-5", "demo-user-2")
        link("demo-user-1", "demo-user-11")
        link("demo-user-7", "demo-user-3")
    }

    private func isFollowing(_ follower: String, _ followee: String) -> Bool {
        follows[Edge(follower: follower, followee: followee)] != nil
    }

    private func relation(_ viewer: String, _ other: String) -> SocialRelation {
        SocialRelation(
            following: isFollowing(viewer, other),
            followedBy: isFollowing(other, viewer),
            requestDismissed: dismissed.contains(Edge(follower: other, followee: viewer))
        )
    }

    private func members(_ kind: SocialListKind, of userId: String) -> [(String, Date)] {
        let rows: [(String, Date)]
        switch kind {
        case .friends:
            rows = follows.compactMap { edge, date in
                edge.follower == userId && isFollowing(edge.followee, userId) ? (edge.followee, date) : nil
            }
        case .followers:
            rows = follows.compactMap { edge, date in
                edge.followee == userId && !isFollowing(userId, edge.follower) ? (edge.follower, date) : nil
            }
        case .following:
            rows = follows.compactMap { edge, date in
                edge.follower == userId && !isFollowing(edge.followee, userId) ? (edge.followee, date) : nil
            }
        }
        return rows.sorted { $0.1 > $1.1 }
    }

    private func person(_ id: String, since: Date) -> SocialPerson? {
        if id == myId {
            return SocialPerson(
                userId: id,
                name: DemoModeStore.profile()
                    .map { [$0.firstName, $0.lastName].compactMap { $0 }.joined(separator: " ") }
                    .flatMap { $0.isEmpty ? nil : $0 } ?? "Саша Невский",
                username: nil,
                avatarUrl: nil,
                since: since,
                isSelf: true
            )
        }
        guard let user = people[id] else { return nil }
        return SocialPerson(
            userId: id,
            name: user.displayName,
            username: user.username,
            avatarUrl: user.avatar_url,
            since: since,
            relation: relation(myId, id),
            group: user.status
        )
    }

    private func page(_ rows: [(String, Date)], offset: Int, limit: Int) -> SocialPeoplePage {
        let people = rows.compactMap { person($0.0, since: $0.1) }
        let start = min(max(0, offset), people.count)
        let end = min(people.count, start + max(1, limit))
        let hasMore = end < people.count
        return SocialPeoplePage(users: Array(people[start..<end]), nextOffset: hasMore ? end : nil, hasMore: hasMore)
    }

    private func counts(of userId: String) -> SocialProfileSummary.Counts {
        SocialProfileSummary.Counts(
            friends: members(.friends, of: userId).count,
            followers: members(.followers, of: userId).count,
            following: members(.following, of: userId).count
        )
    }

    private var incoming: [(String, Date)] {
        members(.followers, of: myId).filter { !dismissed.contains(Edge(follower: $0.0, followee: myId)) }
    }

    func me() -> SocialMe {
        let counts = counts(of: myId)
        let incoming = incoming
        return SocialMe(
            friends: counts.friends,
            followers: counts.followers,
            following: counts.following,
            incomingRequests: incoming.count,
            unseenRequests: incoming.filter { !seen.contains(Edge(follower: $0.0, followee: myId)) }.count
        )
    }

    func summary(userId: String) -> SocialProfileSummary {
        SocialProfileSummary(
            userId: userId,
            relation: relation(myId, userId),
            canFollow: userId != myId,
            followDenial: nil,
            counts: counts(of: userId)
        )
    }

    func list(_ kind: SocialListKind, userId: String, offset: Int, limit: Int) -> SocialPeoplePage {
        page(members(kind, of: userId), offset: offset, limit: limit)
    }

    func requests(_ direction: SocialRequestDirection, offset: Int, limit: Int) -> SocialPeoplePage {
        switch direction {
        case .incoming:
            var result = page(incoming, offset: offset, limit: limit)
            result = SocialPeoplePage(
                users: result.users.map { person in
                    var person = person
                    person.isNew = !seen.contains(Edge(follower: person.userId, followee: myId))
                    return person
                },
                nextOffset: result.nextOffset,
                hasMore: result.hasMore
            )
            return result
        case .outgoing:
            return page(members(.following, of: myId), offset: offset, limit: limit)
        }
    }

    func markRequestsSeen() -> SocialMe {
        for (id, _) in incoming {
            seen.insert(Edge(follower: id, followee: myId))
        }
        return me()
    }

    func perform(_ action: SocialAction, userId: String) -> SocialRelation {
        let mine = Edge(follower: myId, followee: userId)
        let theirs = Edge(follower: userId, followee: myId)
        switch action {
        case .follow:
            if follows[mine] == nil { follows[mine] = Date() }
            seen.insert(theirs)
        case .unfollow:
            follows[mine] = nil
        case .dismissRequest:
            if follows[theirs] != nil, follows[mine] == nil {
                dismissed.insert(theirs)
                seen.insert(theirs)
            }
        case .removeFollower:
            follows[theirs] = nil
            dismissed.remove(theirs)
            seen.remove(theirs)
        }
        return relation(myId, userId)
    }
}
