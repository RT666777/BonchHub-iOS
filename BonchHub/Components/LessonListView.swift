import SwiftUI
import UIKit
import Combine

extension Notification.Name {
    nonisolated static let scheduleInitialEntranceAnimationDidFinish = Notification.Name("scheduleInitialEntranceAnimationDidFinish")
    nonisolated static let lessonNoteDidChange = Notification.Name("lessonNoteDidChange")
}

struct LessonListView: View {
    let date: Date
    let lessons: [Lesson]
    let nextLessonId: String?
    let attendanceStates: [String: LessonAttendanceState]
    let isLoading: Bool
    let isWeekNotCollected: Bool

    let viewModel: ScheduleViewModel

    let isEntranceCandidateDay: Bool
    let animationsEnabled: Bool

    @ObservedObject private var courseProgress = SemesterProgressStore.shared
    @ObservedObject private var comparison: ScheduleComparisonStore
    @ObservedObject private var hiddenLessons = HiddenLessonsStore.shared
    @ObservedObject private var automarkSkips = AutomarkSkipStore.shared
    @State private var isHiddenGroupExpanded = false
    @State private var undoHiddenRule: HiddenLessonRule?

    @State private var selectedLesson: Lesson?
    @State private var noteRefreshToken: Int = 0
    @State private var showsLoadingIndicator: Bool = false
    @State private var entrancePhase: ScheduleEntrancePhase
    @State private var scrollRestorer: DayScrollRestorer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        date: Date,
        lessons: [Lesson],
        nextLessonId: String?,
        attendanceStates: [String: LessonAttendanceState],
        isLoading: Bool,
        isWeekNotCollected: Bool = false,
        isEntranceCandidateDay: Bool = false,
        animationsEnabled: Bool = true,
        viewModel: ScheduleViewModel
    ) {
        self.date = date
        self.lessons = lessons
        self.nextLessonId = nextLessonId
        self.attendanceStates = attendanceStates
        self.isLoading = isLoading
        self.isWeekNotCollected = isWeekNotCollected
        self.isEntranceCandidateDay = isEntranceCandidateDay
        self.animationsEnabled = animationsEnabled
        self.viewModel = viewModel
        _comparison = ObservedObject(wrappedValue: viewModel.comparison)
        _entrancePhase = State(initialValue: viewModel.entrancePhase.scoped(to: date, calendar: .currentRu))
        let savedOffset = viewModel.dayScrollOffsets[Calendar.currentRu.startOfDay(for: date)] ?? 0
        _scrollRestorer = State(initialValue: DayScrollRestorer(pendingOffset: savedOffset > 0 ? savedOffset : nil))
    }

    private let loadingIndicatorDelayMilliseconds = 250
    
    private var emptyStateMessage: String {
        let weekday = Calendar.currentRu.component(.weekday, from: date)
        
        switch weekday {
        case 2: return "В понедельник пар нет"
        case 3: return "Во вторник пар нет"
        case 4: return "В среду пар нет"
        case 5: return "В четверг пар нет"
        case 6: return "В пятницу пар нет"
        case 7: return "В субботу пар нет"
        case 1: return "В воскресенье пар нет"
        default: return "В этот день пар нет"
        }
    }
    
    var body: some View {
        List {
            DayScrollViewFinder { [scrollRestorer] scrollView in
                scrollRestorer.scrollView = scrollView
                scrollRestorer.restoreIfReady()
            }
            .frame(height: 0)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .accessibilityHidden(true)

            if lessons.isEmpty {
                if isLoading {
                    VStack(spacing: 12) {
                        if showsLoadingIndicator {
                            ProgressView()
                            Text("Загружаем расписание")
                                .font(.subheadline)
                                .foregroundColor(.gray)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.top, 60)
                    .transition(.opacity)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else if isWeekNotCollected {
                    VStack(spacing: 12) {
                        Image(systemName: "calendar.badge.clock")
                            .font(.system(size: 50))
                            .foregroundColor(.gray.opacity(0.5))
                            .padding(.bottom, 8)

                        Text("Расписание на эту неделю ещё не загружено")
                            .font(.headline)
                            .foregroundColor(.gray)

                        Text("Оно появится здесь само, как только мы его получим")
                            .font(.subheadline)
                            .foregroundColor(.gray)
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.top, 60)
                    .accessibilityElement(children: .combine)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else if let timeline, !timeline.sections.isEmpty {
                    comparisonRows(timeline, entranceRows: .static, showsBadges: true, badgeRevealAnimation: nil)
                } else {
                    dayOffState(isEmptyForEveryone: timeline?.isEmptyForEveryone == true)
                }
            } else {
                let entranceRows = entrancePhase.rows(for: date, calendar: .currentRu)
                let showsBadges = entrancePhase.showsBadges(for: date, calendar: .currentRu)
                let badgeRevealAnimation = entrancePhase.badgeRevealAnimation(renderedAt: Date())
                if let timeline {
                    comparisonRows(
                        timeline,
                        entranceRows: entranceRows,
                        showsBadges: showsBadges,
                        badgeRevealAnimation: badgeRevealAnimation
                    )
                } else if !isHiddenGroupExpanded && lessons.allSatisfy({ hiddenLessons.isHidden($0) }) {
                    if hiddenLessons.showsHiddenInSchedule {
                        hiddenLessonsHeaderRow(index: 0, entranceRows: entranceRows, showsBadges: showsBadges)
                    }
                    dayOffState(isEmptyForEveryone: false)
                } else {
                    ForEach(dayRows) { row in
                        switch row.kind {
                        case .card(let isHidden):
                            lessonRow(
                                lessons[row.index],
                                index: row.index,
                                isHidden: isHidden,
                                entranceRows: entranceRows,
                                showsBadges: showsBadges,
                                badgeRevealAnimation: badgeRevealAnimation
                            )
                        case .hiddenHeader:
                            hiddenLessonsHeaderRow(
                                index: row.index,
                                entranceRows: entranceRows,
                                showsBadges: showsBadges
                            )
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .onScrollGeometryChange(for: DayScrollGeometry.self) { geometry in
            DayScrollGeometry(
                offset: geometry.contentOffset.y + geometry.contentInsets.top,
                contentHeight: geometry.contentSize.height
            )
        } action: { _, geometry in
            if geometry.offset < -40 { WinterWeather.shared.shakeGround() }
            guard scrollRestorer.pendingOffset == nil else {
                scrollRestorer.restoreIfReady()
                return
            }
            viewModel.dayScrollOffsets[Calendar.currentRu.startOfDay(for: date)] = max(0, geometry.offset)
        }
        .listSectionSpacing(.custom(0))
        .environment(\.defaultMinListHeaderHeight, 0)
        .environment(\.defaultMinListRowHeight, 0)
        .task(id: isLoading) {
            guard isLoading else {
                showsLoadingIndicator = false
                return
            }
            try? await Task.sleep(for: .milliseconds(loadingIndicatorDelayMilliseconds))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                showsLoadingIndicator = true
            }
        }
        .onAppear {
            triggerEntranceIfCandidate()
        }
        .onChange(of: lessons) { _, _ in
            triggerEntranceIfCandidate()
        }
        .onChange(of: isLoading) { _, _ in
            triggerEntranceIfCandidate()
        }
        .onReceive(viewModel.entrancePhaseUpdates) { phase in
            let scoped = phase.scoped(to: date, calendar: .currentRu)
            if scoped != entrancePhase {
                entrancePhase = scoped
            }
        }
        .onReceive(hiddenLessons.$rules.dropFirst()) { _ in
            viewModel.refreshNextLessonHighlight()
        }
        .onReceive(
            NotificationCenter.default
                .publisher(for: .lessonNoteDidChange)
                .receive(on: RunLoop.main)
        ) { _ in
            noteRefreshToken &+= 1
        }
        .overlay(alignment: .bottom) {
            if let rule = undoHiddenRule {
                HiddenLessonUndoToast {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        hiddenLessons.remove(rule)
                        undoHiddenRule = nil
                    }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .task {
            await AutomarkSkipStore.shared.refreshIfStale()
        }
        .task(id: undoHiddenRule?.id) {
            guard undoHiddenRule != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                undoHiddenRule = nil
            }
        }
        .sheet(item: $selectedLesson) { lesson in
            let attendanceState = attendanceStates[lesson.id] ?? viewModel.attendanceState(for: lesson)
            LessonDetailView(
                lesson: lesson,
                availableAttendance: attendanceState.availableAttendance,
                attendanceMark: attendanceState.attendanceMark,
                viewModel: viewModel
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }
    
    private func dayOffState(isEmptyForEveryone: Bool) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "moon.stars.fill")
                .font(.system(size: 50))
                .foregroundColor(.gray.opacity(0.5))

            Text(isEmptyForEveryone ? "\(emptyStateMessage) ни у кого" : emptyStateMessage)
                .font(.headline)
                .foregroundColor(.gray)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 60)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var timeline: ComparisonDaySlots? {
        comparison.daySlots(date, own: viewModel.selectedGroup, ownLessons: comparisonLessons)
    }

    private var comparisonLessons: [Lesson] {
        guard hiddenLessons.showsHiddenInSchedule, isHiddenGroupExpanded else {
            return lessons.filter { !hiddenLessons.isHidden($0) }
        }
        return lessons
    }

    @ViewBuilder
    private func comparisonRows(
        _ day: ComparisonDaySlots,
        entranceRows: ScheduleEntranceRows,
        showsBadges: Bool,
        badgeRevealAnimation: Animation?
    ) -> some View {
        let sections = entranceRows == .static
            ? day.sections
            : day.sections.filter { if case .slot = $0 { return true }; return false }

        let ownLessons = comparisonLessons
        let hasHiddenRow = hiddenLessons.showsHiddenInSchedule && lessons.contains { hiddenLessons.isHidden($0) }
        if hasHiddenRow {
            hiddenLessonsHeaderRow(index: 0, entranceRows: entranceRows, showsBadges: showsBadges)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 6, trailing: 16))
                .listRowSeparator(.hidden)
        }

        if day.ownIsFree {
            VStack(alignment: .leading, spacing: ComparisonRowMetrics.headerGap) {
                ComparisonHeaderLabel(title: "Весь день")
                ComparisonNoteRow(title: "Нет пар", subtitle: viewModel.selectedGroup?.group_name)
                    .padding(.vertical, ComparisonRowMetrics.entryPadding)
            }
            .comparisonSlotStyle(isFirst: !hasHiddenRow)
        }

        ForEach(Array(sections.enumerated()), id: \.element.id) { ordinal, section in
            switch section {
            case let .slot(slot):
                let lesson = slot.entries.lazy.compactMap { entry -> Lesson? in
                    if case let .own(index, _, _) = entry, ownLessons.indices.contains(index) { return ownLessons[index] }
                    return nil
                }.first
                VStack(alignment: .leading, spacing: 0) {
                    ComparisonSlotHeader(
                        slot: slot,
                        lesson: lesson,
                        offersAttendance: showsBadges && lesson.map { attendanceState(for: $0).availableAttendance != nil } == true,
                        isNext: showsBadges && lesson?.id == nextLessonId
                    )
                    .padding(.bottom, ComparisonRowMetrics.headerGap)

                    ForEach(Array(slot.entries.enumerated()), id: \.element.id) { offset, entry in
                        if offset > 0 {
                            Divider()
                                .padding(.leading, ComparisonBarRow<EmptyView, EmptyView>.textLeading)
                        }
                        comparisonEntry(entry, slot: slot, ownLessons: ownLessons, showsBadges: showsBadges)
                            .padding(.vertical, ComparisonRowMetrics.entryPadding)
                    }
                }
                .scheduleEntranceReveal(entranceRows, index: ordinal)
                .comparisonSlotStyle(isFirst: ordinal == 0 && !day.ownIsFree && !hasHiddenRow)
            case let .window(window):
                ComparisonCommonBand(window: window)
                    .comparisonBandStyle()
            case let .home(home):
                if home.isEveryone {
                    ComparisonTogetherHomeBand(at: home.at, names: homeGroups(home).map(\.name))
                        .comparisonBandStyle()
                } else {
                    ComparisonHomeRow(at: home.at, groups: homeGroups(home))
                        .padding(.vertical, ComparisonRowMetrics.entryPadding)
                        .comparisonSlotStyle(isFirst: ordinal == 0 && !day.ownIsFree && !hasHiddenRow)
                }
            }
        }
    }

    @ViewBuilder
    private func comparisonEntry(
        _ entry: ComparisonDaySlots.Entry,
        slot: ComparisonDaySlots.Slot,
        ownLessons: [Lesson],
        showsBadges: Bool
    ) -> some View {
        switch entry {
        case let .own(index, _, jointGroupIDs):
            if ownLessons.indices.contains(index) {
                let lesson = ownLessons[index]
                let state = attendanceState(for: lesson)
                Button {
                    selectedLesson = lesson
                } label: {
                    ComparisonOwnLessonRow(
                        lesson: lesson,
                        slotInterval: slot.interval,
                        courseStanding: courseProgress.standing(for: lesson),
                        attendanceMark: showsBadges ? state.attendanceMark : nil,
                        offersAttendance: showsBadges && state.availableAttendance != nil,
                        taskBadge: taskBadge(for: lesson),
                        hasNote: showsBadges && hasNote(for: lesson),
                        isAutomarkSkipped: showsBadges && automarkSkips.isSkipped(lesson),
                        joint: jointGroupIDs.map { (name: groupName(of: $0), color: color(of: $0)) },
                        animatesProgress: animationsEnabled && !reduceMotion
                    )
                }
                .buttonStyle(.plain)
                .opacity(hiddenLessons.isHidden(lesson) ? 0.5 : 1)
            }
        case let .pair(groupID, pair):
            ComparisonGroupPairRow(pair: pair, groupName: groupName(of: groupID), color: color(of: groupID), slotInterval: slot.interval)
        case let .free(groupID):
            ComparisonNoteRow(title: "Нет пары", subtitle: groupID.map(groupName(of:)) ?? viewModel.selectedGroup?.group_name)
        case let .notYet(groupID, start):
            ComparisonNoteRow(
                title: "Пары с \(CommonFreeTime.clock(start, calendar: .currentRu))",
                subtitle: groupID.map(groupName(of:)) ?? viewModel.selectedGroup?.group_name
            )
        case let .loading(groupID):
            ComparisonNoteRow(title: "Загружаем пары", subtitle: groupName(of: groupID), isPlaceholder: true)
        case let .failed(groupID):
            ComparisonNoteRow(title: "Не загрузилось", subtitle: groupName(of: groupID))
        }
    }

    private func attendanceState(for lesson: Lesson) -> LessonAttendanceState {
        attendanceStates[lesson.id] ?? viewModel.attendanceState(for: lesson)
    }

    private func homeGroups(_ home: ComparisonDaySlots.Home) -> [(name: String, color: Color)] {
        var groups: [(name: String, color: Color)] = []
        if home.includesOwn {
            groups.append((viewModel.selectedGroup?.group_name ?? "Вы", Color.accentColor))
        }
        groups += home.groupIDs.map { (groupName(of: $0), color(of: $0)) }
        return groups
    }

    private func groupName(of groupID: String) -> String {
        comparison.groups.first { $0.group_id == groupID }?.group_name ?? ""
    }

    private func color(of groupID: String) -> Color {
        ComparisonPalette.color(comparison.colorIndex(of: groupID))
    }

    private struct DayRow: Identifiable {
        enum Kind {
            case card(isHidden: Bool)
            case hiddenHeader
        }

        let kind: Kind
        let index: Int
        let id: String
    }

    private var dayRows: [DayRow] {
        let showsHidden = hiddenLessons.showsHiddenInSchedule
        var rows: [DayRow] = []
        var hasHiddenHeader = false
        for (index, lesson) in lessons.enumerated() {
            if !hiddenLessons.isHidden(lesson) {
                rows.append(DayRow(kind: .card(isHidden: false), index: index, id: "card-\(lesson.id)"))
            } else if showsHidden {
                if !hasHiddenHeader {
                    rows.append(DayRow(kind: .hiddenHeader, index: index, id: "hidden-group"))
                    hasHiddenHeader = true
                }
                if isHiddenGroupExpanded {
                    rows.append(DayRow(kind: .card(isHidden: true), index: index, id: "card-\(lesson.id)"))
                }
            }
        }
        return rows
    }

    private var hiddenDayLessons: [Lesson] {
        lessons.filter { hiddenLessons.isHidden($0) }
    }

    private static let rowAnimation = Animation.spring(response: 0.38, dampingFraction: 0.86)

    private var rowBackground: Color {
        hiddenDayLessons.isEmpty ? .clear : Color(.systemBackground)
    }

    private func lessonRow(
        _ lesson: Lesson,
        index: Int,
        isHidden: Bool,
        entranceRows: ScheduleEntranceRows,
        showsBadges: Bool,
        badgeRevealAnimation: Animation?
    ) -> some View {
        lessonCard(
            lesson,
            index: index,
            isHidden: isHidden,
            showsBadges: showsBadges,
            badgeRevealAnimation: badgeRevealAnimation,
            animatesProgress: animationsEnabled && !reduceMotion
        )
        .rowContextMenu {
            automarkSkipSections(for: lesson) + LessonHideOption.menuSections(for: lesson) { rule in
                isHiddenGroupExpanded = false
                withAnimation(Self.rowAnimation) {
                    undoHiddenRule = rule
                }
            }
        } onTap: {
            selectedLesson = lesson
        }
        .scheduleEntranceReveal(entranceRows, index: index)
        .listRowBackground(rowBackground)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .alignmentGuide(.listRowSeparatorTrailing) { dimensions in dimensions.width }
    }

    private func lessonCard(
        _ lesson: Lesson,
        index: Int,
        isHidden: Bool,
        showsBadges: Bool,
        badgeRevealAnimation: Animation?,
        animatesProgress: Bool
    ) -> some View {
        let attendanceState = attendanceState(for: lesson)
        return LessonCard(
            lesson: lesson,
            isNext: !isHidden && lesson.id == nextLessonId,
            previousLesson: index > 0 ? lessons[index - 1] : nil,
            availableAttendance: attendanceState.availableAttendance,
            attendanceMark: attendanceState.attendanceMark,
            hasNote: hasNote(for: lesson),
            isAutomarkSkipped: automarkSkips.isSkipped(lesson),
            taskBadge: taskBadge(for: lesson),
            courseStanding: courseProgress.standing(for: lesson),
            showsDynamicBadges: showsBadges,
            badgeRevealAnimation: badgeRevealAnimation,
            animatesProgress: animatesProgress
        )
        .opacity(isHidden ? 0.5 : 1)
    }

    private func hiddenLessonsHeaderRow(
        index: Int,
        entranceRows: ScheduleEntranceRows,
        showsBadges: Bool
    ) -> some View {
        let hidden = hiddenDayLessons
        let offersAttendance = showsBadges && hidden.contains { attendanceState(for: $0).availableAttendance != nil }

        return HiddenLessonCollapsedRow(
            lessons: hidden,
            isExpanded: isHiddenGroupExpanded,
            offersAttendance: offersAttendance
        )
        .rowContextMenu {
            hiddenGroupMenuSections(hidden)
        } onTap: {
            withAnimation(Self.rowAnimation) {
                isHiddenGroupExpanded.toggle()
            }
        }
        .scheduleEntranceReveal(entranceRows, index: index)
        .listRowBackground(rowBackground)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .alignmentGuide(.listRowSeparatorTrailing) { dimensions in dimensions.width }
    }

    private func hiddenGroupMenuSections(_ hidden: [Lesson]) -> [RowContextMenuSection] {
        if hidden.count == 1, let lesson = hidden.first {
            return automarkSkipSections(for: lesson) + LessonHideOption.menuSections(for: lesson, extra: [
                RowContextMenuItem(title: "Подробнее", systemImage: "info.circle") {
                    selectedLesson = lesson
                }
            ])
        }
        return [RowContextMenuSection(items: [
            RowContextMenuItem(title: "Вернуть все пары дня", systemImage: "eye") {
                HapticManager.shared.impact(.light)
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    for lesson in hidden {
                        _ = hiddenLessons.unhide(lesson)
                    }
                }
            }
        ])]
    }

    private func automarkSkipSections(for lesson: Lesson) -> [RowContextMenuSection] {
        let isMarked = attendanceState(for: lesson).attendanceMark != nil
        return AutomarkSkipStore.shared.menuSection(for: lesson, isMarked: isMarked).map { [$0] } ?? []
    }

    private func triggerEntranceIfCandidate() {
        guard isEntranceCandidateDay else { return }
        viewModel.startInitialEntranceIfNeeded(for: date, animationsEnabled: animationsEnabled)
    }

    private func taskBadge(for lesson: Lesson) -> LessonTaskBadge? {
        guard let groupID = viewModel.selectedGroup.flatMap({ Int($0.group_id) }) else { return nil }
        return TasksStore.shared.lessonBadges[TaskLessonKey(lesson: lesson, groupID: groupID)]
    }

    private func hasNote(for lesson: Lesson) -> Bool {
        _ = noteRefreshToken
        return lesson.hasNote
    }
}

private extension View {
    func comparisonSlotStyle(isFirst: Bool) -> some View {
        self
            .listRowInsets(EdgeInsets(top: isFirst ? 8 : 12, leading: 16, bottom: 6, trailing: 16))
            .listRowSeparator(.hidden)
    }

    func comparisonBandStyle() -> some View {
        self
            .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
            .listRowBackground(ComparisonCommonStyle.fill)
            .listRowSeparator(.hidden)
    }

}

private struct DayScrollGeometry: Equatable {
    let offset: CGFloat
    let contentHeight: CGFloat
}

@MainActor
private final class DayScrollRestorer {
    weak var scrollView: UIScrollView?
    private(set) var pendingOffset: CGFloat?

    init(pendingOffset: CGFloat?) {
        self.pendingOffset = pendingOffset
    }

    func restoreIfReady() {
        guard let pending = pendingOffset, let scrollView else { return }
        let inset = scrollView.adjustedContentInset
        let maxOffset = scrollView.contentSize.height + inset.top + inset.bottom - scrollView.bounds.height
        guard maxOffset > 0 else { return }
        pendingOffset = nil
        scrollView.setContentOffset(
            CGPoint(x: scrollView.contentOffset.x, y: min(pending, maxOffset) - inset.top),
            animated: false
        )
    }
}

private struct DayScrollViewFinder: UIViewRepresentable {
    let onFind: (UIScrollView) -> Void

    func makeUIView(context: Context) -> FinderView {
        let view = FinderView()
        view.onFind = onFind
        return view
    }

    func updateUIView(_ uiView: FinderView, context: Context) {
        uiView.onFind = onFind
    }

    final class FinderView: UIView {
        var onFind: ((UIScrollView) -> Void)?
        private weak var found: UIScrollView?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            findIfNeeded()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            findIfNeeded()
        }

        private func findIfNeeded() {
            guard found == nil, window != nil else { return }
            let scrollView = sequence(first: superview, next: { $0?.superview })
                .lazy
                .compactMap { $0 as? UIScrollView }
                .first
            guard let scrollView else { return }
            found = scrollView
            onFind?(scrollView)
        }
    }
}

