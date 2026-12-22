import SwiftUI

@MainActor
@Observable
final class LeaderboardViewModel {
    enum FetchTrigger {
        case initial
        case background
        case pullToRefresh

        var shouldShowBlockingLoader: Bool {
            self == .initial
        }

        var minimumVisibleDuration: TimeInterval {
            switch self {
            case .initial:
                return 0.7
            case .pullToRefresh:
                return 0.6
            case .background:
                return 0
            }
        }

        var shouldAnimateContentUpdates: Bool {
            self != .pullToRefresh
        }

        var shouldApplyResultAfterRefreshCompletes: Bool {
            self == .pullToRefresh
        }
    }

    private(set) var seasons: [LeaderboardSeasonSummary] = []

    private(set) var selectedSeasonKey: String?

    private(set) var boards: [String: AbsenceLeaderboardResponse] = [:]

    var isLoading: Bool = false
    var errorMessage: String? = nil

    private let userService = UserService()
    private var fetchCycle = 0

    init() {
        if let snapshot = LeaderboardCache.load() {
            apply(snapshot: snapshot)
        }
    }

    var entries: [AbsenceLeaderboardEntry] {
        selectedSeasonKey.flatMap { boards[$0]?.leaderboard } ?? []
    }

    var season: LeaderboardSeason? {
        guard let key = selectedSeasonKey else { return nil }
        return boards[key]?.season ?? seasons.first(where: { $0.season.key == key })?.season
    }

    var isViewingArchive: Bool {
        season?.is_closed == true
    }

    var hasArchive: Bool {
        seasons.contains { $0.season.is_closed }
    }

    func fetchLeaderboard(trigger: FetchTrigger = .background) async {
        fetchCycle += 1
        let cycle = fetchCycle

        if trigger.shouldShowBlockingLoader && entries.isEmpty {
            isLoading = true
        }

        errorMessage = nil
        let fetchStartTime = Date()
        var fetchedSnapshot: LeaderboardSnapshot?
        var fetchedErrorMessage: String?

        do {
            async let board = userService.fetchAbsencesLeaderboard()
            async let seasonList = userService.fetchLeaderboardSeasons()
            fetchedSnapshot = LeaderboardSnapshot(board: try await board, seasons: try await seasonList)
        } catch {
            if self.entries.isEmpty {
                fetchedErrorMessage = "Не удалось загрузить рейтинг: \(error.localizedDescription)"
            }
            print("Leaderboard fetch error: \(error)")
        }

        let elapsedTime = Date().timeIntervalSince(fetchStartTime)
        let minimumVisibleDuration = trigger.minimumVisibleDuration
        if elapsedTime < minimumVisibleDuration {
            let delay = minimumVisibleDuration - elapsedTime
            try? await Task.sleep(for: .seconds(delay))
        }

        let applyResult = { [self] in
            guard self.fetchCycle == cycle else { return }
            self.applyFetchResult(
                snapshot: fetchedSnapshot,
                errorMessage: fetchedErrorMessage,
                animated: trigger.shouldAnimateContentUpdates
            )
        }

        if trigger.shouldApplyResultAfterRefreshCompletes {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(150))
                guard let self, self.fetchCycle == cycle else { return }
                applyResult()
            }
        } else {
            applyResult()
        }

        if trigger.shouldShowBlockingLoader {
            withAnimation(.easeInOut(duration: 0.3)) {
                self.isLoading = false
            }
        } else {
            self.isLoading = false
        }

        prefetchPublicProfilesIfNeeded()
    }

    func select(seasonKey: String) async {
        guard selectedSeasonKey != seasonKey else { return }

        if boards[seasonKey] != nil {
            withAnimation(.snappy(duration: 0.3)) {
                selectedSeasonKey = seasonKey
            }
            prefetchPublicProfilesIfNeeded()
            return
        }

        selectedSeasonKey = seasonKey
        await loadSeason(seasonKey)
    }

    func retry() async {
        if let seasonKey = selectedSeasonKey, boards[seasonKey] == nil {
            await loadSeason(seasonKey)
            return
        }
        await fetchLeaderboard(trigger: entries.isEmpty ? .initial : .background)
    }

    private func loadSeason(_ seasonKey: String) async {
        isLoading = true
        errorMessage = nil

        fetchCycle += 1
        let cycle = fetchCycle

        do {
            let board = try await userService.fetchSeasonLeaderboard(seasonKey: seasonKey)
            guard fetchCycle == cycle else { return }
            withAnimation(.snappy(duration: 0.4)) {
                boards[seasonKey] = board
            }
        } catch {
            guard fetchCycle == cycle else { return }
            errorMessage = "Не удалось загрузить итоги сезона: \(error.localizedDescription)"
            print("Leaderboard season fetch error: \(error)")
        }

        withAnimation(.easeInOut(duration: 0.3)) {
            isLoading = false
        }
        prefetchPublicProfilesIfNeeded()
    }

    private func applyFetchResult(
        snapshot: LeaderboardSnapshot?,
        errorMessage: String?,
        animated: Bool
    ) {
        if let snapshot {
            let key = snapshot.board.season?.key ?? ""
            let hasChanges = boards[key] != snapshot.board || seasons != snapshot.seasons

            if hasChanges {
                if animated {
                    withAnimation(.snappy(duration: 0.4)) {
                        apply(snapshot: snapshot)
                    }
                } else {
                    let transaction = Transaction(animation: nil)
                    withTransaction(transaction) {
                        apply(snapshot: snapshot)
                    }
                }
            }

            LeaderboardCache.save(snapshot)
        }

        self.errorMessage = errorMessage

        prefetchPublicProfilesIfNeeded()
    }

    private func apply(snapshot: LeaderboardSnapshot) {
        seasons = snapshot.seasons

        guard let currentSeason = snapshot.board.season else {
            let fallbackKey = ""
            boards[fallbackKey] = snapshot.board
            selectedSeasonKey = fallbackKey
            return
        }

        boards[currentSeason.key] = snapshot.board

        let viewingArchive = selectedSeasonKey.flatMap { boards[$0]?.season?.is_closed } == true
        if !viewingArchive {
            selectedSeasonKey = currentSeason.key
        }
    }

    func prefetchPublicProfilesIfNeeded() {
        let userIds = Set(
            entries
                .map { $0.user_id.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )

        guard !userIds.isEmpty else { return }

        Task(priority: .utility) {
            await withTaskGroup(of: Void.self) { group in
                for userId in userIds {
                    group.addTask {
                        await PublicProfileCache.shared.prefetch(userId)
                    }
                }
            }
        }
    }

    func reloadFromCache() {
        boards = [:]
        seasons = []
        selectedSeasonKey = nil
        if let snapshot = LeaderboardCache.load() {
            apply(snapshot: snapshot)
        }
    }
}
