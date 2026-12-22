import Combine
import Foundation
import SwiftUI

@MainActor
final class ReviewSocialStore: ObservableObject {
    static let shared = ReviewSocialStore()

    @Published private(set) var countsByReviewID: [Int: Int] = [:]
    @Published private(set) var reactionsByReviewID: [Int: ReactionSummary] = [:]

    private var reactionBook = ReactionIntentBook()
    private var reactionRequestsInFlight: Set<Int> = []

    private var backend: any ReviewCommentsBackend { ReviewCommentsBackendFactory.make() }

    private var requestsInFlight: Set<[Int]> = []

    private init() {}

    func count(for reviewID: Int) -> Int? {
        countsByReviewID[reviewID]
    }

    func reactions(for reviewID: Int) -> ReactionSummary {
        reactionsByReviewID[reviewID] ?? .none
    }

    func areReactionsKnown(for reviewID: Int) -> Bool {
        reactionsByReviewID[reviewID] != nil
    }

    func load(teacherID: Int, reviewIDs: [Int]) async {
        let request = [teacherID] + reviewIDs
        guard !requestsInFlight.contains(request) else { return }
        requestsInFlight.insert(request)
        defer { requestsInFlight.remove(request) }

        guard let summaries = try? await backend.social(teacherID: teacherID, reviewIDs: reviewIDs) else { return }
        countsByReviewID.merge(summaries.mapValues(\.commentsCount)) { _, fresh in fresh }
        for (reviewID, summary) in summaries {
            reactionBook.apply(summary.reactions, id: reviewID)
        }
        publishReactions(for: Array(summaries.keys))
    }

    func apply(count: Int, reviewID: Int) {
        countsByReviewID[reviewID] = max(0, count)
    }

    func applyBroadcast(reactions: ReactionSummary, reviewID: Int) {
        reactionBook.apply(reactions, id: reviewID)
        publishReactions(for: [reviewID])
    }

    func toggleReaction(_ emoji: String, reviewID: Int) {
        guard APIClient.shared.authenticatedUserId != nil else { return }
        let canonical = ChatReactionCatalog.canonical(emoji)
        let current = reactionBook.mine(for: reviewID)
        reactionBook.begin(id: reviewID, desired: current == canonical ? nil : canonical)
        publishReactions(for: [reviewID])

        guard !reactionRequestsInFlight.contains(reviewID) else { return }
        reactionRequestsInFlight.insert(reviewID)
        Task { await self.syncReaction(reviewID: reviewID) }
    }

    func mine(for reviewID: Int) -> String? {
        reactionBook.mine(for: reviewID)
    }

    private func syncReaction(reviewID: Int) async {
        defer { reactionRequestsInFlight.remove(reviewID) }

        while let desired = reactionBook.desired(id: reviewID) {
            do {
                let reactions = try await backend.setReviewReaction(
                    reviewID: reviewID,
                    emoji: desired.map(ChatReactionCatalog.display(for:))
                )
                let isSettled = reactionBook.applyResponse(reactions, id: reviewID)
                publishReactions(for: [reviewID])
                if isSettled { return }
            } catch {
                reactionBook.abandon(id: reviewID)
                publishReactions(for: [reviewID])
                return
            }
        }
    }

    private func publishReactions(for reviewIDs: [Int]) {
        var updated = reactionsByReviewID
        for reviewID in reviewIDs {
            let fresh = reactionBook.reactions(for: reviewID)
            if let fresh, let shown = updated[reviewID],
               fresh.counts == shown.counts, fresh.mine == shown.mine {
                continue
            }
            updated[reviewID] = fresh
        }
        guard updated != reactionsByReviewID else { return }
        withAnimation(ReactionsBarView.swiftUILayoutAnimation) {
            reactionsByReviewID = updated
        }
    }
}
