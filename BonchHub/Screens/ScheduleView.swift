import SwiftUI

struct ScheduleTabRoot: View {
    let viewModel: ScheduleViewModel

    var body: some View {
        ScheduleView(viewModel: viewModel)
    }
}

struct ScheduleView: View {
    @ObservedObject var viewModel: ScheduleViewModel
    @ObservedObject private var hiddenLessons = HiddenLessonsStore.shared
    @EnvironmentObject private var announcementsStore: AnnouncementsStore
    @State private var showDays = ScheduleViewModel.hasShownDayEntranceAnimation
    @State private var autoRefreshStartupTask: Task<Void, Never>?
    @State private var openedGroupPost: GroupPost?
    @State private var headerBottom: CGFloat = 0
    @AppStorage("isAnimationsEnabled") private var isAnimationsEnabled: Bool = true
    @AppStorage(ScheduleLayout.storageKey) private var layout: ScheduleLayout = .day
    @AppStorage(ScheduleFreeDaySkipping.storageKey) private var skipsFreeDays = false
    @AppStorage(SnowSettings.storageKey) private var isSnowEnabled = true

    private let dayEntranceXOffset: CGFloat = -120
    private let dayEntranceYOffset: CGFloat = -UIScreen.main.bounds.height * 0.45

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScheduleHeaderView(
                    weekCaption: viewModel.currentWeekCaption,
                    currentDate: viewModel.referenceDate,
                    onDateSelected: { date in
                        viewModel.selectDate(date)
                    },
                    currentGroupName: viewModel.selectedGroup?.group_name,
                    currentGroupId: viewModel.selectedGroup?.group_id,
                    availableGroups: viewModel.availableGroups,
                    favoriteGroups: viewModel.favoriteGroups,
                    recentGroups: viewModel.recentGroups,
                    onGroupSelected: { group in
                        withAnimation(.easeInOut(duration: 0.25)) {
                            viewModel.selectGroup(group)
                            viewModel.weekTransitionID = UUID()
                        }
                    },
                    onFavoriteToggled: { group in
                        viewModel.toggleFavorite(group)
                    },
                    isGroupSelectionPresented: $viewModel.isGroupSelectionPresented,
                    isGroupSelected: viewModel.selectedGroup != nil,
                    isChangesPresented: $viewModel.isChangesPresented,
                    layout: $layout,
                    comparison: viewModel.comparison
                )

                WeekSlideTransitionView(
                    transitionID: viewModel.weekTransitionID,
                    direction: viewModel.transitionDirection,
                    isAnimationEnabled: isAnimationsEnabled,
                    clipsToBounds: false
                ) {
                    daysHeaderView
                }
                .frame(height: 86)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .global).maxY.rounded()
                } action: { bottom in
                    headerBottom = bottom
                }
                
                if announcementsStore.current != nil || !GroupBoardStore.shared.bannerAnnouncements.isEmpty {
                    AnnouncementBannerHost(store: announcementsStore, compact: true) { post in
                        openedGroupPost = post
                    }
                }

                WeekSlideTransitionView(
                    transitionID: viewModel.contentTransitionID,
                    direction: viewModel.transitionDirection,
                    isAnimationEnabled: isAnimationsEnabled
                ) {
                    switch layout {
                    case .day:
                        dayPagerView
                    case .week:
                        weekTimelineView
                    }
                }
                .frame(maxHeight: .infinity)
            }
            .background { screenBackground }
            .navigationBarHidden(true)
            .onChange(of: viewModel.weekTransitionID) { _, _ in
                WinterWeather.shared.gust(towardLeading: viewModel.transitionDirection == .trailing)
            }
            .alert("Ошибка", isPresented: Binding<Bool>(
                get: { viewModel.errorMessage != nil },
                set: { _ in viewModel.errorMessage = nil }
            )) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(viewModel.errorMessage ?? "Возникла ошибка сети.")
            }
            .sheet(item: $openedGroupPost) { post in
                GroupAnnouncementSheet(postID: post.id, fallback: post) { day in
                    viewModel.jumpToDate(day)
                }
            }
            .onAppear {
                startScreenAutoRefreshAfterInitialEntrance()
            }
            .onDisappear {
                autoRefreshStartupTask?.cancel()
                autoRefreshStartupTask = nil
                viewModel.stopScreenAutoRefresh()
            }
        }
    }

    private var screenBackground: some View {
        ZStack(alignment: .top) {
            WinterBackdrop(
                mood: .scene,
                base: .systemBackground,
                isLush: isSelectedDayFree,
                groundY: headerBottom > 0 ? headerBottom : nil
            )
            if !isWinter {
                Color(UIColor.secondarySystemBackground)
                    .frame(height: headerBottom)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private var isWinter: Bool {
        isSnowEnabled && SnowSettings.isAvailable
    }

    private var isSelectedDayFree: Bool {
        guard layout == .day, !viewModel.isLoading, !viewModel.isDisplayedWeekNotCollected else { return false }
        return currentDaySnapshots
            .first { Calendar.currentRu.isDate($0.date, inSameDayAs: viewModel.selectedDate) }?
            .lessons.isEmpty ?? false
    }

    private func shakeSnowOffDay(at index: Int, of count: Int) {
        guard count > 0, headerBottom > 0 else { return }
        let side: CGFloat = 42
        let width = (UIScreen.main.bounds.width - 2 * side) / CGFloat(count)
        WinterWeather.shared.puff(
            at: CGPoint(x: side + width * (CGFloat(index) + 0.5), y: headerBottom - 44),
            spread: width * 0.8
        )
    }

    private var daysHeaderView: some View {
        let daySnapshots = currentDaySnapshots

        return VStack(spacing: 0) {
            HStack(spacing: 7) {
                Button(action: {
                    viewModel.changeWeek(by: -1)
                }) {
                    Image(systemName: "chevron.left")
                        .font(.title3)
                        .foregroundColor(.blue)
                        .frame(width: 30, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(HapticScaleButtonStyle())
                .offset(y: -10)
                
                ForEach(Array(daySnapshots.enumerated()), id: \.element.date) { index, snapshot in
                    DayButton(
                        date: snapshot.date,
                        isSelected: isDayButtonHighlighted(snapshot.date),
                        hasExams: snapshot.lessons.contains { $0.type.isAssessment && !hiddenLessons.isHidden($0) },
                        hasLessons: snapshot.lessons.contains { !hiddenLessons.isHidden($0) }
                    ) {
                        shakeSnowOffDay(at: index, of: daySnapshots.count)
                        if layout == .week {
                            openDay(snapshot.date)
                        } else {
                            viewModel.selectDate(snapshot.date)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        ComparisonDayMarker(
                            store: viewModel.comparison,
                            date: snapshot.date,
                            own: viewModel.selectedGroup,
                            ownLessons: snapshot.lessons
                        )
                        .offset(y: 8)
                    }
                    .offset(
                        x: showDays ? 0 : dayEntranceXOffset,
                        y: showDays ? 0 : dayEntranceYOffset
                    )
                    .opacity(showDays ? 1 : 0)
                    .scaleEffect(showDays ? 1 : 0.8)
                    .animation(
                        isAnimationsEnabled ? .spring(response: 0.5, dampingFraction: 0.7).delay(Double(index) * 0.05) : nil,
                        value: showDays
                    )
                }
                
                Button(action: {
                    viewModel.changeWeek(by: 1)
                }) {
                    Image(systemName: "chevron.right")
                        .font(.title3)
                        .foregroundColor(.blue)
                        .frame(width: 30, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(HapticScaleButtonStyle())
                .offset(y: -9)
            }
            .padding(.horizontal, 5)
            .padding(.bottom, 15)
        }
        .onAppear {
            if !showDays {
                if isAnimationsEnabled {
                    withAnimation {
                        showDays = true
                    }
                } else {
                    showDays = true
                }
                ScheduleViewModel.hasShownDayEntranceAnimation = true
            }
        }
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 30, coordinateSpace: .local)
                .onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    
                    if value.translation.width < 0 {
                        viewModel.changeWeek(by: 1)
                    } else if value.translation.width > 0 {
                        viewModel.changeWeek(by: -1)
                    }
                }
        )
    }
    
    private func isDayButtonHighlighted(_ date: Date) -> Bool {
        switch layout {
        case .day:
            return Calendar.currentRu.isDate(date, inSameDayAs: viewModel.selectedDate)
        case .week:
            return Calendar.currentRu.isDateInToday(date)
        }
    }

    private var weekTimelineView: some View {
        ScheduleWeekView(
            days: currentDaySnapshots,
            nextLessonId: viewModel.nextLessonId,
            attendanceStates: viewModel.attendanceStateByLessonID,
            isLoading: viewModel.isLoading,
            isWeekNotCollected: viewModel.isDisplayedWeekNotCollected,
            animationsEnabled: isAnimationsEnabled,
            viewModel: viewModel,
            onWeekSwipe: { offset in
                viewModel.changeWeek(by: offset)
            },
            onOpenDay: { day in
                openDay(day)
            }
        )
    }

    private func openDay(_ day: Date) {
        viewModel.selectDate(day)
        layout = .day
    }

    private var dayPagerView: some View {
        let daySnapshots = pagerDaySnapshots
        let nextLessonId = viewModel.nextLessonId
        let attendanceStates = viewModel.attendanceStateByLessonID
        let isWeekNotCollected = viewModel.isDisplayedWeekNotCollected

        let weekPages = daySnapshots.map { snapshot in
            let isCurrentDate = Calendar.currentRu.isDate(snapshot.date, inSameDayAs: viewModel.selectedDate)

            return LessonListView(
                date: snapshot.date,
                lessons: snapshot.lessons,
                nextLessonId: nextLessonId,
                attendanceStates: attendanceStates,
                isLoading: viewModel.isLoading,
                isWeekNotCollected: isWeekNotCollected,
                isEntranceCandidateDay: isCurrentDate,
                animationsEnabled: isAnimationsEnabled,
                viewModel: viewModel
            )
            .id(snapshot.date)
        }
        
        let selectionBinding = Binding<Int>(
            get: {
                daySnapshots.firstIndex {
                    Calendar.currentRu.isDate($0.date, inSameDayAs: viewModel.selectedDate)
                } ?? 0
            },
            set: { index in
                guard daySnapshots.indices.contains(index) else { return }
                viewModel.selectDateFromPager(daySnapshots[index].date)
            }
        )
        
        return PageableCollectionView(
            pages: weekPages,
            currentPage: selectionBinding,
            onPassthroughLeading: {
                viewModel.changeWeek(by: -1, landingOn: .last, skipsFreeDays: skipsFreeDays)
            },
            onPassthroughTrailing: {
                viewModel.changeWeek(by: 1, landingOn: .first, skipsFreeDays: skipsFreeDays)
            },
            freezesExternalPageChanges: viewModel.isWeekPageSelectionLocked,
            layoutKey: daySnapshots.map { Calendar.currentRu.component(.weekday, from: $0.date) }
        )
    }

    private var pagerDaySnapshots: [ScheduleDaySnapshot] {
        let all = currentDaySnapshots
        guard skipsFreeDays else { return all }

        let calendar = Calendar.currentRu
        let hasLessons: (ScheduleDaySnapshot) -> Bool = { snapshot in
            snapshot.lessons.contains { !hiddenLessons.isHidden($0) }
        }
        guard all.contains(where: hasLessons) else { return all }

        let pinned = viewModel.pinnedScheduleDay
        return all.filter { snapshot in
            hasLessons(snapshot)
                || calendar.isDate(snapshot.date, inSameDayAs: viewModel.selectedDate)
                || pinned.map { calendar.isDate(snapshot.date, inSameDayAs: $0) } == true
        }
    }

    private var currentDaySnapshots: [ScheduleDaySnapshot] {
        let cachedSnapshots = viewModel.currentWeekDaySnapshots
        guard !cachedSnapshots.isEmpty else {
            return viewModel.currentWeekDates.map { date in
                let lessons = viewModel.lessons(for: date)
                return ScheduleDaySnapshot(
                    date: Calendar.currentRu.startOfDay(for: date),
                    lessons: lessons,
                    hasExams: lessons.contains { $0.type.isAssessment },
                    hasLessons: !lessons.isEmpty
                )
            }
        }

        return cachedSnapshots
    }

    private func startScreenAutoRefreshAfterInitialEntrance() {
        autoRefreshStartupTask?.cancel()

        guard !ScheduleViewModel.hasFinishedInitialEntrance else {
            viewModel.startScreenAutoRefresh()
            return
        }

        autoRefreshStartupTask = Task { @MainActor in
            await waitForInitialEntranceOrTimeout()
            try? await Task.sleep(for: .milliseconds(16))
            guard !Task.isCancelled else { return }
            viewModel.startScreenAutoRefresh()
        }
    }

    private func waitForInitialEntranceOrTimeout() async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                for await _ in NotificationCenter.default.notifications(named: .scheduleInitialEntranceAnimationDidFinish) {
                    return
                }
            }
            group.addTask {
                try? await Task.sleep(for: .milliseconds(2200))
            }

            await group.next()
            group.cancelAll()
        }
    }
}
