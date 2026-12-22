import Combine
import SwiftUI

@MainActor
final class WallPostStore: ObservableObject {
    static let shared = WallPostStore()

    @Published private(set) var posts: [Int: WallPost] = [:]

    private var reactionBook = ReactionIntentBook()
    private var reactionRequestsInFlight: Set<Int> = []
    private var backend: any WallBackend { WallBackendFactory.make() }

    private init() {}

    func post(id: Int) -> WallPost? {
        posts[id]
    }

    func merge(_ incoming: [WallPost]) {
        guard !incoming.isEmpty else { return }
        var updated = posts
        for post in incoming {
            reactionBook.apply(post.reactions, id: post.id)
            var merged = post
            merged.reactions = reactionBook.reactions(for: post.id) ?? post.reactions
            updated[post.id] = merged
        }
        publish(updated)
    }

    func applyBroadcast(reactions: ReactionSummary, postID: Int) {
        reactionBook.apply(reactions, id: postID)
        refreshReactions(postID)
    }

    func applyCommentsCount(_ count: Int, postID: Int) {
        guard var post = posts[postID], post.commentsCount != count else { return }
        post.commentsCount = max(0, count)
        var updated = posts
        updated[postID] = post
        publish(updated)
    }

    func applyPinned(postID pinnedID: Int?, ownerUserID: String) {
        var updated = posts
        for (id, post) in posts where post.ownerUserID == ownerUserID {
            let isPinned = id == pinnedID
            if post.isPinned != isPinned {
                updated[id]?.isPinned = isPinned
            }
        }
        publish(updated)
    }

    func remove(postID: Int) {
        guard posts[postID] != nil else { return }
        var updated = posts
        updated[postID] = nil
        publish(updated)
    }

    func toggleReaction(_ emoji: String, postID: Int) {
        guard APIClient.shared.authenticatedUserId != nil || DemoModeStore.isEnabled else { return }
        let canonical = ChatReactionCatalog.canonical(emoji)
        let current = reactionBook.mine(for: postID)
        reactionBook.begin(id: postID, desired: current == canonical ? nil : canonical)
        refreshReactions(postID)

        guard !reactionRequestsInFlight.contains(postID) else { return }
        reactionRequestsInFlight.insert(postID)
        Task { await self.syncReaction(postID: postID) }
    }

    func mine(for postID: Int) -> String? {
        reactionBook.mine(for: postID)
    }

    private func syncReaction(postID: Int) async {
        defer { reactionRequestsInFlight.remove(postID) }

        while let desired = reactionBook.desired(id: postID) {
            do {
                let reactions = try await backend.setReaction(
                    postID: postID,
                    emoji: desired.map(ChatReactionCatalog.display(for:))
                )
                let isSettled = reactionBook.applyResponse(reactions, id: postID)
                refreshReactions(postID)
                if isSettled { return }
            } catch {
                reactionBook.abandon(id: postID)
                refreshReactions(postID)
                return
            }
        }
    }

    private func refreshReactions(_ postID: Int) {
        guard var post = posts[postID], let fresh = reactionBook.reactions(for: postID) else { return }
        guard fresh.counts != post.reactions.counts || fresh.mine != post.reactions.mine else {
            post.reactions = fresh
            posts[postID] = post
            return
        }
        post.reactions = fresh
        var updated = posts
        updated[postID] = post
        publish(updated)
    }

    private func publish(_ updated: [Int: WallPost]) {
        guard updated != posts else { return }
        withAnimation(ReactionsBarView.swiftUILayoutAnimation) {
            posts = updated
        }
    }
}
