import Combine
import Foundation

@MainActor
final class NotificationFeedStore: ObservableObject {
    static let shared = NotificationFeedStore()

    @Published private(set) var items: [NotificationFeedItem] = []
    @Published private(set) var unreadCount = 0
    @Published private(set) var hasMore = false
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published private(set) var errorMessage: String?

    private let service = NotificationFeedService()

    private let refreshInterval: TimeInterval = 60
    private var lastFetchAt: Date?
    private var inFlightTask: Task<Void, Never>?

    private let pageSize = 30
    private let cacheLimit = 50
    private let cacheKeyPrefix = "notifications.feed.cache."
    private var cachedUserId: String?

    private init() {
        loadFromCache()
    }

    func revalidateIfNeeded() async {
        adoptCurrentUserIfChanged()
        if let lastFetchAt, Date().timeIntervalSince(lastFetchAt) < refreshInterval {
            return
        }
        await reload()
    }

    func reload() async {
        adoptCurrentUserIfChanged()
        if let inFlightTask {
            await inFlightTask.value
            return
        }

        let task = Task { await self.fetchFirstPage() }
        inFlightTask = task
        await task.value
        if inFlightTask == task { inFlightTask = nil }
    }

    func invalidate() {
        lastFetchAt = nil
    }

    func loadMoreIfNeeded(currentItem: NotificationFeedItem) async {
        guard hasMore, !isLoadingMore, !isLoading else { return }
        guard let last = items.last, last.id == currentItem.id else { return }

        isLoadingMore = true
        defer { isLoadingMore = false }

        do {
            let page = try await service.page(limit: pageSize, beforeId: last.id)
            let known = Set(items.map(\.id))
            items.append(contentsOf: page.items.filter { !known.contains($0.id) })
            hasMore = page.hasMore
            unreadCount = page.unreadCount
            errorMessage = nil
        } catch {
            guard !error.isCancellation else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func fetchFirstPage() async {
        guard APIClient.shared.hasAuthenticatedSession || DemoModeStore.isEnabled else {
            reset()
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            let page = try await service.page(limit: pageSize)
            lastFetchAt = Date()
            errorMessage = nil
            items = page.items
            hasMore = page.hasMore
            unreadCount = page.unreadCount
            persistCache()
        } catch {
            guard !error.isCancellation else { return }
            errorMessage = error.localizedDescription
        }
    }

    func markRead(_ item: NotificationFeedItem) {
        guard item.isUnread else { return }
        applyRead(ids: [item.id])
        perform { try await $0.markRead(ids: [item.id]) }
    }

    func markAllRead() {
        guard unreadCount > 0 || items.contains(where: \.isUnread) else { return }
        applyRead(ids: items.filter(\.isUnread).map(\.id))
        unreadCount = 0
        persistCache()
        perform { try await $0.markAllRead() }
    }

    func dismiss(_ item: NotificationFeedItem) {
        items.removeAll { $0.id == item.id }
        if item.isUnread { unreadCount = max(0, unreadCount - 1) }
        persistCache()
        perform { try await $0.dismiss(ids: [item.id]) }
    }

    func clear() {
        items = []
        unreadCount = 0
        hasMore = false
        persistCache()
        perform { try await $0.clear() }
    }

    private func applyRead(ids: [Int]) {
        guard !ids.isEmpty else { return }
        let now = Date()
        let target = Set(ids)
        var affected = 0
        for index in items.indices where target.contains(items[index].id) && items[index].isUnread {
            items[index].readAt = now
            affected += 1
        }
        unreadCount = max(0, unreadCount - affected)
        persistCache()
    }

    private func perform(_ action: @escaping (NotificationFeedService) async throws -> Int) {
        let service = self.service
        Task { [weak self] in
            do {
                let serverUnread = try await action(service)
                guard let self, !DemoModeStore.isEnabled else { return }
                self.unreadCount = serverUnread
                self.persistCache()
            } catch {
                guard !error.isCancellation else { return }
                self?.lastFetchAt = nil
            }
        }
    }

    func reset() {
        inFlightTask?.cancel()
        inFlightTask = nil
        items = []
        unreadCount = 0
        hasMore = false
        errorMessage = nil
        lastFetchAt = nil
        clearCache(for: cachedUserId)
        cachedUserId = nil
    }

    private func adoptCurrentUserIfChanged() {
        let current = APIClient.shared.authenticatedUserId
        guard current != cachedUserId else { return }
        items = []
        unreadCount = 0
        hasMore = false
        lastFetchAt = nil
        cachedUserId = current
        loadFromCache()
    }

    private var cacheKey: String? {
        guard let userId = cachedUserId ?? APIClient.shared.authenticatedUserId, !userId.isEmpty else {
            return nil
        }
        return cacheKeyPrefix + userId
    }

    private struct CachedFeed: Codable {
        let items: [NotificationFeedItem]
        let unreadCount: Int
        let hasMore: Bool
    }

    private func loadFromCache() {
        cachedUserId = APIClient.shared.authenticatedUserId
        guard let cacheKey, let data = UserDefaults.standard.data(forKey: cacheKey) else { return }
        guard let cached = try? JSONDecoder().decode(CachedFeed.self, from: data) else { return }
        items = cached.items
        unreadCount = cached.unreadCount
        hasMore = cached.hasMore
    }

    private func persistCache() {
        guard let cacheKey else { return }
        let cached = CachedFeed(
            items: Array(items.prefix(cacheLimit)),
            unreadCount: unreadCount,
            hasMore: hasMore || items.count > cacheLimit
        )
        guard let data = try? JSONEncoder().encode(cached) else { return }
        UserDefaults.standard.set(data, forKey: cacheKey)
    }

    private func clearCache(for userId: String?) {
        guard let userId, !userId.isEmpty else { return }
        UserDefaults.standard.removeObject(forKey: cacheKeyPrefix + userId)
    }
}
