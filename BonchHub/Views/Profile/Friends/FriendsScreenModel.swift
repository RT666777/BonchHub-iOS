import Combine
import Foundation
import SwiftUI

@MainActor
@Observable
final class FriendsScreenModel {
    enum Section: Hashable, CaseIterable {
        case friends
        case requests
        case followers
        case following
    }

    enum RequestOutcome {
        case accepted
        case keptAsFollower
    }

    enum Confirmation: Identifiable {
        case removeFriend(SocialPerson)
        case removeFollower(SocialPerson)

        var id: String {
            switch self {
            case let .removeFriend(person): return "friend-\(person.id)"
            case let .removeFollower(person): return "follower-\(person.id)"
            }
        }
    }

    let pager: FriendsPager<Section>
    let friends: SocialPeopleList
    let incoming: SocialPeopleList
    let outgoing: SocialPeopleList
    let followers: SocialPeopleList
    let following: SocialPeopleList

    private(set) var outcomes: [String: RequestOutcome] = [:]
    private(set) var busy: Set<String> = []
    var query = "" {
        didSet {
            if !trimmedQuery.isEmpty { [friends, incoming, outgoing, followers, following].forEach { $0.loadAll() } }
        }
    }
    var confirmation: Confirmation?
    var errorMessage: String?

    @ObservationIgnored private var cancellable: AnyCancellable?
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    @ObservationIgnored private var lastShown: Section?
    @ObservationIgnored private var didStart = false

    init(myId: String, initial: Section) {
        pager = FriendsPager(pages: Section.allCases, initial: initial)
        func list(_ kind: SocialListKind) -> SocialPeopleList {
            SocialPeopleList { offset, limit in
                try await SocialService.shared.list(kind, userId: myId, offset: offset, limit: limit)
            }
        }
        friends = list(.friends)
        followers = list(.followers)
        following = list(.following)
        incoming = SocialPeopleList { offset, limit in
            try await SocialService.shared.requests(.incoming, offset: offset, limit: limit)
        }
        outgoing = SocialPeopleList { offset, limit in
            try await SocialService.shared.requests(.outgoing, offset: offset, limit: limit)
        }
    }

    var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func visible(_ list: SocialPeopleList) -> [SocialPerson] {
        let query = trimmedQuery.lowercased()
        guard !query.isEmpty else { return list.people }
        let handle = query.hasPrefix("@") ? String(query.dropFirst()) : query
        return list.people.filter { person in
            person.name.lowercased().contains(query)
                || (person.username?.lowercased().contains(handle) ?? false)
        }
    }

    func start() {
        guard !didStart else { return }
        didStart = true
        cancellable = SocialStore.shared.changes
            .sink { [weak self] _ in self?.scheduleReload() }
        friends.reload()
        followers.reload()
        following.reload()
        outgoing.reload()
        let incomingLoad = incoming.reload()
        if pager.resting == .requests {
            lastShown = .requests
            Task {
                await incomingLoad.value
                SocialStore.shared.markRequestsSeen()
            }
        } else {
            lastShown = pager.resting
        }
    }

    func sectionShown(_ section: Section) {
        defer { lastShown = section }
        guard section == .requests, lastShown != .requests else { return }
        if !outcomes.isEmpty {
            outcomes = [:]
            incoming.retained = []
            incoming.reload()
        }
        SocialStore.shared.markRequestsSeen()
    }

    private func scheduleReload() {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self else { return }
            [self.friends, self.incoming, self.outgoing, self.followers, self.following].forEach { $0.reload() }
        }
    }

    func isBusy(_ person: SocialPerson) -> Bool {
        busy.contains(person.id)
    }

    func perform(_ action: SocialAction, on person: SocialPerson, in section: Section) {
        guard !busy.contains(person.id) else { return }
        var undo: [() -> Void] = []

        func takeOut(of list: SocialPeopleList) {
            guard let index = list.index(of: person.id), let original = list.people.first(where: { $0.id == person.id }) else {
                return
            }
            list.remove(person.id)
            undo.append { list.restore(original, at: index) }
        }

        switch (section, action) {
        case (.requests, .follow) where incoming.index(of: person.id) != nil,
             (.requests, .dismissRequest) where incoming.index(of: person.id) != nil:
            incoming.retained.insert(person.id)
            withAnimation(.smooth(duration: 0.25)) {
                outcomes[person.id] = action == .follow ? .accepted : .keptAsFollower
            }
            undo.append { [weak self] in
                withAnimation(.smooth(duration: 0.25)) { self?.outcomes[person.id] = nil }
                self?.incoming.retained.remove(person.id)
            }
        case (.friends, .unfollow):
            takeOut(of: friends)
        case (_, .unfollow):
            takeOut(of: outgoing)
            takeOut(of: following)
        case (.followers, .follow), (.followers, .removeFollower):
            takeOut(of: followers)
        default:
            break
        }

        busy.insert(person.id)
        HapticManager.shared.impact(.light)
        Task {
            defer { busy.remove(person.id) }
            do {
                let relation = try await SocialStore.shared.perform(action, userId: person.id)
                for list in [friends, incoming, outgoing, followers, following] {
                    list.update(person.id, relation: relation)
                }
            } catch {
                undo.reversed().forEach { $0() }
                guard !error.isCancellation, !error.isShownAsRateLimitAlert else { return }
                HapticManager.shared.notification(.error)
                errorMessage = Self.presentable(error)
            }
        }
    }

    static func presentable(_ error: Error) -> String {
        if case APIClientError.missingSession = error { return "Войдите, чтобы добавлять друзей." }
        if let apiError = error as? APIClientError, case let .httpStatus(_, body) = apiError,
           let data = body?.data(using: .utf8),
           let refusal = try? JSONDecoder().decode(SocialRefusal.self, from: data) {
            return refusal.detail.message
        }
        return error.localizedDescription
    }

    private struct SocialRefusal: Decodable {
        struct Detail: Decodable { let message: String }
        let detail: Detail
    }
}

