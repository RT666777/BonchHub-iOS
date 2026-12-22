import Foundation
import SwiftUI
import Combine

@MainActor
final class AnnouncementsStore: ObservableObject {
    @Published private(set) var unread: [Announcement] = []
    @Published private(set) var read: [Announcement] = []
    @Published private(set) var isLoading: Bool = false

    private let service = AnnouncementService()
    private var lastFetchAt: Date?
    private let refreshInterval: TimeInterval = 60
    private var inFlightTask: Task<Void, Never>?

    private let cacheKeyPrefix = "announcements.unread.cache."
    private let readCacheKeyPrefix = "announcements.read.cache."
    private var cachedUserId: String?

    private let readHistoryLimit = 20
    private let readHistoryLifetime: TimeInterval = 30 * 24 * 3600

    init() {
        loadFromCacheIfPossible()
    }

    var localCurrent: Announcement? {
        return nil
    }

    var appCurrent: Announcement? { unread.first }

    var current: Announcement? {
        return unread.first
    }

    func loadIfNeeded(force: Bool = false) {
        guard APIClient.shared.hasAuthenticatedSession else {
            reset()
            return
        }
        if cachedUserId != APIClient.shared.authenticatedUserId {
            loadFromCacheIfPossible()
        }
        if !force, let lastFetchAt, Date().timeIntervalSince(lastFetchAt) < refreshInterval {
            return
        }
        if inFlightTask != nil { return }

        inFlightTask = Task { [weak self] in
            await self?.validate()
        }
    }

    private func validate() async {
        isLoading = true
        defer {
            isLoading = false
            inFlightTask = nil
        }
        do {
            let items = try await service.fetchUnread()
            lastFetchAt = Date()
            if items != unread {
                withAnimation(.easeInOut(duration: 0.35)) {
                    unread = items
                    let live = Set(items.map(\.id))
                    read.removeAll { live.contains($0.id) }
                }
                persistCache()
            }
        } catch {
            print("AnnouncementsStore: failed to load: \(error)")
        }
    }

    func markRead(_ announcement: Announcement) {
        guard unread.contains(where: { $0.id == announcement.id }) else { return }
        unread.removeAll { $0.id == announcement.id }
        remember(read: [announcement])
        persistCache()
        Task {
            do {
                try await service.markRead(ids: [announcement.id])
            } catch {
                print("AnnouncementsStore: mark_read failed: \(error)")
            }
        }
    }

    func dismissAll() {
        let ids = unread.map { $0.id }
        guard !ids.isEmpty else { return }
        remember(read: unread)
        unread = []
        persistCache()
        Task {
            do {
                try await service.markRead(ids: ids)
            } catch {
                print("AnnouncementsStore: mark_read failed: \(error)")
            }
        }
    }

    func reset() {
        inFlightTask?.cancel()
        inFlightTask = nil
        unread = []
        read = []
        lastFetchAt = nil
        clearCache(for: cachedUserId)
        cachedUserId = nil
    }

    private func remember(read announcements: [Announcement]) {
        guard !announcements.isEmpty else { return }
        let added = Set(announcements.map(\.id))
        let horizon = Date().addingTimeInterval(-readHistoryLifetime)

        var history = announcements + read.filter { !added.contains($0.id) }
        history.removeAll { announcement in
            guard let created = ServerTimestamp.parse(announcement.created_at) else { return false }
            return created < horizon
        }
        read = Array(history.prefix(readHistoryLimit))
    }

    func forget(_ announcement: Announcement) {
        guard read.contains(where: { $0.id == announcement.id }) else { return }
        read.removeAll { $0.id == announcement.id }
        persistCache()
    }

    func clearReadHistory() {
        guard !read.isEmpty else { return }
        read = []
        persistCache()
    }

    private func cacheKey(for userId: String) -> String {
        cacheKeyPrefix + userId
    }

    private func readCacheKey(for userId: String) -> String {
        readCacheKeyPrefix + userId
    }

    private func loadFromCacheIfPossible() {
        guard let userId = APIClient.shared.authenticatedUserId, !userId.isEmpty else {
            cachedUserId = nil
            unread = []
            read = []
            return
        }
        cachedUserId = userId
        read = (UserDefaults.standard.data(forKey: readCacheKey(for: userId)))
            .flatMap { try? JSONDecoder().decode([Announcement].self, from: $0) } ?? []
        guard let data = UserDefaults.standard.data(forKey: cacheKey(for: userId)),
              let cached = try? JSONDecoder().decode([Announcement].self, from: data) else {
            unread = []
            return
        }
        unread = cached
    }

    private func persistCache() {
        guard let userId = cachedUserId, !userId.isEmpty else { return }
        persist(unread, forKey: cacheKey(for: userId))
        persist(read, forKey: readCacheKey(for: userId))
    }

    private func persist(_ announcements: [Announcement], forKey key: String) {
        guard !announcements.isEmpty else {
            UserDefaults.standard.removeObject(forKey: key)
            return
        }
        if let data = try? JSONEncoder().encode(announcements) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func clearCache(for userId: String?) {
        guard let userId, !userId.isEmpty else { return }
        UserDefaults.standard.removeObject(forKey: cacheKey(for: userId))
        UserDefaults.standard.removeObject(forKey: readCacheKey(for: userId))
    }
}
