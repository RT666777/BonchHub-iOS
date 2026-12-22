import Foundation

struct CommentThreadLedger {
    private var stored: [ThreadComment] = []
    private var reactionIntents: [Int: ReactionIntent] = [:]
    private(set) var nextHistoryBeforeID: Int?
    private(set) var hasMoreHistory = false

    private struct ReactionIntent {
        var desired: String?
        var heldBroadcast: ReactionSummary?
    }

    var comments: [ThreadComment] {
        guard !reactionIntents.isEmpty else { return stored }
        return stored.map { comment in
            guard let serverID = comment.serverID, let intent = reactionIntents[serverID] else {
                return comment
            }
            var shown = comment
            shown.reactions = comment.reactions.showing(mine: intent.desired)
            return shown
        }
    }

    mutating func reset(to page: CommentThreadPage) {
        stored = Self.sorted(page.comments)
        nextHistoryBeforeID = page.nextBeforeID
        hasMoreHistory = page.hasMore
    }

    mutating func prependHistory(_ page: CommentThreadPage) {
        merge(page.comments)
        nextHistoryBeforeID = page.nextBeforeID
        hasMoreHistory = page.hasMore
    }

    func intersects(_ incoming: [ThreadComment]) -> Bool {
        guard !stored.isEmpty else { return false }
        let known = Set(stored.map(\.id))
        return incoming.contains { known.contains($0.id) }
    }

    mutating func merge(_ incoming: [ThreadComment]) {
        guard !incoming.isEmpty else { return }

        var byID = Dictionary(stored.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        for comment in incoming {
            byID[comment.id] = Self.reconcile(existing: byID[comment.id], incoming: comment)
        }
        stored = Self.sorted(Array(byID.values))
    }

    mutating func upsert(_ comment: ThreadComment) {
        merge([comment])
    }

    func containsConfirmed(id: String) -> Bool {
        stored.contains { $0.id == id && !$0.isPending }
    }

    mutating func markDeleted(serverID: Int) {
        guard let index = stored.firstIndex(where: { $0.serverID == serverID }) else { return }
        stored[index].isDeleted = true
        stored[index].photo = nil
        stored[index].reactions = .none
        reactionIntents[serverID] = nil
    }

    mutating func removeIfPending(id: String) {
        stored.removeAll { $0.id == id && $0.isPending }
    }

    mutating func beginReaction(serverID: Int, desired: String?) {
        reactionIntents[serverID, default: ReactionIntent(desired: desired)].desired = desired
    }

    func desiredReaction(serverID: Int) -> String?? {
        reactionIntents[serverID].map(\.desired)
    }

    @discardableResult
    mutating func applyReactionResponse(serverID: Int, reactions: ReactionSummary) -> Bool {
        apply(reactions, serverID: serverID)
        guard let intent = reactionIntents[serverID] else { return true }
        guard intent.desired == reactions.mine else { return false }

        reactionIntents[serverID] = nil
        if let held = intent.heldBroadcast {
            apply(held, serverID: serverID)
        }
        return true
    }

    mutating func abandonReaction(serverID: Int) {
        guard let intent = reactionIntents.removeValue(forKey: serverID) else { return }
        if let held = intent.heldBroadcast {
            apply(held, serverID: serverID)
        }
    }

    mutating func applyBroadcastReactions(serverID: Int, reactions: ReactionSummary) {
        if var intent = reactionIntents[serverID] {
            if (intent.heldBroadcast?.version ?? .min) < reactions.version {
                intent.heldBroadcast = reactions
                reactionIntents[serverID] = intent
            }
            return
        }
        apply(reactions, serverID: serverID)
    }

    private mutating func apply(_ reactions: ReactionSummary, serverID: Int) {
        guard let index = stored.firstIndex(where: { $0.serverID == serverID }),
              !stored[index].isDeleted else {
            return
        }
        stored[index].reactions = stored[index].reactions.merged(with: reactions)
    }

    private static func reconcile(existing: ThreadComment?, incoming: ThreadComment) -> ThreadComment {
        guard let existing else { return incoming }

        var merged = incoming
        merged.isMine = existing.isMine || incoming.isMine
        if !incoming.isDeleted {
            merged.reactions = existing.reactions.merged(with: incoming.reactions)
        }
        return merged
    }

    private static func sorted(_ comments: [ThreadComment]) -> [ThreadComment] {
        comments.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt < rhs.createdAt
            }
            return (lhs.serverID ?? .max) < (rhs.serverID ?? .max)
        }
    }
}

extension ReactionSummary {
    func merged(with incoming: ReactionSummary) -> ReactionSummary {
        guard incoming.version >= version else { return self }
        return ReactionSummary(
            counts: incoming.counts,
            mine: incoming.isMineKnown ? incoming.mine : mine,
            version: incoming.version,
            isMineKnown: incoming.isMineKnown || isMineKnown
        )
    }

    func showing(mine desired: String?) -> ReactionSummary {
        var result = self
        let previous = isMineKnown ? mine : nil
        guard previous != desired else {
            result.mine = desired
            result.isMineKnown = true
            return result
        }

        if let previous, let index = result.counts.firstIndex(where: { $0.emoji == previous }) {
            result.counts[index].count -= 1
        }
        if let desired {
            if let index = result.counts.firstIndex(where: { $0.emoji == desired }) {
                result.counts[index].count += 1
            } else {
                result.counts.append(ReactionCount(emoji: desired, count: 1))
            }
        }
        result.counts.removeAll { $0.count <= 0 }
        result.mine = desired
        result.isMineKnown = true
        return result
    }
}
