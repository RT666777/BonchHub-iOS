import Foundation

@MainActor
final class FeedDemoBackend: FeedBackend {
    static let shared = FeedDemoBackend()

    private var posts: [FeedPost]
    private var incoming: [FeedPost]
    private var followed: Set<String>
    private var hidden: Set<Int> = []
    private var muted: Set<String> = []
    private var uploaded: [Int: PostPhoto] = [:]
    private var nextID = 10_000

    private init() {
        posts = FeedMockData.posts()
        incoming = FeedMockData.incoming()
        followed = FeedMockData.followed
    }

    private var myID: String { FeedMockData.myUserID }

    var isLive: Bool { false }

    func page(scope: FeedScope, cursor: String?, refresh: FeedRefresh, limit: Int) async throws -> FeedPage {
        if refresh == .hard, cursor == nil, !incoming.isEmpty {
            var post = incoming.removeFirst()
            post = FeedPost(
                id: post.id, author: post.author, createdAt: .now, body: post.body, photos: post.photos,
                poll: post.poll, lesson: post.lesson, reactions: post.reactions, views: post.views,
                replies: post.replies, audience: post.audience, replyPolicy: post.replyPolicy
            )
            posts.insert(post, at: 0)
        }
        let visible = posts.filter { !hidden.contains($0.id) && !muted.contains($0.author.id) }
        let items: [FeedPost]
        switch scope {
        case .forYou:
            items = visible
        case .following:
            items = visible.filter { followed.contains($0.author.id) || $0.author.id == myID }
        }
        return FeedPage(
            items: Self.spacingPreviews(items.map(prepared)),
            nextCursor: nil,
            hasMore: false,
            session: nil,
            seenBoundaryPostID: nil,
            newCount: 0,
            throttled: false
        )
    }

    func posts(ids: [Int]) async throws -> [FeedPost] {
        posts.filter { ids.contains($0.id) }.map(prepared)
    }

    func post(id: Int) async throws -> FeedPost {
        guard let post = posts.first(where: { $0.id == id }) else { throw FeedError.notFound }
        return prepared(post)
    }

    func create(_ draft: FeedDraft) async throws -> FeedPost {
        let poll = draft.pollOptions.map { titles in
            FeedPoll(
                options: titles.enumerated().map { FeedPoll.Option(id: $0.offset, title: $0.element, votes: 0) },
                closesAt: Date.now.addingTimeInterval(Self.span(draft.pollDuration))
            )
        }
        let post = FeedPost(
            id: makeID(),
            author: FeedMockData.me(),
            createdAt: .now,
            editableUntil: Date.now.addingTimeInterval(86_400),
            body: draft.text,
            photos: draft.photos,
            poll: poll,
            lesson: draft.lesson,
            views: 1,
            audience: draft.audience,
            replyPolicy: draft.replyPolicy
        )
        posts.insert(post, at: 0)
        return prepared(post)
    }

    func update(postID: Int, text: String, media: [PostPhoto]) async throws -> FeedPost {
        var result: FeedPost?
        try update(postID) { post in
            let known = Dictionary(post.photos.map { ($0.mediaKey, $0) }, uniquingKeysWith: { lhs, _ in lhs })
            post.body = text
            post.photos = media.compactMap { item in
                known[item.mediaKey] ?? (item.video == nil ? uploaded[item.id] : item)
            }
            post.editedAt = .now
            result = post
        }
        guard let result else { throw FeedError.notFound }
        return prepared(result)
    }

    func delete(postID: Int) async throws {
        posts.removeAll { $0.id == postID }
    }

    func setReaction(postID: Int, emoji: String?) async throws -> ReactionSummary {
        var result = ReactionSummary.none
        try update(postID) { post in
            post.reactions = Self.setting(post.reactions, to: emoji)
            result = post.reactions
        }
        return result
    }

    func vote(postID: Int, optionID: Int?) async throws -> FeedPoll {
        var result: FeedPoll?
        try update(postID) { post in
            guard var poll = post.poll else { return }
            if let previous = poll.votedOptionID, let index = poll.options.firstIndex(where: { $0.id == previous }) {
                poll.options[index].votes -= 1
            }
            if let optionID, let index = poll.options.firstIndex(where: { $0.id == optionID }) {
                poll.options[index].votes += 1
            }
            poll.votedOptionID = optionID
            post.poll = poll
            result = poll
        }
        guard let result else { throw FeedError.notFound }
        return result
    }

    func replies(postID: Int, sort: FeedReplySort, offset: Int, limit: Int) async throws -> FeedRepliesPage {
        guard let post = posts.first(where: { $0.id == postID }) else { throw FeedError.notFound }
        let prepared = prepared(post)
        let ordered = switch sort {
        case .top: post.replies.sorted { Self.total($0) > Self.total($1) || (Self.total($0) == Self.total($1) && $0.id < $1.id) }
        case .recent: post.replies.sorted { $0.id > $1.id }
        }
        let page = Array(ordered.dropFirst(offset).prefix(limit))
        let end = offset + page.count
        return FeedRepliesPage(
            threads: page,
            replyCount: prepared.replyCount,
            capabilities: prepared.capabilities,
            nextOffset: end < ordered.count ? end : nil
        )
    }

    func createReply(postID: Int, to replyID: Int?, text: String, clientReplyID: String) async throws -> FeedReply {
        var reply = FeedReply(id: makeID(), author: FeedMockData.me(), body: text, createdAt: .now)
        try update(postID) { post in
            guard let replyID,
                  let index = post.replies.firstIndex(where: { $0.id == replyID || $0.children.contains { $0.id == replyID } }) else {
                post.replies.append(reply)
                return
            }
            let thread = post.replies[index]
            reply.rootID = thread.id
            if let target = thread.children.first(where: { $0.id == replyID }) {
                reply.replyTo = .init(replyID: target.id, author: target.author)
            }
            post.replies[index].children.append(reply)
        }
        return reply
    }

    func deleteReply(replyID: Int) async throws -> Int {
        guard let index = posts.firstIndex(where: { post in
            post.replies.contains { $0.id == replyID || $0.children.contains { $0.id == replyID } }
        }) else { return 0 }
        posts[index].replies.removeAll { $0.id == replyID }
        for thread in posts[index].replies.indices {
            posts[index].replies[thread].children.removeAll { $0.id == replyID }
        }
        return prepared(posts[index]).replyCount
    }

    func setReplyReaction(replyID: Int, emoji: String?) async throws -> ReactionSummary {
        for postIndex in posts.indices {
            for thread in posts[postIndex].replies.indices {
                if posts[postIndex].replies[thread].id == replyID {
                    posts[postIndex].replies[thread].reactions = Self.setting(posts[postIndex].replies[thread].reactions, to: emoji)
                    return posts[postIndex].replies[thread].reactions
                }
                for child in posts[postIndex].replies[thread].children.indices
                where posts[postIndex].replies[thread].children[child].id == replyID {
                    let current = posts[postIndex].replies[thread].children[child].reactions
                    posts[postIndex].replies[thread].children[child].reactions = Self.setting(current, to: emoji)
                    return posts[postIndex].replies[thread].children[child].reactions
                }
            }
        }
        throw FeedError.notFound
    }

    func setHidden(postID: Int, hidden isHidden: Bool) async throws {
        if isHidden { hidden.insert(postID) } else { hidden.remove(postID) }
    }

    func setMuted(authorID: String, muted isMuted: Bool) async throws {
        if isMuted { muted.insert(authorID) } else { muted.remove(authorID) }
    }

    func mutedAuthors() async throws -> [FeedAuthor] {
        var seen = Set<String>()
        return posts.map(\.author).filter { muted.contains($0.id) && seen.insert($0.id).inserted }
    }

    func wallPosts(beforeID: Int?, limit: Int) async throws -> FeedWallPage {
        guard !WallBackendFactory.make().isLive else {
            return FeedWallPage(items: [], nextBeforeID: nil, hasMore: false)
        }
        return WallDemoBackend.shared.feedPage(beforeID: beforeID, limit: limit, excluding: muted)
    }

    func setFollowing(userID: String, following: Bool) async throws -> Bool {
        if following { followed.insert(userID) } else { followed.remove(userID) }
        return following
    }

    func recordViews(batchID: String, items: [FeedViewRecord]) async throws {}

    func uploadPhoto(jpegData: Data, progress: @escaping @Sendable (Double) -> Void) async throws -> PostPhoto {
        guard let photo = DemoPostPhotos.store(jpegData, id: makeID()) else {
            throw PostPhotoAttachments.Failure.uploadFailed
        }
        uploaded[photo.id] = photo
        progress(1)
        return photo
    }

    private func prepared(_ post: FeedPost) -> FeedPost {
        var post = post
        post.replyCount = post.replies.reduce(0) { $0 + 1 + $1.children.count }
        let best = previewOptions(post).first
        post.topReply = best?.reply
        post.topReplyChildCount = best?.reply.children.count ?? 0
        post.topReplyReason = best?.reason
        let isMine = post.author.id == myID
        let follows = followed.contains(post.author.id)
        let canReply = isMine || post.replyPolicy == .everyone || (post.replyPolicy == .followers && follows)
        post.capabilities = FeedCapabilities(
            isMine: isMine,
            canReply: canReply,
            replyDenial: canReply ? nil : (post.replyPolicy == .nobody ? "Автор выключил ответы." : "Отвечать могут только подписчики автора."),
            canReact: true,
            canDelete: isMine,
            followsAuthor: follows
        )
        return post
    }

    private static func total(_ reply: FeedReply) -> Int {
        reply.reactions.counts.reduce(0) { $0 + $1.count }
    }

    private func previewOptions(_ post: FeedPost) -> [(reply: FeedReply, reason: FeedReplyPreviewReason)] {
        let postReactors = post.reactions.counts.reduce(0) { $0 + $1.count }
        let scored = post.replies.compactMap { reply -> (FeedReply, FeedReplyPreviewReason, Double)? in
            guard reply.author.id != myID, Self.isSubstantial(reply.body) else { return nil }
            let reactors = Self.total(reply)
            let discussants = Set(reply.children.map(\.author.id)).subtracting([reply.author.id]).count
            let answered = reply.children.contains { $0.author.id == post.author.id }
            let rate = Self.wilsonLower(reactors, max(post.views, reactors))
            let reason: FeedReplyPreviewReason
            if reply.author.id != post.author.id, answered, reply.body.contains("?") {
                reason = .answered
            } else if followed.contains(reply.author.id) {
                reason = .following
            } else if reply.author.id == post.author.id {
                reason = .author
            } else if reactors >= 3, Double(reactors) >= 0.25 * Double(postReactors), rate >= 0.1 || discussants >= 3 {
                reason = .popular
            } else {
                return nil
            }
            return (reply, reason, rate + 0.05 * Double(discussants))
        }
        let order: [FeedReplyPreviewReason] = [.friend, .answered, .following, .author, .popular]
        return scored
            .sorted { lhs, rhs in
                let (l, r) = (order.firstIndex(of: lhs.1) ?? 0, order.firstIndex(of: rhs.1) ?? 0)
                if l != r { return l < r }
                if lhs.2 != rhs.2 { return lhs.2 > rhs.2 }
                return lhs.0.id < rhs.0.id
            }
            .map { ($0.0, $0.1) }
    }

    private static func spacingPreviews(_ posts: [FeedPost]) -> [FeedPost] {
        var gap = 3
        return posts.map { post in
            var post = post
            if let reason = post.topReplyReason, reason != .friend, reason != .answered, reason != .following, gap < 3 {
                post.topReply = nil
                post.topReplyChildCount = 0
                post.topReplyReason = nil
            }
            gap = post.topReply == nil ? gap + 1 : 0
            return post
        }
    }

    private static func isSubstantial(_ body: String) -> Bool {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = text.split { !$0.isLetter && !$0.isNumber && $0 != "_" }
        guard !words.isEmpty else { return false }
        return text.contains("?") || words.count >= 2 || text.count >= 15
    }

    private static func wilsonLower(_ successes: Int, _ trials: Int, z: Double = 1.64) -> Double {
        guard trials > 0 else { return 0 }
        let n = Double(trials)
        let p = Double(min(successes, trials)) / n
        let z2 = z * z
        let center = p + z2 / (2 * n)
        let margin = z * ((p * (1 - p) / n + z2 / (4 * n * n))).squareRoot()
        return max(0, (center - margin) / (1 + z2 / n))
    }

    private static func setting(_ summary: ReactionSummary, to emoji: String?) -> ReactionSummary {
        summary.settingMine(emoji.map(ChatReactionCatalog.canonical))
    }

    private static func span(_ duration: FeedPollDuration) -> TimeInterval {
        switch duration {
        case .day: 86_400
        case .threeDays: 3 * 86_400
        case .week: 7 * 86_400
        }
    }

    private func update(_ postID: Int, _ change: (inout FeedPost) -> Void) throws {
        guard let index = posts.firstIndex(where: { $0.id == postID }) else { throw FeedError.notFound }
        change(&posts[index])
    }

    private func makeID() -> Int {
        nextID += 1
        return nextID
    }
}
