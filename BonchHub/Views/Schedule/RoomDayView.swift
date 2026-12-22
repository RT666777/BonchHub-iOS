import SwiftUI

struct RoomOccupancyContext: Hashable {
    let day: Date
    let lessonStart: String?
    var highlightTitle: String = "Ваша"
}

struct RoomDayView: View {
    let rooms: [String]
    let highlightedStart: String?
    let highlightTitle: String

    @State private var selectedRoom: String
    @State private var day: Date
    @State private var visibleWeek: Date?
    @State private var movesForward = true
    @State private var roomDay: RoomDay?
    @State private var loadFailed = false

    private let calendar = Calendar.currentRu
    private let originDay: Date
    private let firstDay: Date
    private let lastDay: Date
    private let weeks: [Date]

    init(rooms: [String], context: RoomOccupancyContext) {
        self.rooms = rooms
        self.highlightedStart = context.lessonStart
        self.highlightTitle = context.highlightTitle
        let calendar = Calendar.currentRu
        let day = calendar.startOfDay(for: context.day)
        let room = rooms.first ?? ""
        _selectedRoom = State(initialValue: room)
        _day = State(initialValue: day)
        originDay = day
        _roomDay = State(initialValue: RoomDayStore.shared.cached(room: room, day: day))

        let today = calendar.startOfDay(for: Date())
        let first = calendar.date(byAdding: .day, value: -7, to: today) ?? today
        let last = calendar.date(byAdding: .day, value: 120, to: today) ?? today
        firstDay = first
        lastDay = last

        var weeks: [Date] = []
        var monday = Self.monday(of: min(first, day), calendar: calendar)
        let lastMonday = Self.monday(of: max(last, day), calendar: calendar)
        while monday <= lastMonday {
            weeks.append(monday)
            monday = calendar.date(byAdding: .day, value: 7, to: monday) ?? lastMonday.addingTimeInterval(1)
        }
        self.weeks = weeks
        _visibleWeek = State(initialValue: Self.monday(of: day, calendar: calendar))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if rooms.count > 1 {
                    Picker("Аудитория", selection: $selectedRoom) {
                        ForEach(rooms, id: \.self) { room in
                            Text(room).tag(room)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                weekStrip
                    .padding(.horizontal, -16)

                content

                RoomPhotosView(roomName: selectedRoom)
                    .id(selectedRoom)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 40)
        }
        .winterBackground()
        .navigationTitle(rooms.count > 1 ? "Аудитории" : "Аудитория \(selectedRoom)")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ScheduleRoomMapLink(room: selectedRoom) {
                    Image(systemName: "map")
                        .accessibilityLabel("Показать на схеме корпуса")
                }
            }
        }
        .task(id: LoadKey(room: selectedRoom, day: day)) {
            await load()
        }
        .refreshable {
            await load(forceRefresh: true)
        }
    }

    static let dayChange = Animation.spring(response: 0.42, dampingFraction: 0.86)

    private struct LoadKey: Hashable {
        let room: String
        let day: Date
    }

    private func load(forceRefresh: Bool = false) async {
        let room = selectedRoom
        let requestedDay = day
        if let cached = RoomDayStore.shared.cached(room: room, day: requestedDay), roomDay != cached {
            withAnimation(Self.dayChange) {
                roomDay = cached
            }
        }
        do {
            let fresh = try await RoomDayStore.shared.load(room: room, day: requestedDay, forceRefresh: forceRefresh)
            guard room == selectedRoom, requestedDay == day else { return }
            withAnimation(Self.dayChange) {
                roomDay = fresh
                loadFailed = false
            }
        } catch {
            guard !error.isCancellation, room == selectedRoom, requestedDay == day else { return }
            withAnimation(.snappy) {
                loadFailed = roomDay == nil
            }
        }
    }

    private var isShowingStaleDay: Bool {
        guard let roomDay else { return false }
        return !calendar.isDate(roomDay.day, inSameDayAs: day)
    }

    private var weekStrip: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(weeks, id: \.self) { monday in
                    HStack(spacing: 8) {
                        ForEach(0..<6, id: \.self) { offset in
                            dayButton(calendar.date(byAdding: .day, value: offset, to: monday) ?? monday)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                    .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $visibleWeek)
        .scrollIndicators(.hidden)
    }

    private func dayButton(_ date: Date) -> some View {
        let isAvailable = (firstDay...lastDay).contains(date)
        return DayButton(
            date: date,
            isSelected: calendar.isDate(date, inSameDayAs: day),
            hasExams: false,
            hasLessons: true
        ) {
            guard isAvailable else { return }
            movesForward = date > day
            withAnimation(.snappy) {
                day = date
            }
        }
        .disabled(!isAvailable)
        .opacity(isAvailable ? 1 : 0.35)
        .overlay(alignment: .bottom) {
            if calendar.isDateInToday(date) {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 4, height: 4)
                    .offset(y: 7)
            }
        }
    }

    private static func monday(of date: Date, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: start)
        let shift = (weekday + 5) % 7
        return calendar.date(byAdding: .day, value: -shift, to: start) ?? start
    }

    @ViewBuilder
    private var content: some View {
        if let currentDay = roomDay {
            VStack(alignment: .leading, spacing: 16) {
                overview(for: currentDay)

                ZStack(alignment: .top) {
                    if !currentDay.lessons.isEmpty {
                        timeline(for: currentDay)
                            .id(currentDay.day)
                            .transition(.push(from: movesForward ? .trailing : .leading))
                    }
                }

                if !currentDay.isComplete {
                    Text("На этот день расписание есть не у всех групп — свободное время может оказаться занятым.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
            }
            .opacity(isShowingStaleDay ? 0.4 : 1)
            .allowsHitTesting(!isShowingStaleDay)
        } else if loadFailed {
            failure
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 200)
        }
    }

    @ViewBuilder
    private func overview(for roomDay: RoomDay) -> some View {
        if calendar.isDateInToday(roomDay.day) {
            TimelineView(RoomNowSchedule(lessons: roomDay.lessons)) { context in
                RoomOverviewCard(
                    roomDay: roomDay,
                    status: RoomNowStatus.make(roomDay, now: context.date, calendar: calendar),
                    now: context.date
                )
            }
        } else {
            RoomOverviewCard(roomDay: roomDay, status: nil, now: nil)
        }
    }

    private func timeline(for roomDay: RoomDay) -> some View {
        let items = RoomTimeline.items(for: roomDay)
        return VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Divider()
                        .padding(.leading, 68)
                }
                switch item {
                case .lesson(let lesson):
                    RoomLessonRow(
                        lesson: lesson,
                        highlight: isOrigin(roomDay) && lesson.matches(start: highlightedStart) ? highlightTitle : nil,
                        phase: phase(of: lesson)
                    )
                case .free(let from, let until, let minutes):
                    RoomFreeRow(from: from, until: until, minutes: minutes)
                }
            }
        }
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func isOrigin(_ roomDay: RoomDay) -> Bool {
        calendar.isDate(roomDay.day, inSameDayAs: originDay)
    }

    private func phase(of lesson: RoomLesson) -> LessonPhase? {
        guard let start = lesson.fullStartDate, let end = lesson.fullEndDate, end > start else { return nil }
        return LessonProgress.phase(of: DateInterval(start: start, end: end), now: Date(), calendar: calendar)
    }

    private var failure: some View {
        VStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text("Не удалось загрузить занятость аудитории")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Повторить") {
                loadFailed = false
                Task { await load(forceRefresh: true) }
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 16)
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

private struct RoomOverviewCard: View {
    let roomDay: RoomDay
    let status: RoomNowStatus?
    let now: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(dayCaption)
                    Spacer(minLength: 8)
                    if let minutesLeft {
                        Text("ещё \(LessonProgress.shortText(minutesLeft: minutesLeft))")
                            .monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                            .transition(.opacity)
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.bottom, 3)

                headline
                    .font(.title3.weight(.semibold))
                    .contentTransition(.numericText())

                if let detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .contentTransition(.opacity)
                }
            }
            .accessibilityElement(children: .combine)

            if !roomDay.lessons.isEmpty {
                RoomOccupancyBar(lessons: roomDay.lessons, now: now)
                    .padding(.top, 2)
                    .transition(.opacity)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .animation(.snappy, value: title)
        .animation(.snappy, value: detail)
    }

    private var headline: Text {
        guard status != nil, let space = title.firstIndex(of: " ") else {
            return Text(title)
        }
        return Text(title[..<space]).foregroundStyle(color) + Text(title[space...])
    }

    private var dayCaption: String {
        let calendar = Calendar.currentRu
        let title = Formatters.dayTitle(for: roomDay.day)
        let dayMonth = title.components(separatedBy: ", ").last ?? title
        if calendar.isDateInToday(roomDay.day) { return "Сегодня, \(dayMonth)" }
        if calendar.isDateInTomorrow(roomDay.day) { return "Завтра, \(dayMonth)" }
        return title
    }

    private var color: Color {
        switch status {
        case .occupied: return .orange
        case .freeUntil, .freeRestOfDay: return .green
        case .noLessons: return roomDay.isComplete ? .green : .secondary
        case nil: return .clear
        }
    }

    private var title: String {
        switch status {
        case .occupied(let lesson, _, _, _, _):
            return lesson.endTime.isEmpty ? "Сейчас занята" : "Занята до \(lesson.endTime)"
        case .freeUntil(let next, _):
            return "Свободна до \(next.startTime)"
        case .freeRestOfDay:
            return roomDay.isComplete ? "Свободна до конца дня" : "Пар больше не найдено"
        case .noLessons:
            return roomDay.isComplete ? "Сегодня свободна весь день" : "Пар не найдено"
        case nil:
            let count = roomDay.lessons.count
            guard count > 0 else { return roomDay.isComplete ? "Свободна весь день" : "Пар не найдено" }
            return RussianPlural.counted(count, "пара", "пары", "пар")
        }
    }

    private var minutesLeft: Int? {
        switch status {
        case .occupied(_, _, _, _, let minutesLeft): return minutesLeft
        case .freeUntil(_, let minutesLeft): return minutesLeft
        default: return nil
        }
    }

    private var detail: String? {
        switch status {
        case .occupied(_, let next, let adjacent, _, _):
            guard let next else { return roomDay.isComplete ? "потом свободна до конца дня" : nil }
            return adjacent
                ? "сразу после — \(Self.who(next, withSubject: false))"
                : "потом свободна до \(next.startTime)"
        case .freeUntil(let next, _):
            return "потом — \(Self.who(next, withSubject: false))"
        case .freeRestOfDay, .noLessons:
            return nil
        case nil:
            guard let first = roomDay.lessons.first?.startTime, !first.isEmpty,
                  let last = roomDay.lessons.compactMap({ $0.endTime.isEmpty ? nil : $0.endTime }).max() else { return nil }
            return "с \(first) до \(last)"
        }
    }

    private static func who(_ lesson: RoomLesson, withSubject: Bool = true) -> String {
        guard !lesson.groupsText.isEmpty else { return lesson.subject }
        return withSubject ? "\(lesson.groupsText), \(lesson.subject)" : lesson.groupsText
    }
}

private struct RoomOccupancyBar: View {
    let lessons: [RoomLesson]
    let now: Date?

    private let calendar = Calendar.currentRu

    var body: some View {
        let range = minuteRange
        VStack(spacing: 6) {
            GeometryReader { proxy in
                let width = proxy.size.width
                let scale = width / CGFloat(range.upperBound - range.lowerBound)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.green.opacity(0.18))

                    ForEach(Array(lessons.enumerated()), id: \.offset) { _, lesson in
                        if let start = Self.minutes(lesson.startTime), let end = Self.minutes(lesson.endTime), end > start {
                            let x = CGFloat(max(start, range.lowerBound) - range.lowerBound) * scale
                            let w = CGFloat(min(end, range.upperBound) - max(start, range.lowerBound)) * scale
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(lesson.type.color.gradient)
                                .frame(width: max(w - 1.5, 2))
                                .offset(x: x)
                                .transition(.opacity.combined(with: .scale(scale: 0.4, anchor: .leading)))
                        }
                    }

                    if let nowMinutes, range.contains(nowMinutes) {
                        let x = CGFloat(nowMinutes - range.lowerBound) * scale
                        Capsule()
                            .fill(Color.primary)
                            .frame(width: 2.5, height: 18)
                            .shadow(color: .black.opacity(0.3), radius: 1.5)
                            .offset(x: x - 1.25)
                    }
                }
                .frame(height: 12)
                .clipShape(Capsule().inset(by: -4))
                .frame(maxHeight: .infinity)
            }
            .frame(height: 18)
            .animation(RoomDayView.dayChange, value: lessons)

            GeometryReader { proxy in
                let scale = proxy.size.width / CGFloat(range.upperBound - range.lowerBound)
                ForEach(hourMarks, id: \.self) { hour in
                    let x = CGFloat(hour * 60 - range.lowerBound) * scale
                    Text("\(hour):00")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                        .fixedSize()
                        .frame(width: 44, alignment: labelAlignment(for: x, width: proxy.size.width))
                        .position(x: labelCenter(at: x, width: proxy.size.width), y: 7)
                }
            }
            .frame(height: 14)
        }
        .accessibilityHidden(true)
    }

    private var minuteRange: ClosedRange<Int> {
        let starts = lessons.compactMap { Self.minutes($0.startTime) }
        let ends = lessons.compactMap { Self.minutes($0.endTime) }
        let lower = min(9 * 60, (starts.min() ?? 9 * 60) / 60 * 60)
        let upper = max(21 * 60, ((ends.max() ?? 21 * 60) + 59) / 60 * 60)
        return lower...upper
    }

    private func labelAlignment(for x: CGFloat, width: CGFloat) -> Alignment {
        if x < 22 { return .leading }
        if x > width - 22 { return .trailing }
        return .center
    }

    private func labelCenter(at x: CGFloat, width: CGFloat) -> CGFloat {
        min(max(x, 22), width - 22)
    }

    private var hourMarks: [Int] {
        let first = minuteRange.lowerBound / 60
        let last = minuteRange.upperBound / 60
        return Array(stride(from: first, through: last, by: 3))
    }

    private var nowMinutes: Int? {
        guard let now else { return nil }
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private static func minutes(_ time: String) -> Int? {
        let parts = time.split(separator: ":")
        guard parts.count == 2, let hours = Int(parts[0]), let minutes = Int(parts[1]) else { return nil }
        return hours * 60 + minutes
    }
}

private struct RoomLessonRow: View {
    let lesson: RoomLesson
    let highlight: String?
    let phase: LessonPhase?

    private var isMine: Bool { highlight != nil }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(lesson.startTime.isEmpty ? "№\(lesson.number)" : lesson.startTime)
                    .font(.subheadline.weight(.semibold))
                if !lesson.endTime.isEmpty {
                    Text(lesson.endTime)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
            .frame(width: 46, alignment: .trailing)

            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(lesson.type.color)
                .frame(width: 3)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(lesson.subject)
                        .font(.headline)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let highlight {
                        tag(highlight, color: .accentColor)
                    } else if phase?.isOngoing == true {
                        tag("Сейчас", color: lesson.type.color)
                    }
                }

                metadata
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if !lesson.teacher.isEmpty {
                    Label(lesson.teacher, systemImage: "person")
                        .labelStyle(.titleAndIcon)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(isMine ? Color.accentColor.opacity(0.08) : Color.clear)
        .opacity(phase == .finished && !isMine ? 0.45 : 1)
        .accessibilityElement(children: .combine)
    }

    private var metadata: Text {
        var line = Text(lesson.type.rawValue)
        if !lesson.groups.isEmpty {
            line = line + Text("  ·  ") + Text(lesson.groupsText).foregroundStyle(Color.primary.opacity(0.75))
        }
        return line
    }

    private func tag(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .foregroundStyle(color)
            .background(color.opacity(0.14), in: Capsule())
    }
}

private struct RoomFreeRow: View {
    let from: String
    let until: String?
    let minutes: Int?

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(from)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: 46, alignment: .trailing)

            Capsule()
                .stroke(Color.green.opacity(0.7), style: StrokeStyle(lineWidth: 2, dash: [3, 3]))
                .frame(width: 3, height: 22)

            HStack(spacing: 6) {
                Text("Свободна")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.green)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        guard let until else { return "до конца дня" }
        if let minutes {
            return "до \(until) · \(LessonProgress.shortText(minutesLeft: minutes))"
        }
        return "до \(until)"
    }
}

struct RoomAfterLessonRow: View {
    let room: String
    let day: Date
    let lessonStart: String
    let lessonEnd: String

    @State private var answer: RoomAfterLesson?

    private var rooms: [String] { RoomOccupancyRooms.physical(in: room) }

    var body: some View {
        VStack(spacing: 0) {
            if let answer, let firstRoom = rooms.first {
                Divider()
                NavigationLink {
                    RoomDayView(rooms: rooms, context: RoomOccupancyContext(day: day, lessonStart: lessonStart))
                } label: {
                    row(answer, room: firstRoom)
                }
                .buttonStyle(TeacherLessonRowButtonStyle())
                .transition(.opacity)
            }
        }
        .task(id: "\(room)|\(day.timeIntervalSince1970)|\(lessonStart)") {
            await load()
        }
    }

    private func load() async {
        guard let firstRoom = rooms.first, !lessonEnd.isEmpty, isWorthAsking else { return }
        if let cached = RoomDayStore.shared.cached(room: firstRoom, day: day) {
            answer = RoomAfterLesson.make(after: lessonEnd, lessonStart: lessonStart, in: cached)
        }
        guard let fresh = try? await RoomDayStore.shared.load(room: firstRoom, day: day) else { return }
        withAnimation(.snappy) {
            answer = RoomAfterLesson.make(after: lessonEnd, lessonStart: lessonStart, in: fresh)
        }
    }

    private var isWorthAsking: Bool {
        guard let end = LessonTime.moment(lessonEnd, on: day) else { return false }
        return end > Date()
    }

    private func row(_ answer: RoomAfterLesson, room: String) -> some View {
        let style = Style(answer)
        return HStack(spacing: 12) {
            Image(systemName: style.icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(style.color)
                .frame(width: 36, height: 36)
                .background(style.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(style.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(style.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Показывает все пары в аудитории \(room) за день")
    }

    private struct Style {
        let icon: String
        let color: Color
        let title: String
        let subtitle: String

        init(_ answer: RoomAfterLesson) {
            switch answer {
            case .occupied(let next):
                icon = "door.left.hand.closed"
                color = .orange
                title = "Сразу после пары здесь занято"
                subtitle = Self.describe(next, prefix: "В \(next.startTime)")
            case .freeUntil(let next):
                icon = "door.left.hand.open"
                color = .green
                title = "После пары свободна до \(next.startTime)"
                subtitle = Self.describe(next, prefix: "Потом")
            case .freeRestOfDay:
                icon = "door.left.hand.open"
                color = .green
                title = "После пары свободна до конца дня"
                subtitle = "Больше пар в этой аудитории сегодня нет"
            case .unknown:
                icon = "door.left.hand.open"
                color = .secondary
                title = "После пары пар не найдено"
                subtitle = "Расписание на этот день есть не у всех групп"
            }
        }

        private static func describe(_ lesson: RoomLesson, prefix: String) -> String {
            let who = lesson.groupsText.isEmpty ? "" : " — \(lesson.groupsText)"
            return "\(prefix)\(who) · \(lesson.subject)"
        }
    }
}
