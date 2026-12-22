import SwiftUI
import Combine

struct ScheduleWeekView: View {
    let days: [ScheduleDaySnapshot]
    let nextLessonId: String?
    let attendanceStates: [String: LessonAttendanceState]
    let isLoading: Bool
    let isWeekNotCollected: Bool
    let animationsEnabled: Bool
    let viewModel: ScheduleViewModel
    let onWeekSwipe: (Int) -> Void
    let onOpenDay: (Date) -> Void

    @State private var selectedLesson: Lesson?
    @State private var noteRefreshToken = 0
    @State private var showsLoadingIndicator = false
    @State private var entranceCards: ScheduleEntranceRows
    @ObservedObject private var hiddenLessons = HiddenLessonsStore.shared
    @ObservedObject private var automarkSkips = AutomarkSkipStore.shared
    @ObservedObject private var comparison: ScheduleComparisonStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        days: [ScheduleDaySnapshot],
        nextLessonId: String?,
        attendanceStates: [String: LessonAttendanceState],
        isLoading: Bool,
        isWeekNotCollected: Bool,
        animationsEnabled: Bool,
        viewModel: ScheduleViewModel,
        onWeekSwipe: @escaping (Int) -> Void,
        onOpenDay: @escaping (Date) -> Void
    ) {
        self.days = days
        self.nextLessonId = nextLessonId
        self.attendanceStates = attendanceStates
        self.isLoading = isLoading
        self.isWeekNotCollected = isWeekNotCollected
        self.animationsEnabled = animationsEnabled
        self.viewModel = viewModel
        self.onWeekSwipe = onWeekSwipe
        self.onOpenDay = onOpenDay
        _entranceCards = State(initialValue: viewModel.entrancePhase.weekCards)
        _comparison = ObservedObject(wrappedValue: viewModel.comparison)
    }

    @ScaledMetric(relativeTo: .subheadline) private var headerHeight: CGFloat = 20
    @ScaledMetric(relativeTo: .footnote) private var detailedRowHeight: CGFloat = 38
    @ScaledMetric(relativeTo: .footnote) private var compactRowHeight: CGFloat = 24

    private let calendar = Calendar.currentRu
    private let loadingIndicatorDelayMilliseconds = 250

    private let cardPadding: CGFloat = 10
    private let headerSpacing: CGFloat = 6
    private let cardSpacing: CGFloat = 10
    private let horizontalInset: CGFloat = 16
    private let verticalInset: CGFloat = 12
    private let cardCornerRadius: CGFloat = 18

    var body: some View {
        let agenda = WeekAgenda(days: days.map { day in
            (date: day.date, lessons: day.lessons.filter { !hiddenLessons.isHidden($0) })
        })

        Group {
            if !agenda.isEmpty {
                board(agenda)
            } else {
                emptyWeek
                    .contentShape(Rectangle())
                    .highPriorityGesture(weekSwipe)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            triggerEntrance()
        }
        .onChange(of: days) { _, _ in
            triggerEntrance()
        }
        .onReceive(viewModel.entrancePhaseUpdates) { phase in
            let cards = phase.weekCards
            if cards != entranceCards {
                entranceCards = cards
            }
        }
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
        .onReceive(
            NotificationCenter.default
                .publisher(for: .lessonNoteDidChange)
                .receive(on: RunLoop.main)
        ) { _ in
            noteRefreshToken &+= 1
        }
        .sheet(item: $selectedLesson) { lesson in
            let attendanceState = attendance(for: lesson)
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

    private func triggerEntrance() {
        viewModel.startInitialEntranceIfNeeded(for: viewModel.selectedDate, animationsEnabled: animationsEnabled)
    }

    private var weekSwipe: some Gesture {
        DragGesture(minimumDistance: 30, coordinateSpace: .local)
            .onEnded { value in
                let width = value.translation.width
                guard abs(width) > abs(value.translation.height) else { return }
                onWeekSwipe(width < 0 ? 1 : -1)
            }
    }

    private struct BoardRow: Identifiable {
        let firstDayIndex: Int
        let days: [WeekAgenda.Day]
        let comparisonLines: [Date: Int]
        var id: Date { days[0].date }
        var lineCount: Int {
            days.map { max($0.entries.count, 1) + comparisonLines[$0.date, default: 0] }.max() ?? 1
        }
    }

    private enum Density {
        case detailed
        case compact
    }

    private func rows(of agenda: WeekAgenda, timelines: [Date: ComparisonTimeline]) -> [BoardRow] {
        let comparisonLines = timelines.mapValues(Self.comparisonLineCount)
        return stride(from: 0, to: agenda.days.count, by: 2).map { start in
            BoardRow(
                firstDayIndex: start,
                days: Array(agenda.days[start..<min(start + 2, agenda.days.count)]),
                comparisonLines: comparisonLines
            )
        }
    }

    private func rowHeight(_ density: Density) -> CGFloat {
        density == .detailed ? detailedRowHeight : compactRowHeight
    }

    private func naturalHeight(of row: BoardRow, density: Density) -> CGFloat {
        cardPadding * 2 + headerHeight + headerSpacing + CGFloat(row.lineCount) * rowHeight(density)
    }

    private func board(_ agenda: WeekAgenda) -> some View {
        let timelines = agenda.days.reduce(into: [Date: ComparisonTimeline]()) { result, day in
            result[day.date] = comparisonTimeline(day)
        }
        let rows = rows(of: agenda, timelines: timelines)

        return GeometryReader { proxy in
            let available = proxy.size.height
                - verticalInset * 2
                - cardSpacing * CGFloat(max(rows.count - 1, 0))
            let detailedHeight = rows.reduce(0) { $0 + naturalHeight(of: $1, density: .detailed) }
            let compactHeight = rows.reduce(0) { $0 + naturalHeight(of: $1, density: .compact) }

            if detailedHeight <= available {
                boardRows(rows, timelines: timelines, density: .detailed, extraHeight: (available - detailedHeight) / CGFloat(rows.count))
                    .contentShape(Rectangle())
                    .highPriorityGesture(weekSwipe)
            } else if compactHeight <= available {
                boardRows(rows, timelines: timelines, density: .compact, extraHeight: (available - compactHeight) / CGFloat(rows.count))
                    .contentShape(Rectangle())
                    .highPriorityGesture(weekSwipe)
            } else {
                ScrollView {
                    boardRows(rows, timelines: timelines, density: .compact, extraHeight: 0)
                }
                .simultaneousGesture(weekSwipe)
            }
        }
    }

    private func boardRows(
        _ rows: [BoardRow],
        timelines: [Date: ComparisonTimeline],
        density: Density,
        extraHeight: CGFloat
    ) -> some View {
        VStack(spacing: cardSpacing) {
            ForEach(rows) { row in
                HStack(alignment: .top, spacing: cardSpacing) {
                    ForEach(Array(row.days.enumerated()), id: \.element.id) { offset, day in
                        dayCard(day, timeline: timelines[day.date], density: density)
                            .scheduleEntranceFlyIn(entranceCards, index: row.firstDayIndex + offset)
                    }

                    if row.days.count < 2 {
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
                .frame(height: naturalHeight(of: row, density: density) + extraHeight)
            }
        }
        .padding(.horizontal, horizontalInset)
        .padding(.vertical, verticalInset)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func dayCard(_ day: WeekAgenda.Day, timeline: ComparisonTimeline?, density: Density) -> some View {
        let isToday = calendar.isDateInToday(day.date)

        return VStack(alignment: .leading, spacing: headerSpacing) {
            dayHeader(day, isToday: isToday)
                .frame(height: headerHeight)

            VStack(spacing: 0) {
                if day.entries.isEmpty {
                    freeDayLine
                        .frame(height: rowHeight(density))
                }

                ForEach(dayLines(day, windows: timeline?.windows ?? [])) { line in
                    switch line {
                    case let .entry(entry):
                        entryButton(entry, density: density)
                            .frame(height: rowHeight(density))
                    case let .window(window):
                        windowLine(window, density: density)
                            .frame(height: rowHeight(density))
                    }
                }

                if let end = timeline?.end, end.isTogether {
                    togetherHomeLine(end.at, density: density)
                        .frame(height: rowHeight(density))
                }
            }
        }
        .padding(cardPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
                .fill(Color(.secondarySystemBackground))
        )
        .overlay {
            if isToday {
                RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 1.5)
            }
        }
    }

    private func dayHeader(_ day: WeekAgenda.Day, isToday: Bool) -> some View {
        Button {
            onOpenDay(day.date)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Formatters.dayName.string(from: day.date).capitalized)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isToday ? Color.accentColor : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Spacer(minLength: 4)

                if day.lessonCount > 0 {
                    Text(RussianPlural.counted(day.lessonCount, "пара", "пары", "пар"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(HapticScaleButtonStyle())
        .accessibilityAddTraits(.isHeader)
        .accessibilityHint("Открывает расписание дня")
    }

    private func comparisonTimeline(_ day: WeekAgenda.Day) -> ComparisonTimeline? {
        comparison.timeline(day.date, own: viewModel.selectedGroup, ownLessons: day.entries.flatMap(\.lessons))
    }

    private nonisolated static func comparisonLineCount(_ timeline: ComparisonTimeline?) -> Int {
        guard let timeline else { return 0 }
        return timeline.windows.count + (timeline.end?.isTogether == true ? 1 : 0)
    }

    private enum DayLine: Identifiable {
        case entry(WeekAgenda.Entry)
        case window(DateInterval)

        var id: String {
            switch self {
            case let .entry(entry): return entry.id
            case let .window(window): return "window-\(window.start.timeIntervalSince1970)"
            }
        }
    }

    private func dayLines(_ day: WeekAgenda.Day, windows: [DateInterval]) -> [DayLine] {
        var lines: [DayLine] = []
        var pending = windows[...]
        for entry in day.entries {
            while let window = pending.first, let start = entry.first.fullStartDate, start >= window.end {
                lines.append(.window(window))
                pending = pending.dropFirst()
            }
            lines.append(.entry(entry))
        }
        return lines + pending.map { .window($0) }
    }

    private func windowLine(_ window: DateInterval, density: Density) -> some View {
        let start = CommonFreeTime.clock(window.start, calendar: calendar)
        let end = CommonFreeTime.clock(window.end, calendar: calendar)
        return comparisonLine(
            title: "Перерыв",
            detail: "\(start)–\(end)",
            compactTime: start,
            density: density
        )
        .accessibilityLabel(CommonFreeTime.spokenWindowText(window, calendar: calendar))
    }

    private func togetherHomeLine(_ at: Date, density: Density) -> some View {
        let clock = CommonFreeTime.clock(at, calendar: calendar)
        return comparisonLine(
            title: "Домой вместе",
            detail: "в \(clock)",
            compactTime: clock,
            density: density
        )
        .accessibilityLabel("Домой вместе в \(clock)")
    }

    private func comparisonLine(title: String, detail: String, compactTime: String, density: Density) -> some View {
        HStack(spacing: 7) {
            ComparisonFreeScale()
                .frame(width: 3)
                .padding(.vertical, density == .compact ? 4 : 5)

            if density == .compact {
                HStack(spacing: 5) {
                    Text(compactTime)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Text(title)
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 5)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
    }

    private var freeDayLine: some View {
        HStack(spacing: 6) {
            Image(systemName: "moon.stars.fill")
                .foregroundStyle(Color.gray.opacity(0.6))
            Text("Пар нет")
                .foregroundStyle(.secondary)
        }
        .font(.footnote)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func entryButton(_ entry: WeekAgenda.Entry, density: Density) -> some View {
        let states = entry.lessons.map { attendance(for: $0) }
        let marks = states.compactMap(\.attendanceMark)

        return Button {
            selectedLesson = lessonToOpen(in: entry)
        } label: {
            WeekAgendaRow(
                entry: entry,
                isCompact: density == .compact,
                isNext: entry.lessons.contains { $0.id == nextLessonId },
                offersAttendance: states.contains { $0.availableAttendance != nil },
                attendanceMark: marks.count == entry.lessons.count ? marks.first : nil,
                hasNote: entry.lessons.contains { hasNote(for: $0) },
                isAutomarkSkipped: marks.isEmpty && entry.lessons.contains { automarkSkips.isSkipped($0) },
                animatesProgress: animationsEnabled && !reduceMotion
            )
        }
        .buttonStyle(HapticScaleButtonStyle())
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contextMenu {
            AutomarkSkipMenuButton(lesson: lessonToOpen(in: entry), isMarked: !marks.isEmpty && marks.count == entry.lessons.count)
            LessonHideMenuItems(lesson: lessonToOpen(in: entry))
        }
    }

    private func lessonToOpen(in entry: WeekAgenda.Entry) -> Lesson {
        let now = Date()
        return entry.lessons.first { ($0.fullEndDate ?? .distantFuture) > now } ?? entry.last
    }

    @ViewBuilder
    private var emptyWeek: some View {
        if isLoading {
            loadingState
        } else if isWeekNotCollected {
            placeholder(
                systemImage: "calendar.badge.clock",
                title: "Расписание на эту неделю ещё не загружено",
                subtitle: "Оно появится здесь само, как только мы его получим"
            )
        } else {
            placeholder(systemImage: "moon.stars.fill", title: "На этой неделе пар нет", subtitle: nil)
        }
    }

    private var loadingState: some View {
        VStack(spacing: 12) {
            if showsLoadingIndicator {
                ProgressView()
                Text("Загружаем расписание")
                    .font(.subheadline)
                    .foregroundColor(.gray)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity)
    }

    private func placeholder(systemImage: String, title: String, subtitle: String?) -> some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 50))
                .foregroundColor(.gray.opacity(0.5))
                .padding(.bottom, 8)

            Text(title)
                .font(.headline)
                .foregroundColor(.gray)

            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundColor(.gray)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func attendance(for lesson: Lesson) -> LessonAttendanceState {
        attendanceStates[lesson.id] ?? viewModel.attendanceState(for: lesson)
    }

    private func hasNote(for lesson: Lesson) -> Bool {
        _ = noteRefreshToken
        return lesson.hasNote
    }
}

struct WeekAgendaRow: View {
    let entry: WeekAgenda.Entry
    var isCompact: Bool = false
    var isNext: Bool = false
    var offersAttendance: Bool = false
    var attendanceMark: AttendanceMarkEntry? = nil
    var hasNote: Bool = false
    var isAutomarkSkipped: Bool = false
    var animatesProgress: Bool = true

    var body: some View {
        TimelineView(LessonProgressSchedule(lesson: entry.interval, previousLesson: nil)) { context in
            content(now: context.date)
        }
    }

    private func content(now: Date) -> some View {
        let phase = entry.interval.flatMap {
            LessonProgress.phase(of: $0, now: now, calendar: .currentRu)
        }
        let isOngoing = phase?.isOngoing == true
        let isDimmed = phase == .finished && !offersAttendance
        let typeColor = entry.first.type.color
        let progressAnimation: Animation? = animatesProgress ? .easeInOut(duration: 0.35) : nil

        return HStack(spacing: 7) {
            Capsule()
                .fill(typeColor)
                .frame(width: 3)
                .padding(.vertical, isCompact ? 4 : 5)

            if isCompact {
                compactLabel
            } else {
                detailedLabel
            }

            Spacer(minLength: 0)

            accessories(typeColor: typeColor)
        }
        .padding(.horizontal, 5)
        .frame(maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(highlight(isOngoing: isOngoing, typeColor: typeColor))
        )
        .opacity(isDimmed ? 0.45 : 1)
        .contentShape(Rectangle())
        .animation(progressAnimation, value: phase)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: offersAttendance)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: attendanceMark != nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(isOngoing: isOngoing))
        .accessibilityHint("Открывает подробности пары")
    }

    private var name: String {
        SubjectShortName.make(from: entry.first.subject)
    }

    private var room: String {
        entry.first.room.formattedRoom
            .components(separatedBy: ";")
            .first?
            .trimmingCharacters(in: .whitespaces) ?? ""
    }

    private var detailedLabel: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Text([entry.timeRange, room].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
        }
    }

    private var compactLabel: some View {
        HStack(spacing: 5) {
            if !entry.first.startTime.isEmpty {
                Text(entry.first.startTime)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Text(name)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
    }

    private func accessories(typeColor: Color) -> some View {
        HStack(spacing: 4) {
            if entry.lessons.count > 1 {
                Text("×\(entry.lessons.count)")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(typeColor)
                    .monospacedDigit()
            }

            if let attendanceMark {
                Image(systemName: "checkmark")
                    .font(.system(size: 9, weight: .heavy))
                    .foregroundStyle(attendanceMark.isAutomatic ? Color.teal : Color.green)
                    .transition(.scale.combined(with: .opacity))
            }

            if isAutomarkSkipped && attendanceMark == nil {
                Image(systemName: "figure.walk.departure")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.orange)
                    .transition(.scale.combined(with: .opacity))
            }

            if hasNote {
                Circle()
                    .fill(Color.red)
                    .frame(width: 5, height: 5)
            }
        }
    }

    private func highlight(isOngoing: Bool, typeColor: Color) -> Color {
        if offersAttendance { return Color.orange.opacity(0.15) }
        if isOngoing { return typeColor.opacity(0.15) }
        if isNext { return Color.accentColor.opacity(0.12) }
        return .clear
    }

    private func accessibilityText(isOngoing: Bool) -> String {
        var parts = [entry.first.subject, entry.first.type.rawValue]

        let time = entry.lessons.count > 1
            ? entry.timeRange
            : LessonTime.displayRange(of: entry.first.time)
        if !time.isEmpty { parts.append(time) }
        if entry.lessons.count > 1 {
            parts.append(RussianPlural.counted(entry.lessons.count, "пара подряд", "пары подряд", "пар подряд"))
        }
        if !entry.first.room.isEmpty { parts.append("аудитория \(entry.first.room.formattedRoom)") }

        if offersAttendance {
            parts.append("можно отметиться")
        } else if isOngoing {
            parts.append("идёт сейчас")
        } else if isNext {
            parts.append("следующая пара")
        }

        if let attendanceMark { parts.append(attendanceMark.isAutomatic ? "автоотметка" : "отмечено") }
        else if isAutomarkSkipped { parts.append("не пойду") }
        if hasNote { parts.append("есть заметка") }

        return parts.joined(separator: ", ")
    }
}
