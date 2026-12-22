import Foundation
import Combine

@MainActor
final class AppStatsViewModel: ObservableObject {
    @Published var isLoading = false
    @Published var stats: AppStatsResponse?
    @Published var isUnavailable = false

    func fetchStats() async {
        guard !isLoading else { return }

        isLoading = true
        isUnavailable = false

        if DemoModeStore.isEnabled {
            stats = Self.demoStats
            isLoading = false
            return
        }

        do {
            let emptyBody: EmptyBody? = nil

            let response: AppStatsResponse = try await APIClient.shared.performRequest(
                endpoint: "app_stats",
                method: "GET",
                body: emptyBody,
                timeoutInterval: 5.0
            )

            stats = response
            isUnavailable = false
        } catch {
            guard !error.isCancellation else {
                isLoading = false
                return
            }

            print("Ошибка загрузки статистики приложения: \(error.localizedDescription)")
            stats = nil
            isUnavailable = true
        }

        isLoading = false
    }

    private static let demoStats = AppStatsResponse(
        uniqueInstallations: 2480,
        registeredUsers: 1315,
        averageDailyUsers: 412.5,
        averageWeeklyUsers: 1080.0,
        onlineUsers: 37,
        dailyWindowDays: 30,
        weeklyWindowWeeks: 8,
        dailySampleDays: 30,
        weeklySampleWeeks: 8
    )
}
