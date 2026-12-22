import Foundation

struct SemesterScheduleRequest: Encodable {
    let group: Int
}

struct SemesterScheduleResponse: Codable {
    let groupId: Int
    let term: SemesterTerm
    let coverage: SemesterCoverage
    let weeks: [SemesterScheduleWeekResponse]

    enum CodingKeys: String, CodingKey {
        case groupId = "group_id"
        case term, coverage, weeks
    }
}

struct SemesterScheduleWeekResponse: Codable {
    let weekStart: String
    let known: Bool
    let checkedAt: String?
    let days: [[ServerPair]]

    enum CodingKeys: String, CodingKey {
        case weekStart = "week_start"
        case known
        case checkedAt = "checked_at"
        case days
    }
}

enum SemesterWeekState: Equatable {
    case outsideTerm
    case notCollected
    case collected(lessons: [Lesson])
}

struct SemesterSchedule {
    let groupId: Int
    let term: SemesterTerm
    let coverage: SemesterCoverage

    private let weeks: [String: SemesterWeekState]
    private let calendar: Calendar
    private let dayFormatter: DateFormatter

    init(response: SemesterScheduleResponse, calendar: Calendar = .currentRu) {
        let dayFormatter = Formatters.makeServerDateFormatter()

        self.groupId = response.groupId
        self.term = response.term
        self.coverage = response.coverage
        self.calendar = calendar
        self.dayFormatter = dayFormatter

        var weeks: [String: SemesterWeekState] = [:]
        for week in response.weeks {
            guard let monday = dayFormatter.date(from: week.weekStart) else { continue }
            weeks[week.weekStart] = Self.state(of: week, monday: monday, calendar: calendar)
        }
        self.weeks = weeks
    }

    func state(forWeekContaining date: Date) -> SemesterWeekState {
        guard let monday = calendar.dateInterval(of: .weekOfYear, for: date)?.start else {
            return .outsideTerm
        }
        return weeks[dayFormatter.string(from: monday)] ?? .outsideTerm
    }

    func lessons(forWeekContaining date: Date) -> [Lesson]? {
        guard case let .collected(lessons) = state(forWeekContaining: date) else { return nil }
        return lessons
    }

    var lastDay: Date? { dayFormatter.date(from: term.endsOn) }

    func hasEnded(at now: Date) -> Bool {
        guard let lastDay else { return false }
        return calendar.startOfDay(for: now) > lastDay
    }

    private static func state(
        of week: SemesterScheduleWeekResponse,
        monday: Date,
        calendar: Calendar
    ) -> SemesterWeekState {
        let lessons = week.days.prefix(7).enumerated().flatMap { offset, pairs -> [Lesson] in
            guard let day = calendar.date(byAdding: .day, value: offset, to: monday) else { return [] }
            return Lesson.dayLessons(from: pairs, on: day)
        }

        guard week.known || !lessons.isEmpty else { return .notCollected }
        return .collected(lessons: lessons.sorted(by: Lesson.isOrderedBefore))
    }
}
