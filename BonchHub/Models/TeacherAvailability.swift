import Foundation

nonisolated protocol TeacherScheduledLesson {
    var fullStartDate: Date? { get }
    var fullEndDate: Date? { get }
}

extension TeacherLesson: TeacherScheduledLesson {}

nonisolated enum TeacherAvailability<Lesson: TeacherScheduledLesson> {
    struct Timed {
        let lesson: Lesson
        let start: Date
        let end: Date

        var interval: DateInterval { DateInterval(start: start, end: end) }
    }

    case teaching(Timed, next: Timed?)
    case upcoming(Timed, afterBreak: Bool)
    case finished
    case noLessons

    static func resolve(_ lessons: [Lesson], now: Date, calendar: Calendar) -> Self {
        let today = timedLessons(lessons, on: now, calendar: calendar)
        guard !today.isEmpty else { return .noLessons }

        if let current = today.first(where: { $0.start <= now && now < $0.end }) {
            let next = today.first { $0.start >= current.end }
            return .teaching(current, next: next)
        }

        if let next = today.first(where: { $0.start > now }) {
            return .upcoming(next, afterBreak: today.contains { $0.end <= now })
        }

        return .finished
    }

    static func timedLessons(_ lessons: [Lesson], on day: Date, calendar: Calendar) -> [Timed] {
        lessons
            .compactMap { lesson -> Timed? in
                guard let start = lesson.fullStartDate,
                      let end = lesson.fullEndDate,
                      end > start,
                      calendar.isDate(start, inSameDayAs: day) else { return nil }
                return Timed(lesson: lesson, start: start, end: end)
            }
            .sorted { $0.start < $1.start }
    }

    static func nextChange(after now: Date, in lessons: [Lesson], calendar: Calendar) -> Date? {
        let boundaries = timedLessons(lessons, on: now, calendar: calendar)
            .flatMap { [$0.start, $0.end] }
            .filter { $0 > now }
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        return (boundaries + [midnight].compactMap { $0 }).min()
    }
}

extension TeacherAvailability.Timed {
    nonisolated func window(before next: Self, minimum: TimeInterval = TeacherAvailabilityRules.minimumWindow) -> DateInterval? {
        guard next.start.timeIntervalSince(end) >= minimum else { return nil }
        return DateInterval(start: end, end: next.start)
    }
}

nonisolated enum TeacherAvailabilityRules {
    static let minimumWindow: TimeInterval = 30 * 60
}

nonisolated enum TeacherRoomsText {
    static func compact(_ rooms: [String]) -> String {
        let formatted = rooms
            .map { $0.formattedRoom }
            .filter { !$0.isEmpty }
        guard let first = formatted.first else { return "" }
        return formatted.count > 1 ? "\(first) +\(formatted.count - 1)" : first
    }
}
