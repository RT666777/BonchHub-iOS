import SwiftUI
import Combine

struct PublicUsersDirectoryView: View {
    let onOpenProfile: (PublicUserResponse) -> Void

    @ObservedObject private var viewModel: PublicUsersDirectoryViewModel
    @ObservedObject private var onlineUsers: OnlineUsersStore
    @Environment(\.scenePhase) private var scenePhase

    init(onOpenProfile: @escaping (PublicUserResponse) -> Void) {
        self.onOpenProfile = onOpenProfile
        let currentUserId = UserDefaults.standard.string(forKey: "lastUserId") ?? ""
        let viewModel = PublicUsersDirectoryViewModel.shared(excludedUserId: currentUserId)
        self.viewModel = viewModel
        onlineUsers = viewModel.onlineUsers
    }

    var body: some View {
        PublicUsersDirectoryScroll(
            state: state,
            onSelectUser: onOpenProfile,
            onRowAppear: { viewModel.rowDidAppear($0) },
            onRefresh: {
                async let list: Void = viewModel.refresh()
                async let online: Void = viewModel.onlineUsers.refresh()
                _ = await (list, online)
            }
        )
        .ignoresSafeArea()
        .statusDetailPresentation()
        .navigationTitle("Публичные профили")
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $viewModel.searchText, prompt: "Поиск по имени или @имени")
        .onChange(of: viewModel.searchText) { _, newValue in
            viewModel.scheduleSearch(for: newValue)
        }
        .task {
            await viewModel.handleScreenAppear()
        }
        .task {
            await viewModel.onlineUsers.observeWhileVisible()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await viewModel.handleScreenAppear()
            }
            Task {
                await viewModel.onlineUsers.refresh()
            }
        }
    }

    private var state: PublicUsersDirectoryViewController.State {
        PublicUsersDirectoryViewController.State(
            users: viewModel.users,
            onlineUsers: onlineUsers.users,
            isLoadingFirstPage: viewModel.isLoading,
            isLoadingMore: viewModel.isLoadingMore,
            hasLoadedOnce: viewModel.hasLoadedOnce,
            errorMessage: viewModel.errorMessage,
            searchText: viewModel.searchText
        )
    }
}

struct PublicProfileRoute: Hashable, Identifiable {
    let userId: String
    let initialProfile: PublicUserResponse?

    var id: String { userId }

    init(userId: String, initialProfile: PublicUserResponse? = nil) {
        self.userId = userId
        self.initialProfile = initialProfile
    }

    init(user: PublicUserResponse) {
        self.init(userId: user.userId, initialProfile: user)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.userId == rhs.userId
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(userId)
    }
}

private struct PublicUsersDirectoryScroll: View {
    let state: PublicUsersDirectoryViewController.State
    let onSelectUser: (PublicUserResponse) -> Void
    let onRowAppear: (PublicUserResponse) -> Void
    let onRefresh: () async -> Void

    @Environment(\.statusDetailPresenter) private var statusDetailPresenter

    var body: some View {
        PublicUsersDirectoryRepresentable(
            state: state,
            statusDetailPresenter: statusDetailPresenter,
            onSelectUser: onSelectUser,
            onRowAppear: onRowAppear,
            onRefresh: onRefresh
        )
    }
}

private struct PublicUsersDirectoryRepresentable: UIViewControllerRepresentable {
    let state: PublicUsersDirectoryViewController.State
    let statusDetailPresenter: StatusDetailPresenter?
    let onSelectUser: (PublicUserResponse) -> Void
    let onRowAppear: (PublicUserResponse) -> Void
    let onRefresh: () async -> Void

    func makeUIViewController(context: Context) -> PublicUsersDirectoryViewController {
        let controller = PublicUsersDirectoryViewController()
        apply(to: controller)
        return controller
    }

    func updateUIViewController(_ controller: PublicUsersDirectoryViewController, context: Context) {
        apply(to: controller)
    }

    private func apply(to controller: PublicUsersDirectoryViewController) {
        controller.statusDetailPresenter = statusDetailPresenter
        controller.onSelectUser = onSelectUser
        controller.onRowAppear = onRowAppear
        controller.onRefresh = onRefresh
        controller.apply(state: state)
    }
}

@MainActor
final class PublicUsersDirectoryViewModel: ObservableObject {
    private static var sharedInstances: [String: PublicUsersDirectoryViewModel] = [:]

    static func shared(excludedUserId: String) -> PublicUsersDirectoryViewModel {
        let key = excludedUserId.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = sharedInstances[key] {
            return existing
        }

        let instance = PublicUsersDirectoryViewModel(excludedUserId: key)
        sharedInstances[key] = instance
        return instance
    }

    @Published private(set) var users: [PublicUserResponse] = [] {
        didSet { recomputePrefetchZone() }
    }
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var hasLoadedOnce = false
    @Published var searchText = ""

    let onlineUsers: OnlineUsersStore

    private let pageSize = 30
    private let prefetchDistance = 10
    private let maxRevalidatedPages = 5
    private static let freshnessWindow: TimeInterval = 2 * 60
    private let profileService = ProfileService()
    private let excludedUserId: String
    private var currentPage = 1
    private var hasMorePages = true
    private var activeQuery: String?
    private var prefetchTriggerIds: Set<String> = []
    private var pendingSearchQuery: String?
    private var searchDebounceTask: Task<Void, Never>?
    private var currentLoadTask: Task<Void, Never>?
    private var activeLoadKind: PublicUsersLoadKind?
    private var loadCycle = 0
    private var lastSyncedAt: Date?
    private var isPaginationScheduled = false

    var isLoadingMore: Bool {
        activeLoadKind == .pagination
    }

    private init(excludedUserId: String = "") {
        let normalizedUserId = excludedUserId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.excludedUserId = normalizedUserId
        onlineUsers = OnlineUsersStore(excludedUserId: normalizedUserId)
        restoreFromCache()
    }

    func handleScreenAppear() async {
        if isLoading {
            await currentLoadTask?.value
            return
        }

        if !hasLoadedOnce || users.isEmpty {
            await loadUsers(kind: .initial)
            return
        }

        switch revalidationPlan() {
        case .upToDate:
            return
        case .topPage:
            await loadUsers(kind: .silentRevalidation, revalidatedPageCount: 1)
        case .loadedPrefix:
            await loadUsers(kind: .silentRevalidation, revalidatedPageCount: loadedPageCount)
        }
    }

    private enum RevalidationPlan {
        case upToDate
        case topPage
        case loadedPrefix
    }

    private func revalidationPlan(now: Date = Date()) -> RevalidationPlan {
        guard let lastSyncedAt else { return .loadedPrefix }

        let age = now.timeIntervalSince(lastSyncedAt)
        if age < Self.freshnessWindow { return .upToDate }
        if age < PublicUsersDirectoryCache.ttl { return .topPage }
        return .loadedPrefix
    }

    private var loadedPageCount: Int {
        guard !users.isEmpty else { return 1 }
        let pages = (users.count + pageSize - 1) / pageSize
        return min(max(pages, 1), maxRevalidatedPages)
    }

    func refresh() async {
        await loadUsers(kind: .refresh)
    }

    func rowDidAppear(_ user: PublicUserResponse) {
        guard hasMorePages, !isLoading, !isPaginationScheduled else { return }
        guard prefetchTriggerIds.contains(user.userId) else { return }

        isPaginationScheduled = true
        Task { [weak self] in
            guard let self else { return }
            await loadUsers(kind: .pagination)
            isPaginationScheduled = false
        }
    }

    func scheduleSearch(for query: String) {
        searchDebounceTask?.cancel()
        searchDebounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await self?.applySearch(query)
        }
    }

    private func applySearch(_ query: String) async {
        let normalizedQuery = query.nilIfBlank
        guard normalizedQuery != activeQuery || !hasLoadedOnce else { return }

        if isLoading {
            pendingSearchQuery = normalizedQuery
            return
        }

        activeQuery = normalizedQuery
        await loadUsers(kind: .search)
    }

    private func loadUsers(kind: PublicUsersLoadKind, revalidatedPageCount: Int = 1) async {
        let reset = kind.resetsPagingState
        let keepVisibleData = kind.keepsVisibleData

        if isLoading {
            await currentLoadTask?.value
            if kind == .pagination {
                return
            }
        }
        if kind == .pagination, !hasMorePages { return }

        if reset {
            currentPage = 1
            hasMorePages = true
            errorMessage = nil
        }

        isLoading = true
        activeLoadKind = kind
        if reset && !keepVisibleData {
            users = []
        }

        loadCycle += 1
        let cycle = loadCycle
        let requestedPages: ClosedRange<Int> = kind == .silentRevalidation
            ? 1...max(revalidatedPageCount, 1)
            : currentPage...currentPage
        let requestedQuery = activeQuery
        let task = Task { @MainActor [weak self] in
            guard let self else { return }

            var fetched: FetchedPages?
            var fetchedErrorMessage: String?

            do {
                fetched = try await fetchPages(requestedPages, query: requestedQuery)
            } catch {
                if error.isCancellation {
                    fetchedErrorMessage = nil
                } else if users.isEmpty {
                    fetchedErrorMessage = error.localizedDescription
                } else {
                    fetchedErrorMessage = "Не удалось догрузить список: \(error.localizedDescription)"
                }
            }

            guard self.loadCycle == cycle else { return }

            if let fetched {
                if kind == .silentRevalidation {
                    reconcileInPlace(with: fetched.users, reachesEnd: !fetched.hasMore)
                    hasMorePages = fetched.hasMore
                } else {
                    applyFetchedUsers(fetched.users, reset: reset)
                    currentPage = fetched.nextPage
                    hasMorePages = fetched.hasMore
                }
                errorMessage = nil
                hasLoadedOnce = true
                lastSyncedAt = Date()
                saveCache()
            } else {
                errorMessage = fetchedErrorMessage
            }

            isLoading = false
            activeLoadKind = nil
            currentLoadTask = nil

            if let nextQuery = pendingSearchQuery, nextQuery != activeQuery {
                pendingSearchQuery = nil
                activeQuery = nextQuery
                await loadUsers(kind: .search)
            } else {
                pendingSearchQuery = nil
            }
        }

        currentLoadTask = task
        await task.value
    }

    private struct FetchedPages {
        let users: [PublicUserResponse]
        let nextPage: Int
        let hasMore: Bool
    }

    private func fetchPages(
        _ pages: ClosedRange<Int>,
        query: String?
    ) async throws -> FetchedPages {
        var fetchedUsers: [PublicUserResponse] = []
        var seen = Set<String>()
        var nextPage = pages.lowerBound
        var hasMore = false

        for page in pages {
            let response = try await profileService.fetchPublicUsers(
                page: page,
                pageSize: pageSize,
                query: query
            )

            let sanitizedItems = response.items
                .map(Self.sanitized)
                .filter { [excludedUserId] user in
                    !excludedUserId.isEmpty ? user.userId != excludedUserId : true
                }

            for user in sanitizedItems where seen.insert(user.userId).inserted {
                fetchedUsers.append(user)
            }

            nextPage = response.page + 1
            hasMore = response.has_more
            guard hasMore else { break }
        }

        await PublicProfileCache.shared.insert(contentsOf: fetchedUsers)

        return FetchedPages(users: fetchedUsers, nextPage: nextPage, hasMore: hasMore)
    }

    private func applyFetchedUsers(_ fetchedUsers: [PublicUserResponse], reset: Bool) {
        if reset {
            users = fetchedUsers
            return
        }

        let existingIds = Set(users.map(\.userId))
        let newItems = fetchedUsers.filter { !existingIds.contains($0.userId) }
        guard !newItems.isEmpty else { return }
        users.append(contentsOf: newItems)
    }

    private func reconcileInPlace(with fetched: [PublicUserResponse], reachesEnd: Bool) {
        let merged = DirectoryReconciler.merged(
            current: users,
            fetched: fetched,
            id: \.userId,
            reachesEnd: reachesEnd
        )

        guard merged != users else { return }
        users = merged
    }

    private func recomputePrefetchZone() {
        guard users.count > prefetchDistance else {
            prefetchTriggerIds = Set(users.map(\.userId))
            return
        }
        prefetchTriggerIds = Set(users.suffix(prefetchDistance).map(\.userId))
    }

    private func restoreFromCache() {
        guard let snapshot = PublicUsersDirectoryCache.load() else { return }

        let restoredUsers = snapshot.value.users
            .map(Self.sanitized)
            .filter { [excludedUserId] user in
                !excludedUserId.isEmpty ? user.userId != excludedUserId : true
            }

        guard !restoredUsers.isEmpty else { return }

        users = restoredUsers
        currentPage = max(snapshot.value.currentPage, 1)
        hasMorePages = snapshot.value.hasMorePages
        activeQuery = snapshot.value.activeQuery
        searchText = snapshot.value.activeQuery ?? ""
        hasLoadedOnce = true
        lastSyncedAt = snapshot.savedAt

        Task {
            await PublicProfileCache.shared.insert(contentsOf: restoredUsers)
        }
    }

    private func saveCache() {
        let state = PublicUsersDirectoryCache.DirectoryState(
            users: users,
            currentPage: currentPage,
            hasMorePages: hasMorePages,
            activeQuery: activeQuery
        )
        PublicUsersDirectoryCache.save(state)
    }

    private static func sanitized(_ user: PublicUserResponse) -> PublicUserResponse {
        var sanitized = user.trimmingWhitespace()
        sanitized.email = nil
        return sanitized
    }
}

private enum PublicUsersLoadKind {
    case initial
    case silentRevalidation
    case refresh
    case search
    case pagination

    var resetsPagingState: Bool {
        switch self {
        case .pagination, .silentRevalidation:
            return false
        case .initial, .refresh, .search:
            return true
        }
    }

    var keepsVisibleData: Bool {
        switch self {
        case .initial:
            return false
        case .silentRevalidation, .refresh, .search, .pagination:
            return true
        }
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
