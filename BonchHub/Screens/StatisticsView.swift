import SwiftUI

struct StatisticsView: View {
    @StateObject private var serverStatusViewModel = ServerStatusViewModel()
    @StateObject private var appStatsViewModel = AppStatsViewModel()

    var body: some View {
        List {
            Section(footer: Text("Если у вас будет проблема с приложением, то сначала загляните сюда").font(.subheadline)) {
                statusRow(
                    title: "Сервер приложения",
                    health: serverStatusViewModel.statusResponse.map { ServiceHealth(status: $0.apiServer.status) },
                    message: nil,
                    isLoading: serverStatusViewModel.isLoading,
                    isServerDown: serverStatusViewModel.isServerDown
                )

                statusRow(
                    title: "sut.ru",
                    health: serverStatusViewModel.statusResponse?.sutRu.health,
                    message: serverStatusViewModel.statusResponse?.sutRu.message,
                    isLoading: serverStatusViewModel.isLoading,
                    isServerDown: serverStatusViewModel.isServerDown
                )

                statusRow(
                    title: "lk.sut.ru",
                    health: serverStatusViewModel.statusResponse?.lkSutRu.health,
                    message: serverStatusViewModel.statusResponse?.lkSutRu.message,
                    isLoading: serverStatusViewModel.isLoading,
                    isServerDown: serverStatusViewModel.isServerDown
                )
            }

            appStatsSection
        }
        .winterListBackground()
        .listStyle(.insetGrouped)
        .navigationTitle("Статистика")
        .navigationBarTitleDisplayMode(.large)
        .task {
            await loadIfNeeded()
        }
        .refreshable {
            await reloadAll()
        }
    }

    private func loadIfNeeded() async {
        async let servers: Void = loadServerStatusIfNeeded()
        async let stats: Void = loadAppStatsIfNeeded()
        _ = await (servers, stats)
    }

    private func loadServerStatusIfNeeded() async {
        guard serverStatusViewModel.statusResponse == nil,
              !serverStatusViewModel.isServerDown else { return }
        await serverStatusViewModel.fetchStatus()
    }

    private func loadAppStatsIfNeeded() async {
        guard appStatsViewModel.stats == nil, !appStatsViewModel.isUnavailable else { return }
        await appStatsViewModel.fetchStats()
    }

    private func reloadAll() async {
        async let servers: Void = serverStatusViewModel.fetchStatus()
        async let stats: Void = appStatsViewModel.fetchStats()
        _ = await (servers, stats)
    }

    @ViewBuilder
    private var appStatsSection: some View {
        Section {
            statsRow(title: "Установки", value: appStatsViewModel.stats?.uniqueInstallations)
            statsRow(title: "Зарегистрировано", value: appStatsViewModel.stats?.registeredUsers)
            averageRow(
                title: "В среднем за день",
                value: appStatsViewModel.stats?.averageDailyUsers,
                hasHistory: (appStatsViewModel.stats?.dailySampleDays ?? 0) > 0
            )
            averageRow(
                title: "В среднем за неделю",
                value: appStatsViewModel.stats?.averageWeeklyUsers,
                hasHistory: (appStatsViewModel.stats?.weeklySampleWeeks ?? 0) > 0
            )
            onlineRow
        } header: {
            Text("Статистика приложения")
        } footer: {
            Text(appStatsFooter).font(.subheadline)
        }
    }

    @ViewBuilder
    private func statsRow(title: String, value: Int?) -> some View {
        statsRow(title: title) {
            if let value {
                Text(value.formatted(.number))
                    .font(.subheadline)
                    .bold()
                    .foregroundStyle(.primary)
            }
        }
    }

    @ViewBuilder
    private func averageRow(title: String, value: Double?, hasHistory: Bool) -> some View {
        statsRow(title: title) {
            if let value, hasHistory {
                Text(value.formatted(.number.precision(.fractionLength(0))))
                    .font(.subheadline)
                    .bold()
                    .foregroundStyle(.primary)
            } else {
                Text("накапливается")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var onlineRow: some View {
        statsRow(title: "Сейчас онлайн") {
            if let onlineUsers = appStatsViewModel.stats?.onlineUsers {
                HStack(spacing: 6) {
                    Circle()
                        .fill(onlineUsers > 0 ? Color.green : Color.gray)
                        .frame(width: 8, height: 8)

                    Text(onlineUsers.formatted(.number))
                        .foregroundStyle(onlineUsers > 0 ? Color.green : Color.secondary)
                        .font(.subheadline)
                        .bold()
                }
            }
        }
    }

    @ViewBuilder
    private func statsRow<Value: View>(
        title: String,
        @ViewBuilder value: () -> Value
    ) -> some View {
        HStack {
            Text(title)
                .font(.body)

            Spacer()

            if appStatsViewModel.isLoading && appStatsViewModel.stats == nil {
                ProgressView()
                    .transition(.opacity.animation(.easeInOut))
            } else if appStatsViewModel.isUnavailable {
                Text("недоступно")
                    .foregroundStyle(.secondary)
                    .font(.subheadline)
                    .transition(.opacity.animation(.easeInOut))
            } else {
                value()
                    .transition(.opacity.animation(.easeInOut))
            }
        }
        .padding(.vertical, 4)
        .animation(.default, value: appStatsViewModel.isLoading)
        .animation(.default, value: appStatsViewModel.isUnavailable)
    }

    private var appStatsFooter: String {
        guard let stats = appStatsViewModel.stats else {
            return "Средние считаются по полным дням и неделям — сегодняшний день ещё не закончился и в них не входит."
        }

        let days = min(stats.dailySampleDays, stats.dailyWindowDays)
        let weeks = min(stats.weeklySampleWeeks, stats.weeklyWindowWeeks)

        guard days > 0 || weeks > 0 else {
            return "Средние появятся, когда накопится статистика хотя бы за один полный день."
        }

        return "Средние — за последние \(days) \(RussianPlural.form(days, "день", "дня", "дней")) и \(weeks) \(RussianPlural.form(weeks, "неделю", "недели", "недель")). Текущие сутки и неделя в них не входят."
    }

    @ViewBuilder
    private func statusRow(title: String, health: ServiceHealth?, message: String?,
                           isLoading: Bool, isServerDown: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
        HStack {
            Text(title)
                .font(.body)

            Spacer()

            if isLoading {
                ProgressView()
                    .transition(.opacity.animation(.easeInOut))
            } else if isServerDown {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 8, height: 8)

                    Text("Недоступен")
                        .foregroundColor(.red)
                        .font(.subheadline)
                        .bold()
                }
                .transition(.opacity.animation(.easeInOut))
            } else if let health = health {
                let look = statusLook(health)

                HStack(spacing: 6) {
                    Circle()
                        .fill(look.color)
                        .frame(width: 8, height: 8)

                    Text(look.text)
                        .foregroundColor(look.color)
                        .font(.subheadline)
                        .bold()
                }
                .transition(.opacity.animation(.easeInOut))
            } else {
                Text("Ожидание...")
                    .foregroundColor(.gray)
                    .font(.subheadline)
            }
        }
            if !isLoading, !isServerDown, let health, health != .online,
               let message, !message.isEmpty {
                Text(message)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
        .animation(.default, value: isLoading)
        .animation(.default, value: isServerDown)
        .animation(.default, value: health)
    }

    private func statusLook(_ health: ServiceHealth) -> (text: String, color: Color) {
        switch health {
        case .online: return ("Доступен", .green)
        case .delayed: return ("С задержкой", .orange)
        case .down: return ("Недоступен", .red)
        case .unknown: return ("Проверяется", .gray)
        }
    }
}
