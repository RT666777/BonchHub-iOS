import SwiftUI

struct LeaderboardView: View {
    @State private var viewModel = LeaderboardViewModel()
    @State private var selectedProfileRoute: LeaderboardProfileRoute?
    @State private var activeReportContext: ReportContext?
    @State private var reportSuccessMessage = "Спасибо, профиль будет проверен модерацией."
    @State private var showReportSuccess = false
    @State private var loadedDemoMode: Bool?
    @State private var openingProfileUserId: String?
    @AppStorage("isDemoModeEnabled") private var isDemoMode = false
    
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if viewModel.isLoading && viewModel.entries.isEmpty {
                    stateSection {
                        ProgressView("Загрузка рейтинга...")
                            .padding(.vertical, 40)
                    }
                } else if let error = viewModel.errorMessage {
                    stateSection {
                        ContentUnavailableView {
                            Label("Ошибка загрузки", systemImage: "exclamationmark.triangle")
                        } description: {
                            Text(error)
                        } actions: {
                            Button("Повторить") {
                                Task { await viewModel.retry() }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(.vertical, 20)
                    }
                } else if !viewModel.isLoading && viewModel.entries.isEmpty {
                    stateSection {
                        ContentUnavailableView(
                            emptyStateTitle,
                            systemImage: "person.fill",
                            description: Text(emptyStateDescription)
                        )
                        .padding(.vertical, 20)
                    }
                } else {
                    contentRows
                }
            }
        }
        .winterBackground()
        .statusDetailPresentation()
        .refreshable {
            await viewModel.fetchLeaderboard(trigger: .pullToRefresh)
        }
        .navigationTitle("Лидерборд")
        .toolbar {
            if viewModel.hasArchive {
                ToolbarItem(placement: .topBarTrailing) {
                    seasonMenu
                }
            }
        }
        .navigationDestination(item: $selectedProfileRoute) { route in
            PublicProfileView(userId: route.userId, initialProfile: route.initialProfile)
        }
        .sheet(item: $activeReportContext) { context in
            ReportSheet(context: context) { _ in
                reportSuccessMessage = context.successMessage
                showReportSuccess = true
            }
        }
        .alert("Жалоба отправлена", isPresented: $showReportSuccess) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(reportSuccessMessage)
        }
        .task(id: isDemoMode) {
            guard loadedDemoMode != isDemoMode else { return }
            let isFirstRun = loadedDemoMode == nil
            loadedDemoMode = isDemoMode
            if !isFirstRun {
                viewModel.reloadFromCache()
            }
            viewModel.prefetchPublicProfilesIfNeeded()
            let trigger: LeaderboardViewModel.FetchTrigger = viewModel.entries.isEmpty ? .initial : .background
            await viewModel.fetchLeaderboard(trigger: trigger)
        }
    }

    private var seasonMenu: some View {
        Menu {
            ForEach(viewModel.seasons) { summary in
                Button {
                    Task { await viewModel.select(seasonKey: summary.season.key) }
                } label: {
                    if summary.season.key == viewModel.selectedSeasonKey {
                        Label(seasonMenuTitle(for: summary), systemImage: "checkmark")
                    } else {
                        Text(seasonMenuTitle(for: summary))
                    }
                }
            }
        } label: {
            Label(viewModel.season?.title ?? "Сезон", systemImage: "clock.arrow.circlepath")
                .labelStyle(.titleAndIcon)
                .font(.subheadline)
        }
        .disabled(viewModel.seasons.isEmpty)
    }

    private func seasonMenuTitle(for summary: LeaderboardSeasonSummary) -> String {
        summary.season.is_current ? "Текущий сезон · \(summary.season.title)" : "Сезон \(summary.season.title)"
    }

    private func seasonHeadline(for season: LeaderboardSeason) -> String {
        if season.is_current {
            return "Сезон \(season.title) · идёт до \(Self.formatted(season.ends_on))"
        }
        return "Итоги сезона \(season.title) · \(Self.formatted(season.starts_on)) — \(Self.formatted(season.ends_on))"
    }

    private var headerDescription: String {
        if viewModel.isViewingArchive {
            return "Итоговая таблица закрытого сезона. Первое место получило значок «Топ-1 по прогулам» — он виден рядом с именем до конца текущего сезона."
        }
        return "Топ-30 людей по непосещениям ВУЗа. Берите пример. Тут отображаются только те, кто хотя бы раз заходил в дневник."
    }

    private var footerText: String {
        if viewModel.isViewingArchive {
            return "Результаты сезона зафиксированы 1 сентября и больше не меняются."
        }
        return "Счёт обнуляется 1 сентября: прошлый сезон уезжает в архив, а его победитель получает значок рядом с именем. Отключить отображение себя можно в настройках -> приватность."
    }

    private var emptyStateTitle: String {
        viewModel.isViewingArchive ? "Итогов нет" : "Сезон только начался"
    }

    private var emptyStateDescription: String {
        if viewModel.isViewingArchive {
            return "За этот сезон таблица не сохранилась."
        }
        if viewModel.hasArchive {
            return "Пропусков в новом сезоне ещё никто не набрал. Итоги прошлого сезона — в списке сезонов справа сверху."
        }
        return "Здесь появятся лидеры по пропускам."
    }

    private static func formatted(_ isoDate: String) -> String {
        guard let date = isoDateFormatter.date(from: isoDate) else { return isoDate }
        return displayDateFormatter.string(from: date)
    }

    private static let isoDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Europe/Moscow")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let displayDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = TimeZone(identifier: "Europe/Moscow")
        formatter.setLocalizedDateFormatFromTemplate("d MMMM")
        return formatter
    }()

    @ViewBuilder
    private var contentRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                if let season = viewModel.season {
                    Text(seasonHeadline(for: season))
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                }

                Text(headerDescription)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 8)

            VStack(spacing: 0) {
                ForEach(Array(viewModel.entries.enumerated()), id: \.element.id) { index, entry in
                    leaderboardRow(for: entry)

                    if index < viewModel.entries.count - 1 {
                        Divider()
                            .padding(.leading, 88)
                    }
                }
            }
            .background(Color(UIColor.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .padding(.horizontal, 16)
            .padding(.vertical, 4)

            Text(footerText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 10)
        }
    }
    
    @ViewBuilder
    private func leaderboardRow(for entry: AbsenceLeaderboardEntry) -> some View {
        let trimmedUserId = entry.user_id.trimmingCharacters(in: .whitespacesAndNewlines)
        let isReportable = !trimmedUserId.isEmpty

        if isReportable {
            Button {
                Task {
                    await openProfile(userId: trimmedUserId)
                }
            } label: {
                LeaderboardRowView(entry: entry)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(openingProfileUserId == trimmedUserId)
            .contextMenu {
                Button(role: .destructive) {
                    activeReportContext = makeLeaderboardProfileReportContext(for: entry)
                } label: {
                    Label("Пожаловаться", systemImage: "exclamationmark.bubble")
                }
            }
        } else {
            LeaderboardRowView(entry: entry)
                .padding(.vertical, 10)
                .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private func stateSection<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.vertical, 40)
    }

    @MainActor
    private func openProfile(userId: String) async {
        guard openingProfileUserId == nil else { return }

        openingProfileUserId = userId
        defer { openingProfileUserId = nil }

        selectedProfileRoute = LeaderboardProfileRoute(
            userId: userId,
            initialProfile: await PublicProfileCache.shared.get(userId)
        )
    }

    private func makeLeaderboardProfileReportContext(for entry: AbsenceLeaderboardEntry) -> ReportContext {
        let displayName = "\(entry.first_name) \(entry.last_name)"
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return ReportContext(
            subject: "Жалоба на профиль пользователя",
            locationType: "profile",
            locationId: entry.user_id,
            metadata: [
                "profile_user_id": .string(entry.user_id),
                "display_name": .string(displayName),
                "first_name": .string(entry.first_name),
                "last_name": .string(entry.last_name),
                "leaderboard_rank": .number(Double(entry.rank)),
                "absences_count": .number(Double(entry.absences_count)),
                "screen": .string("absence_leaderboard")
            ],
            descriptionPlaceholder: "Опишите, что не так с этим профилем...",
            footerText: "Жалоба отправит профиль из лидерборда на проверку модерацией.",
            successMessage: "Спасибо, профиль будет проверен модерацией."
        )
    }
}

private struct LeaderboardProfileRoute: Identifiable, Hashable {
    var id: String { userId }
    let userId: String
    let initialProfile: PublicUserResponse?

    static func == (lhs: LeaderboardProfileRoute, rhs: LeaderboardProfileRoute) -> Bool {
        lhs.userId == rhs.userId
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(userId)
    }
}

struct LeaderboardRowView: View {
    let entry: AbsenceLeaderboardEntry
    
    private var fullName: String {
        "\(entry.first_name) \(entry.last_name)".trimmingCharacters(in: .whitespaces)
    }
    
    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                Text("#")
                    .font(.headline)
                Text(String(entry.rank))
                    .font(.headline)
                    .monospacedDigit()
            }
            .foregroundStyle(rankColor(for: entry.rank))
            .lineLimit(1)
            .frame(width: 38, alignment: .leading)
            
            AvatarView(
                url: entry.avatar_url,
                name: "\(entry.first_name) \(entry.last_name)",
                size: 40
            )
            
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(fullName)
                        .font(.body)
                        .fontWeight(.medium)
                        .lineLimit(1)
                        .layoutPriority(1)
                        .goldShimmer(isActive: entry.rank == 1)
                    
                    if let emojiId = entry.emoji_id, !emojiId.isEmpty {
                        TappableStatusEmoji(
                            emojiUrlString: emojiURL(for: emojiId),
                            roleName: nil
                        )
                    }

                    UserBadgesRow(badges: entry.badges, ownerUserId: entry.user_id)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            
            Text("\(entry.absences_count)")
                .font(.headline)
                .foregroundStyle(.red)
                .monospacedDigit()
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 6)
    }
    
    private func rankColor(for rank: Int) -> Color {
        switch rank {
        case 1: return .yellow
        case 2: return .accentColor
        case 3: return .brown
        default: return .secondary
        }
    }
}

struct BaseGoldState {
    var progress: Double = 0.0
}

extension View {
    @ViewBuilder
    func goldShimmer(isActive: Bool) -> some View {
        if isActive {
            let baseColor = Color(red: 0.96, green: 0.76, blue: 0.12)
            let brightColor = Color(red: 0.96, green: 0.88, blue: 0.41)
            
            self
                .foregroundStyle(.clear)
                
                .overlay(alignment: .leading) {
                    GeometryReader { geo in
                        LinearGradient(
                            stops: [
                                .init(color: baseColor, location: 0.0),
                                .init(color: brightColor, location: 0.25),
                                .init(color: baseColor, location: 0.5),
                                .init(color: brightColor, location: 0.75),
                                .init(color: baseColor, location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: geo.size.width * 2)
                        .keyframeAnimator(initialValue: BaseGoldState(), repeating: true) { view, state in
                            view.offset(x: -geo.size.width * (1.0 - state.progress))
                        } keyframes: { _ in
                            KeyframeTrack(\.progress) {
                                LinearKeyframe(1.0, duration: 5.0)
                            }
                        }
                    }
                    .mask(self)
                }
        } else {
            self
        }
    }
}
