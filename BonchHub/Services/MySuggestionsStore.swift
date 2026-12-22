import Combine
import Foundation

@MainActor
final class MySuggestionsStore: ObservableObject {
    static let shared = MySuggestionsStore()

    @Published private(set) var suggestions: [Suggestion] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    @Published private(set) var hasSuggestions = false

    private let service = UserService()

    private let refreshInterval: TimeInterval = 120
    private var lastFetchAt: Date?
    private var inFlightTask: Task<Void, Never>?

    private let cacheKeyPrefix = "suggestions.my.cache."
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

        let task = Task { await self.fetch() }
        inFlightTask = task
        await task.value
        if inFlightTask == task {
            inFlightTask = nil
        }
    }

    func registerSubmission() {
        markHasSuggestions()
        persistCache()
        Task { await reload() }
    }

    func reset() {
        inFlightTask?.cancel()
        inFlightTask = nil
        suggestions = []
        hasSuggestions = false
        errorMessage = nil
        lastFetchAt = nil
        clearCache(for: cachedUserId)
        cachedUserId = nil
    }

    private func fetch() async {
        guard APIClient.shared.hasAuthenticatedSession else {
            reset()
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            let items = try await service.fetchMySuggestions()
            lastFetchAt = Date()
            errorMessage = nil
            if items != suggestions {
                suggestions = items
            }
            if !items.isEmpty {
                markHasSuggestions()
            }
            persistCache()
        } catch {
            guard !error.isCancellation else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func markHasSuggestions() {
        if !hasSuggestions {
            hasSuggestions = true
        }
    }

    private struct CachedState: Codable {
        let items: [Suggestion]
        let hasAny: Bool
    }

    private func cacheKey(for userId: String) -> String {
        cacheKeyPrefix + userId
    }

    private func adoptCurrentUserIfChanged() {
        guard cachedUserId != APIClient.shared.authenticatedUserId else { return }
        loadFromCache()
    }

    private func loadFromCache() {
        guard let userId = APIClient.shared.authenticatedUserId, !userId.isEmpty else {
            cachedUserId = nil
            suggestions = []
            hasSuggestions = false
            lastFetchAt = nil
            return
        }

        cachedUserId = userId
        lastFetchAt = nil

        guard let data = UserDefaults.standard.data(forKey: cacheKey(for: userId)),
              let cached = try? JSONDecoder().decode(CachedState.self, from: data) else {
            suggestions = []
            hasSuggestions = false
            return
        }

        suggestions = cached.items
        hasSuggestions = cached.hasAny || !cached.items.isEmpty
    }

    private func persistCache() {
        guard let userId = cachedUserId, !userId.isEmpty else { return }
        let state = CachedState(items: suggestions, hasAny: hasSuggestions)
        guard let data = try? JSONEncoder().encode(state) else { return }
        UserDefaults.standard.set(data, forKey: cacheKey(for: userId))
    }

    private func clearCache(for userId: String?) {
        guard let userId, !userId.isEmpty else { return }
        UserDefaults.standard.removeObject(forKey: cacheKey(for: userId))
    }
}
