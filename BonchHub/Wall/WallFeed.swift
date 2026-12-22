import SwiftUI
import Combine
import Foundation

@MainActor
final class WallFeed: ObservableObject {
    enum State: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    let ownerUserID: String

    @Published private(set) var state: State = .loading
    @Published private(set) var postIDs: [Int] = []
    @Published private(set) var pinnedPostID: Int?
    @Published private(set) var capabilities: WallCapabilities = .unknown
    @Published private(set) var settings: WallSettings?
    @Published private(set) var postsCount: Int?
    @Published private(set) var isLoadingMore = false

    private let store: WallPostStore
    private let backend: any WallBackend
    private nonisolated let socket = UserMessagingWebSocketClient.shared
    private nonisolated let subscriberID = UUID()
    private var isSubscribed = false
    private var nextBeforeID: Int?
    private var hasMore = false
    private var firstPageTask: Task<Void, Never>?

    private static let pageSize = 20

    init(ownerUserID: String, store: WallPostStore? = nil) {
        self.ownerUserID = ownerUserID
        self.store = store ?? .shared
        self.backend = WallBackendFactory.make()
    }

    var canLoadMore: Bool { hasMore && nextBeforeID != nil && state == .loaded }

    var orderedPostIDs: [Int] {
        guard let pinnedPostID else { return postIDs }
        return [pinnedPostID] + postIDs.filter { $0 != pinnedPostID }
    }

    var viewerID: String? { APIClient.shared.authenticatedUserId }

    func visiblePostIDs(hiding blockedUserIDs: Set<String>) -> [Int] {
        guard !blockedUserIDs.isEmpty else { return orderedPostIDs }
        return orderedPostIDs.filter { id in
            guard let author = store.post(id: id)?.author.userID else { return false }
            return author == ownerUserID || !blockedUserIDs.contains(author)
        }
    }

    func start() {
        subscribeToTopic()
        guard state != .loaded, firstPageTask == nil else { return }
        reload()
    }

    nonisolated func stop() {
        socket.removeTopicSubscriber(id: subscriberID)
    }

    deinit {
        socket.removeTopicSubscriber(id: subscriberID)
    }

    private func subscribeToTopic() {
        guard !isSubscribed, backend.isLive else { return }
        isSubscribed = true
        let ownerUserID = self.ownerUserID
        socket.registerTopicSubscriber(
            id: subscriberID,
            topics: ["wall:\(ownerUserID)"],
            handler: { [weak self] _, data in
                await self?.applyTopicFrame(data)
            },
            onResubscribed: { [weak self] in
                await self?.refresh()
            }
        )
    }

    func reload() {
        firstPageTask?.cancel()
        firstPageTask = Task { await self.loadFirstPage() }
    }

    func refresh() async {
        firstPageTask?.cancel()
        let task = Task { await self.loadFirstPage() }
        firstPageTask = task
        await task.value
    }

    private func loadFirstPage() async {
        defer { firstPageTask = nil }
        if state != .loaded { state = .loading }
        do {
            let page = try await backend.page(ownerUserID: ownerUserID, beforeID: nil, limit: Self.pageSize)
            guard !Task.isCancelled else { return }
            apply(firstPage: page)
        } catch {
            guard !error.isCancellation, state != .loaded else { return }
            state = .failed(Self.message(for: error))
        }
    }

    func loadMore() async {
        guard canLoadMore, !isLoadingMore, let beforeID = nextBeforeID else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await backend.page(ownerUserID: ownerUserID, beforeID: beforeID, limit: Self.pageSize)
            store.merge(page.posts)
            let known = Set(postIDs)
            postIDs += page.posts.map(\.id).filter { !known.contains($0) }
            nextBeforeID = page.nextBeforeID
            hasMore = page.hasMore
        } catch {
        }
    }

    private func apply(firstPage page: WallPage) {
        store.merge(page.posts + (page.pinned.map { [$0] } ?? []))
        capabilities = page.capabilities
        settings = page.settings
        pinnedPostID = page.pinned?.id
        postsCount = page.postsCount ?? postsCount

        let fresh = page.posts.map(\.id)
        if let boundary = fresh.last, let index = postIDs.firstIndex(of: boundary) {
            postIDs = fresh + postIDs[(index + 1)...].filter { !fresh.contains($0) }
        } else {
            postIDs = fresh
            nextBeforeID = page.nextBeforeID
            hasMore = page.hasMore
        }
        state = .loaded
    }

    private func applyTopicFrame(_ data: Data) {
        guard let event = WallEvent.decode(from: data, ownerUserID: ownerUserID) else { return }
        switch event {
        case let .created(post, postsCount):
            store.merge([post])
            withAnimation(.wallLayout) {
                if !postIDs.contains(post.id), post.id != pinnedPostID {
                    postIDs.insert(post.id, at: 0)
                }
                self.postsCount = postsCount
            }
        case let .updated(post):
            guard store.post(id: post.id) != nil else { return }
            store.merge([post])
        case let .deleted(postID, postsCount):
            withAnimation(.wallLayout) {
                forget(postID)
                self.postsCount = postsCount
            }
        case let .pinned(postID):
            withAnimation(.wallLayout) {
                setPinnedLocally(postID)
            }
        case let .reactions(postID, reactions):
            store.applyBroadcast(reactions: reactions, postID: postID)
        case let .commentsCount(postID, count):
            store.applyCommentsCount(count, postID: postID)
        case .capabilitiesChanged:
            reload()
        }
    }

    func publish(body: String, photoIDs: [Int]) async throws {
        let post = try await backend.create(
            ownerUserID: ownerUserID,
            body: body,
            photoIDs: photoIDs,
            clientPostID: UUID().uuidString
        )
        store.merge([post])
        if !postIDs.contains(post.id) {
            withAnimation(.wallLayout) {
                postIDs.insert(post.id, at: 0)
                postsCount = (postsCount ?? 0) + 1
            }
        }
    }

    func update(postID: Int, body: String, photoIDs: [Int]) async throws {
        let post = try await backend.update(postID: postID, body: body, photoIDs: photoIDs)
        store.merge([post])
    }

    func delete(postID: Int) async throws {
        let count = try await backend.delete(postID: postID)
        withAnimation(.wallLayout) {
            forget(postID)
            postsCount = count
        }
    }

    func setPinned(postID: Int, isPinned: Bool) async throws {
        let pinned = try await backend.setPinned(postID: postID, isPinned: isPinned)
        withAnimation(.wallLayout) {
            setPinnedLocally(pinned)
        }
    }

    func updateSettings(_ settings: WallSettings) async throws {
        self.settings = try await backend.updateSettings(settings)
    }

    private func forget(_ postID: Int) {
        postIDs.removeAll { $0 == postID }
        if pinnedPostID == postID { pinnedPostID = nil }
        store.remove(postID: postID)
    }

    private func setPinnedLocally(_ postID: Int?) {
        if let previous = pinnedPostID, previous != postID, !postIDs.contains(previous) {
            postIDs.append(previous)
            postIDs.sort(by: >)
        }
        pinnedPostID = postID
        store.applyPinned(postID: postID, ownerUserID: ownerUserID)
    }

    private static func message(for error: Error) -> String {
        if let userFacing = error as? any UserFacingError, let description = userFacing.errorDescription {
            return description
        }
        return error.localizedDescription
    }
}

extension Animation {
    static let wallLayout = Animation.snappy(duration: 0.32)
}
