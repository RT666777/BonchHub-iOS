import SwiftUI

struct TeacherNowSection: View {
    let teacherName: String
    let lessons: [TeacherLesson]
    let isKnown: Bool

    private typealias Availability = TeacherAvailability<TeacherLesson>
    private let calendar = Calendar.currentRu

    var body: some View {
        if isKnown {
            TimelineView(TeacherNowSchedule(lessons: lessons)) { context in
                content(now: context.date)
            }
        }
    }

    private func content(now: Date) -> some View {
        let state = Availability.resolve(lessons, now: now, calendar: calendar)
        let summary = Summary(state: state, lessons: lessons, now: now, calendar: calendar)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(summary.sectionTitle)
                    .font(.headline)
                    .foregroundStyle(.primary)

                Spacer(minLength: 8)

                Text("по расписанию")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 0) {
                statusHeader(summary)

                ForEach(summary.rows, id: \.lesson.id) { row in
                    Divider()
                        .padding(.leading, row.isLeading ? 12 : 81)

                    NavigationLink {
                        TeacherLessonDetailView(lesson: row.lesson, teacherName: teacherName)
                    } label: {
                        TeacherLessonRow(lesson: row.lesson)
                    }
                    .buttonStyle(TeacherLessonRowButtonStyle())
                }

                if let room = summary.mapRoom {
                    ScheduleRoomMapLink(room: room) {
                        VStack(spacing: 0) {
                            Divider()
                                .padding(.leading, 12)
                            mapRow(room: room)
                        }
                    }
                    .buttonStyle(TeacherLessonRowButtonStyle())
                }
            }
            .background(Color(UIColor.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    private func statusHeader(_ summary: Summary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                if let glyph = summary.glyph {
                    TeacherStatusGlyph(kind: glyph, color: summary.color)
                }

                Text(summary.title)
                    .font(.headline)
                    .foregroundStyle(.primary)

                Spacer(minLength: 8)

                if let minutesLeft = summary.minutesLeft {
                    Text("ещё \(LessonProgress.shortText(minutesLeft: minutesLeft))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .accessibilityLabel("До конца пары \(LessonProgress.spokenText(minutesLeft: minutesLeft))")
                }
            }

            if let progress = summary.progress {
                ProgressView(value: progress)
                    .tint(summary.color)
                    .padding(.top, 4)
                    .accessibilityHidden(true)
            }

            if let detail = summary.detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func mapRow(room: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "mappin.and.ellipse")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 24)

            Text("Аудитория \(room.formattedRoom) на схеме")
                .font(.body)
                .foregroundStyle(Color.accentColor)
                .lineLimit(1)

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private struct Summary {
        struct Row {
            let lesson: TeacherLesson
            let isLeading: Bool
        }

        var sectionTitle = "Сейчас"
        var title: String
        var detail: String?
        var glyph: TeacherStatusGlyph.Kind?
        var color: Color = .secondary
        var progress: Double?
        var minutesLeft: Int?
        var rows: [Row] = []
        var mapRoom: String?

        init(state: Availability, lessons: [TeacherLesson], now: Date, calendar: Calendar) {
            switch state {
            case .teaching(let current, let next):
                title = Self.ongoingTitle(current.lesson)
                glyph = .teaching
                color = current.lesson.type.color
                if let phase = LessonProgress.phase(of: current.interval, now: now, calendar: calendar),
                   case .ongoing(let progress, let minutesLeft) = phase {
                    self.progress = progress
                    self.minutesLeft = minutesLeft
                }
                var rows = [Row(lesson: current.lesson, isLeading: true)]
                if let next {
                    rows.append(Row(lesson: next.lesson, isLeading: false))
                    if current.window(before: next) != nil {
                        detail = "Окно \(current.lesson.endTime) – \(next.lesson.startTime)"
                    }
                } else {
                    detail = current.lesson.type.isSessionEvent
                        ? "Больше занятий сегодня нет"
                        : "Последняя пара сегодня"
                }
                self.rows = rows
                mapRoom = Self.singleRoom(of: current.lesson)

            case .upcoming(let next, let afterBreak):
                title = Self.upcomingTitle(next.lesson, afterBreak: afterBreak)
                glyph = .upcoming
                color = next.lesson.type.color
                rows = [Row(lesson: next.lesson, isLeading: true)]
                mapRoom = Self.singleRoom(of: next.lesson)

            case .finished, .noLessons:
                sectionTitle = "Сегодня"
                if case .finished = state {
                    title = "Пары закончились"
                } else {
                    title = "Пар нет"
                }
                if let nearest = Self.nearestLesson(after: now, in: lessons, calendar: calendar) {
                    detail = "\(nearest.type.nearestTitle) — \(Self.dayText(nearest.date, calendar: calendar))"
                    rows = [Row(lesson: nearest, isLeading: true)]
                } else {
                    detail = "В ближайшие три недели пар нет"
                }
            }
        }

        private static func ongoingTitle(_ lesson: TeacherLesson) -> String {
            if let locative = lesson.type.sessionLocative {
                return "На \(locative) до \(lesson.endTime)"
            }
            return "На паре до \(lesson.endTime)"
        }

        private static func upcomingTitle(_ lesson: TeacherLesson, afterBreak: Bool) -> String {
            if afterBreak { return "Перерыв до \(lesson.startTime)" }
            if lesson.type.isSessionEvent { return "\(lesson.type.rawValue) в \(lesson.startTime)" }
            return "Первая пара в \(lesson.startTime)"
        }

        private static func singleRoom(of lesson: TeacherLesson) -> String? {
            guard !lesson.hasSplitRooms else { return nil }
            return lesson.rooms.first
        }

        private static func nearestLesson(after now: Date, in lessons: [TeacherLesson], calendar: Calendar) -> TeacherLesson? {
            guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else {
                return nil
            }
            return lessons.first { $0.date >= tomorrow }
        }

        private static func dayText(_ date: Date, calendar: Calendar) -> String {
            if calendar.isDateInTomorrow(date) { return "завтра" }
            return Formatters.dayTitle(for: date).lowercased()
        }
    }
}

struct TeacherStatusGlyph: View {
    enum Kind {
        case teaching
        case upcoming
    }

    let kind: Kind
    let color: Color
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 8

    var body: some View {
        Group {
            switch kind {
            case .teaching:
                Circle().fill(color)
            case .upcoming:
                Circle().strokeBorder(Color.secondary, lineWidth: 1.5)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

nonisolated struct TeacherNowSchedule: TimelineSchedule {
    let lessons: [TeacherLesson]

    func entries(from startDate: Date, mode: Mode) -> [Date] {
        let calendar = Calendar.currentRu
        let today = TeacherAvailability.timedLessons(lessons, on: startDate, calendar: calendar)
        let ticks = today.flatMap {
            LessonProgress.refreshDates(of: $0.interval, after: startDate, calendar: calendar)
        }
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: startDate))

        return [startDate] + Set(ticks + [midnight].compactMap { $0 }).sorted()
    }
}
