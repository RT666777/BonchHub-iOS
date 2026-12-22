import Observation
import SwiftUI

@MainActor
@Observable
final class FeedStore {
    static let shared = FeedStore()

    static let minimumRefreshInterval: TimeInterval = 10
    static let pageSize = 20
    static let repliesPageSize = 30
    static let countersBatch = 50

    struct ScopeState {
        var postIDs: [Int] = []
        var cursor: String?
        var hasMore = false
        var session: String?
        var seenBoundaryPostID: Int?
        var isLoadingMore = false
        var didLoad = false
        var errorMessage: String?
    }

    struct WallsState {
        var postIDs: [Int] = []
        var nextBeforeID: Int?
        var isLoadingMore = false
        var didLoad = false
        var errorMessage: String?
    }

    struct RepliesState {
        let sort: FeedReplySort
        var order: [Int]
        var nextOffset: Int?
        var isLoadingMore = false
    }

    private(set) var postsByID: [Int: FeedPost] = [:]
    private(set) var scopes: [FeedScope: ScopeState] = [:]
    private(set) var replyStates: [Int: RepliesState] = [:]
    private(set) var gonePostIDs: Set<Int> = []
    private(set) var wallItems: [Int: FeedWallItem] = [:]
    private(set) var walls = WallsState()
    private(set) var me = FeedMockData.me()

    @ObservationIgnored private var viewerID: String?
    @ObservationIgnored private var nextFirstPage: [FeedScope: Date] = [:]
    @ObservationIgnored private var loadingFirstPage: Set<FeedScope> = []
    @ObservationIgnored private var nextWallsFirstPage: Date?
    @ObservationIgnored private var isLoadingWallsFirstPage = false
    @ObservationIgnored private var followOverrides: [String: Bool] = [:]
    @ObservationIgnored let impressions: FeedImpressionTracker

    @ObservationIgnored var composerDraft: FeedComposerDraft?

    @ObservationIgnored private var sendingReplies: [Int: Int] = [:]

    private var backend: any FeedBackend { FeedBackendFactory.make() }

    private init() {
        impressions = FeedImpressionTracker(backend: { FeedBackendFactory.make() })
        viewerID = APIClient.shared.authenticatedUserId
    }

    func refreshMe() async {
        let id = FeedMockData.myUserID
        if me.id != id { me = FeedMockData.me() }
        guard let profile = await PublicProfileCache.shared.get(id), FeedMockData.myUserID == id else { return }
        me = FeedMockData.me(profile: profile)
    }

    private func resetIfViewerChanged() {
        let current = APIClient.shared.authenticatedUserId
        guard current != viewerID else { return }
        viewerID = current
        postsByID = [:]
        scopes = [:]
        replyStates = [:]
        gonePostIDs = []
        wallItems = [:]
        walls = WallsState()
        nextFirstPage = [:]
        nextWallsFirstPage = nil
        followOverrides = [:]
        composerDraft = nil
        me = FeedMockData.me()
    }

    func state(_ scope: FeedScope) -> ScopeState {
        scopes[scope] ?? ScopeState()
    }

    func posts(in scope: FeedScope) -> [FeedPost] {
        state(scope).postIDs.compactMap { postsByID[$0] }
    }

    func post(_ id: Int) -> FeedPost? {
        postsByID[id]
    }

    func isMine(_ author: FeedAuthor) -> Bool {
        author.id == FeedMockData.myUserID
    }

    func isGone(_ postID: Int) -> Bool {
        gonePostIDs.contains(postID)
    }

    func isFollowing(_ author: FeedAuthor) -> Bool {
        if let override = followOverrides[author.id] { return override }
        return postsByID.values.first { $0.author.id == author.id }?.capabilities.followsAuthor ?? false
    }

    func refresh(_ scope: FeedScope, mode: FeedRefresh) async {
        resetIfViewerChanged()
        guard beginFirstPageRequest(scope) else { return }
        defer { loadingFirstPage.remove(scope) }
        do {
            let page = try await backend.page(scope: scope, cursor: nil, refresh: mode, limit: Self.pageSize)
            noteThrottle(of: page, scope: scope)
            let shown = Set(state(scope).postIDs)
            applyFirstPage(page, scope: scope, mode: mode)
            let fresh = Set(page.items.map(\.id))
            await refreshCounters(state(scope).postIDs.filter { shown.contains($0) && !fresh.contains($0) })
        } catch is CancellationError {
            nextFirstPage[scope] = nil
        } catch {
            update(scope) { $0.errorMessage = error.localizedDescription }
        }
    }

    func pullRefresh(_ scope: FeedScope, whenReady: () async -> Void) async -> Bool {
        resetIfViewerChanged()
        guard beginFirstPageRequest(scope) else {
            await whenReady()
            return false
        }
        defer { loadingFirstPage.remove(scope) }
        do {
            let page = try await backend.page(scope: scope, cursor: nil, refresh: .hard, limit: Self.pageSize)
            noteThrottle(of: page, scope: scope)
            let shown = Set(state(scope).postIDs)
            let fresh = Set(page.items.map(\.id))
            let next = Self.applying(page, to: state(scope), mode: .hard)
            let counterIDs = Array(next.postIDs.filter { shown.contains($0) && !fresh.contains($0) }.prefix(Self.countersBatch))
            var counters: [FeedPost]?
            if !counterIDs.isEmpty {
                counters = try? await backend.posts(ids: counterIDs)
            }

            await whenReady()

            let orderBefore = state(scope).postIDs
            applyFirstPage(page, scope: scope, mode: .hard)
            if let counters {
                applyCounters(counters, requested: counterIDs)
            }
            return state(scope).postIDs != orderBefore
        } catch is CancellationError {
            nextFirstPage[scope] = nil
            return false
        } catch {
            await whenReady()
            update(scope) { $0.errorMessage = error.localizedDescription }
            return false
        }
    }

    private func beginFirstPageRequest(_ scope: FeedScope) -> Bool {
        if let next = nextFirstPage[scope], Date.now < next {
            return false
        }
        nextFirstPage[scope] = Date.now.addingTimeInterval(Self.minimumRefreshInterval)
        loadingFirstPage.insert(scope)
        return true
    }

    private func noteThrottle(of page: FeedPage, scope: FeedScope) {
        if page.throttled, page.refreshAfterSeconds > 0 {
            nextFirstPage[scope] = Date.now.addingTimeInterval(TimeInterval(page.refreshAfterSeconds))
        }
    }

    private func refreshCounters(_ ids: [Int]) async {
        let ids = Array(ids.prefix(Self.countersBatch))
        guard !ids.isEmpty, let fresh = try? await backend.posts(ids: ids) else { return }
        applyCounters(fresh, requested: ids)
    }

    private func applyCounters(_ fresh: [FeedPost], requested ids: [Int]) {
        upsert(fresh)
        let alive = Set(fresh.map(\.id))
        let missing = Set(ids).subtracting(alive)
        guard !missing.isEmpty else { return }
        withAnimation(.smooth) { removeEverywhere { missing.contains($0.id) } }
    }

    func loadMoreIfNeeded(_ scope: FeedScope, after postID: Int) async {
        let current = state(scope)
        guard current.hasMore, !current.isLoadingMore, !loadingFirstPage.contains(scope), let cursor = current.cursor,
              let index = current.postIDs.firstIndex(of: postID), index >= current.postIDs.count - 5 else {
            return
        }
        update(scope) { $0.isLoadingMore = true }
        defer { update(scope) { $0.isLoadingMore = false } }
        do {
            let page = try await backend.page(scope: scope, cursor: cursor, refresh: .soft, limit: Self.pageSize)
            upsert(page.items, takesReplyPreview: true)
            update(scope) { state in
                let known = Set(state.postIDs)
                state.postIDs += page.items.map(\.id).filter { !known.contains($0) }
                state.cursor = page.nextCursor
                state.hasMore = page.hasMore
            }
        } catch FeedError.sessionExpired {
            nextFirstPage[scope] = nil
            await refresh(scope, mode: .hard)
        } catch {
        }
    }

    func wallItem(_ postID: Int) -> FeedWallItem? {
        wallItems[postID]
    }

    func refreshWalls(mode: FeedRefresh) async {
        resetIfViewerChanged()
        guard beginWallsFirstPageRequest() else { return }
        defer { isLoadingWallsFirstPage = false }
        do {
            let page = try await backend.wallPosts(beforeID: nil, limit: Self.pageSize)
            applyFirstWallPage(page, replacing: mode == .hard)
        } catch is CancellationError {
            nextWallsFirstPage = nil
        } catch {
            walls.errorMessage = error.localizedDescription
        }
    }

    func pullRefreshWalls(whenReady: () async -> Void) async -> Bool {
        resetIfViewerChanged()
        guard beginWallsFirstPageRequest() else {
            await whenReady()
            return false
        }
        defer { isLoadingWallsFirstPage = false }
        do {
            let page = try await backend.wallPosts(beforeID: nil, limit: Self.pageSize)
            await whenReady()
            let orderBefore = walls.postIDs
            applyFirstWallPage(page, replacing: true)
            return walls.postIDs != orderBefore
        } catch is CancellationError {
            nextWallsFirstPage = nil
            return false
        } catch {
            await whenReady()
            walls.errorMessage = error.localizedDescription
            return false
        }
    }

    private func beginWallsFirstPageRequest() -> Bool {
        if isLoadingWallsFirstPage { return false }
        if let next = nextWallsFirstPage, Date.now < next { return false }
        nextWallsFirstPage = Date.now.addingTimeInterval(Self.minimumRefreshInterval)
        isLoadingWallsFirstPage = true
        return true
    }

    private func applyFirstWallPage(_ page: FeedWallPage, replacing: Bool) {
        apply(page)
        let pageIDs = page.items.map(\.post.id)
        let fresh = Set(pageIDs)
        let overlaps = walls.postIDs.contains { fresh.contains($0) }
        if replacing || walls.postIDs.isEmpty || !overlaps && page.hasMore {
            walls.postIDs = pageIDs
            walls.nextBeforeID = page.nextBeforeID
        } else {
            walls.postIDs = pageIDs + walls.postIDs.filter { !fresh.contains($0) }
        }
        walls.didLoad = true
        walls.errorMessage = nil
    }

    func loadMoreWallsIfNeeded(after postID: Int) async {
        guard !walls.isLoadingMore, !isLoadingWallsFirstPage, let beforeID = walls.nextBeforeID,
              let index = walls.postIDs.firstIndex(of: postID), index >= walls.postIDs.count - 5 else {
            return
        }
        walls.isLoadingMore = true
        defer { walls.isLoadingMore = false }
        guard let page = try? await backend.wallPosts(beforeID: beforeID, limit: Self.pageSize) else { return }
        apply(page)
        let known = Set(walls.postIDs)
        walls.postIDs += page.items.map(\.post.id).filter { !known.contains($0) }
        walls.nextBeforeID = page.nextBeforeID
    }

    private func apply(_ page: FeedWallPage) {
        WallPostStore.shared.merge(page.items.map(\.post))
        for item in page.items {
            wallItems[item.post.id] = item
        }
    }

    private func applyFirstPage(_ page: FeedPage, scope: FeedScope, mode: FeedRefresh) {
        upsert(page.items, takesReplyPreview: true)
        update(scope) { $0 = Self.applying(page, to: $0, mode: mode) }
    }

    private static func applying(_ page: FeedPage, to current: ScopeState, mode: FeedRefresh) -> ScopeState {
        var state = current
        let pageIDs = page.items.map(\.id)
        let sameSession = page.session != nil && page.session == state.session
        let isChronological = page.session == nil
        if state.postIDs.isEmpty || mode == .hard && !sameSession {
            state.postIDs = pageIDs
            state.cursor = page.nextCursor
            state.hasMore = page.hasMore
        } else if sameSession || isChronological {
            let fresh = Set(pageIDs)
            state.postIDs = pageIDs + state.postIDs.filter { !fresh.contains($0) }
            if sameSession, let cursor = state.cursor {
                state.cursor = shifted(cursor, by: page.newCount)
            }
        } else {
            state.postIDs = pageIDs
            state.cursor = page.nextCursor
            state.hasMore = page.hasMore
        }
        state.session = page.session
        state.seenBoundaryPostID = page.seenBoundaryPostID
        state.didLoad = true
        state.errorMessage = nil
        return state
    }

    private static func shifted(_ cursor: String, by count: Int) -> String {
        let parts = cursor.split(separator: ":", maxSplits: 1)
        guard count > 0, parts.count == 2, let offset = Int(parts[1]) else { return cursor }
        return "\(parts[0]):\(offset + count)"
    }

    private func upsert(_ posts: [FeedPost], takesReplyPreview: Bool = false) {
        for var post in posts {
            if let existing = postsByID[post.id], post.replies.isEmpty {
                post.replies = existing.replies
            }
            if !takesReplyPreview, let existing = postsByID[post.id], post.topReply?.id != existing.topReply?.id {
                post.topReply = existing.topReply
                post.topReplyChildCount = existing.topReplyChildCount
                post.topReplyReason = existing.topReplyReason
            }
            if let override = followOverrides[post.author.id] {
                post.capabilities.followsAuthor = override
            }
            postsByID[post.id] = post
        }
    }

    private func update(_ scope: FeedScope, _ change: (inout ScopeState) -> Void) {
        var current = scopes[scope] ?? ScopeState()
        change(&current)
        scopes[scope] = current
    }

    private func removeEverywhere(_ shouldRemove: (FeedPost) -> Bool) {
        let doomed = Set(postsByID.values.filter(shouldRemove).map(\.id))
        guard !doomed.isEmpty else { return }
        for scope in FeedScope.allCases where scopes[scope] != nil {
            update(scope) { $0.postIDs.removeAll { doomed.contains($0) } }
        }
    }

    func loadPost(_ id: Int) async throws {
        resetIfViewerChanged()
        do {
            let post = try await backend.post(id: id)
            gonePostIDs.remove(id)
            upsert([post])
        } catch FeedError.notFound {
            markGone(id)
            throw FeedError.notFound
        }
    }

    func replyState(_ postID: Int) -> RepliesState? {
        replyStates[postID]
    }

    func loadReplies(postID: Int, sort: FeedReplySort) async throws {
        let page: FeedRepliesPage
        do {
            page = try await backend.replies(postID: postID, sort: sort, offset: 0, limit: Self.repliesPageSize)
        } catch FeedError.notFound {
            markGone(postID)
            throw FeedError.notFound
        }
        update(postID) { post in
            post.replies = page.threads
            post.replyCount = page.replyCount
            post.capabilities = page.capabilities
        }
        replyStates[postID] = RepliesState(sort: sort, order: page.threads.map(\.id), nextOffset: page.nextOffset)
    }

    func loadMoreReplies(postID: Int) async {
        guard var state = replyStates[postID], let offset = state.nextOffset, !state.isLoadingMore else { return }
        state.isLoadingMore = true
        replyStates[postID] = state
        let sort = state.sort
        do {
            let page = try await backend.replies(postID: postID, sort: sort, offset: offset, limit: Self.repliesPageSize)
            guard replyStates[postID]?.sort == sort else { return }
            update(postID) { post in
                let known = Set(post.replies.map(\.id))
                post.replies += page.threads.filter { !known.contains($0.id) }
                post.replyCount = page.replyCount
            }
            let known = Set(state.order)
            state.order += page.threads.map(\.id).filter { !known.contains($0) }
            state.nextOffset = page.nextOffset
            state.isLoadingMore = false
            replyStates[postID] = state
        } catch {
            replyStates[postID]?.isLoadingMore = false
        }
    }

    private func markGone(_ postID: Int) {
        gonePostIDs.insert(postID)
        withAnimation(.smooth) { removeEverywhere { $0.id == postID } }
    }

    func publish(_ draft: FeedDraft) async throws {
        let post = try await backend.create(draft)
        upsert([post])
        withAnimation(.smooth) {
            for scope in [FeedScope.forYou, .following] {
                update(scope) { $0.postIDs.insert(post.id, at: 0) }
            }
        }
    }

    func edit(postID: Int, text: String, media: [PostPhoto]) async throws {
        let post = try await backend.update(postID: postID, text: text, media: media)
        upsert([post])
    }

    func delete(postID: Int) {
        guard let post = postsByID[postID] else { return }
        let snapshot = scopes
        withAnimation(.smooth) {
            removeEverywhere { $0.id == postID }
        }
        Task {
            do {
                try await backend.delete(postID: postID)
                postsByID[postID] = nil
                gonePostIDs.insert(postID)
            } catch {
                withAnimation(.smooth) { scopes = snapshot }
                postsByID[postID] = post
            }
        }
    }

    func hide(postID: Int) {
        withAnimation(.smooth) { removeEverywhere { $0.id == postID } }
        Task { try? await backend.setHidden(postID: postID, hidden: true) }
    }

    func mute(_ author: FeedAuthor) {
        mute(authorID: author.id)
    }

    func mute(authorID: String) {
        withAnimation(.smooth) {
            removeEverywhere { $0.author.id == authorID }
            let doomed = Set(wallItems.values.filter { $0.post.author.userID == authorID }.map(\.post.id))
            walls.postIDs.removeAll { doomed.contains($0) }
        }
        Task { try? await backend.setMuted(authorID: authorID, muted: true) }
    }

    func mutedAuthors() async throws -> [FeedAuthor] {
        try await backend.mutedAuthors()
    }

    func unmute(_ author: FeedAuthor) async throws {
        try await backend.setMuted(authorID: author.id, muted: false)
        nextFirstPage = [:]
    }

    func toggleFollow(_ author: FeedAuthor) {
        let target = !isFollowing(author)
        setFollow(author.id, target)
        Task {
            do {
                setFollow(author.id, try await backend.setFollowing(userID: author.id, following: target))
            } catch {
                setFollow(author.id, !target)
            }
        }
    }

    private func setFollow(_ authorID: String, _ following: Bool) {
        followOverrides[authorID] = following
        for (id, post) in postsByID where post.author.id == authorID {
            postsByID[id]?.capabilities.followsAuthor = following
        }
    }

    func toggleReaction(_ emoji: String, postID: Int) {
        guard let before = postsByID[postID]?.reactions else { return }
        let after = before.toggling(emoji)
        update(postID) { $0.reactions = after }
        Task {
            do {
                let summary = try await backend.setReaction(postID: postID, emoji: after.mine)
                update(postID) { $0.reactions = summary }
            } catch {
                update(postID) { $0.reactions = before }
            }
        }
    }

    func toggleReaction(_ emoji: String, postID: Int, replyID: Int) {
        guard let before = reply(postID: postID, replyID: replyID)?.reactions else { return }
        let after = before.toggling(emoji)
        updateReply(postID: postID, replyID: replyID) { $0.reactions = after }
        Task {
            do {
                let summary = try await backend.setReplyReaction(replyID: replyID, emoji: after.mine)
                updateReply(postID: postID, replyID: replyID) { $0.reactions = summary }
            } catch {
                updateReply(postID: postID, replyID: replyID) { $0.reactions = before }
            }
        }
    }

    func vote(postID: Int, optionID: Int) {
        changeVote(postID: postID, to: optionID)
    }

    func retractVote(postID: Int) {
        changeVote(postID: postID, to: nil)
    }

    private func changeVote(postID: Int, to optionID: Int?) {
        guard let before = postsByID[postID]?.poll else { return }
        var after = before
        if let voted = after.votedOptionID, let index = after.options.firstIndex(where: { $0.id == voted }) {
            after.options[index].votes -= 1
        }
        if let optionID, let index = after.options.firstIndex(where: { $0.id == optionID }) {
            after.options[index].votes += 1
        }
        after.votedOptionID = optionID
        update(postID) { $0.poll = after }
        Task {
            do {
                let poll = try await backend.vote(postID: postID, optionID: optionID)
                update(postID) { $0.poll = poll }
            } catch {
                update(postID) { $0.poll = before }
            }
        }
    }

    func reply(postID: Int, replyID: Int) -> FeedReply? {
        guard let post = post(postID) else { return nil }
        if post.topReply?.id == replyID { return post.topReply }
        for reply in post.replies {
            if reply.id == replyID { return reply }
            if let child = reply.children.first(where: { $0.id == replyID }) { return child }
        }
        return nil
    }

    func sendReply(postID: Int, to replyID: Int?, text: String) async throws -> FeedReply {
        sendingReplies[postID, default: 0] += 1
        defer { sendingReplies[postID, default: 1] -= 1 }
        return try await backend.createReply(postID: postID, to: replyID, text: text, clientReplyID: UUID().uuidString)
    }

    func insertSentReply(_ reply: FeedReply, postID: Int) {
        insert(reply, postID: postID, replyCount: nil)
    }

    private func insert(_ reply: FeedReply, postID: Int, replyCount: Int?) {
        update(postID) { post in
            let isNew: Bool
            if let rootID = reply.rootID {
                guard let index = post.replies.firstIndex(where: { $0.id == rootID }) else {
                    if let replyCount { post.replyCount = replyCount }
                    return
                }
                isNew = !post.replies[index].children.contains { $0.id == reply.id }
                if isNew { post.replies[index].children.append(reply) }
            } else {
                isNew = !post.replies.contains { $0.id == reply.id }
                if isNew { post.replies.append(reply) }
            }
            if let replyCount {
                post.replyCount = replyCount
            } else if isNew {
                post.replyCount += 1
            }
        }
    }

    func deleteReply(postID: Int, replyID: Int) {
        guard let before = postsByID[postID] else { return }
        update(postID) { Self.remove(replyID, from: &$0) }
        Task {
            do {
                let count = try await backend.deleteReply(replyID: replyID)
                update(postID) { $0.replyCount = count }
            } catch {
                postsByID[postID] = before
            }
        }
    }

    func apply(_ event: FeedPostEvent, postID: Int) {
        switch event {
        case let .updated(fresh):
            update(postID) { post in
                post.body = fresh.body
                post.editedAt = fresh.editedAt
                post.photos = fresh.photos
                post.views = max(post.views, fresh.views)
                if let poll = fresh.poll { post.poll = Self.merged(poll, into: post.poll) }
                post.reactions = Self.merged(fresh.reactions, into: post.reactions)
            }
        case .deleted:
            markGone(postID)
        case let .reactions(summary):
            update(postID) { $0.reactions = Self.merged(summary, into: $0.reactions) }
        case let .replyCreated(reply, count):
            if isMine(reply.author), sendingReplies[postID, default: 0] > 0 { return }
            withAnimation(.smooth) { insert(reply, postID: postID, replyCount: count) }
        case let .replyDeleted(replyID, count):
            withAnimation(.smooth) {
                update(postID) { post in
                    Self.remove(replyID, from: &post)
                    post.replyCount = count
                }
            }
        case let .replyReactions(replyID, summary):
            updateReply(postID: postID, replyID: replyID) { $0.reactions = Self.merged(summary, into: $0.reactions) }
        case let .poll(poll):
            update(postID) { $0.poll = Self.merged(poll, into: $0.poll) }
        }
    }

    private static func merged(_ incoming: ReactionSummary, into current: ReactionSummary) -> ReactionSummary {
        guard incoming.version > current.version else { return current }
        var result = incoming
        if !incoming.isMineKnown {
            result.mine = current.mine
            result.isMineKnown = current.isMineKnown
        }
        return result
    }

    private static func merged(_ incoming: FeedPoll, into current: FeedPoll?) -> FeedPoll {
        var result = incoming
        result.votedOptionID = current?.votedOptionID
        result.isClosedOnServer = incoming.isClosedOnServer || current?.isClosedOnServer == true
        return result
    }

    private static func remove(_ replyID: Int, from post: inout FeedPost) {
        var removed: Set<Int> = [replyID]
        if let index = post.replies.firstIndex(where: { $0.id == replyID }) {
            removed.formUnion(post.replies[index].children.map(\.id))
            post.replies.remove(at: index)
        }
        for index in post.replies.indices {
            post.replies[index].children.removeAll { $0.id == replyID }
        }
        if let top = post.topReply, removed.contains(top.id) { post.topReply = nil }
    }

    private func update(_ postID: Int, _ change: (inout FeedPost) -> Void) {
        guard var post = postsByID[postID] else { return }
        change(&post)
        postsByID[postID] = post
    }

    private func updateReply(postID: Int, replyID: Int, _ change: (inout FeedReply) -> Void) {
        update(postID) { post in
            if post.topReply?.id == replyID, var top = post.topReply {
                change(&top)
                post.topReply = top
            }
            for i in post.replies.indices {
                if post.replies[i].id == replyID {
                    change(&post.replies[i])
                    return
                }
                for j in post.replies[i].children.indices where post.replies[i].children[j].id == replyID {
                    change(&post.replies[i].children[j])
                    return
                }
            }
        }
    }
}
