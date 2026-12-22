import Foundation

nonisolated struct LeaderboardSnapshot: Codable, Equatable {
    let board: AbsenceLeaderboardResponse
    let seasons: [LeaderboardSeasonSummary]
}

enum LeaderboardCache {
    private static let fileManager = FileManager.default

    private static var cacheFileURL: URL? {
        fileManager.urls(for: .cachesDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("leaderboard_cache_v2_\(DemoModeStore.cacheNamespace).json")
    }

    static func save(_ snapshot: LeaderboardSnapshot) {
        guard let url = cacheFileURL else { return }
        do {
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: url, options: .atomic)
        } catch {
            print("[LeaderboardCache] Failed to save: \(error)")
        }
    }

    static func load() -> LeaderboardSnapshot? {
        if DemoModeStore.isEnabled {
            return LeaderboardSnapshot(
                board: DemoDataFactory.leaderboard(),
                seasons: DemoDataFactory.leaderboardSeasons()
            )
        }

        guard let url = cacheFileURL, fileManager.fileExists(atPath: url.path) else { return nil }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(LeaderboardSnapshot.self, from: data)
        } catch {
            print("[LeaderboardCache] Failed to load: \(error)")
            return nil
        }
    }
}

extension LeaderboardCache {
    @MainActor
    static func prewarmCache() {
        Task {
            do {
                let service = UserService()
                async let board = service.fetchAbsencesLeaderboard()
                async let seasons = service.fetchLeaderboardSeasons()
                Self.save(LeaderboardSnapshot(board: try await board, seasons: try await seasons))
            } catch {
                print("[LeaderboardCache] Prewarm failed, will retry later: \(error)")
            }
        }
    }
}
