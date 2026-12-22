import Foundation

nonisolated struct AcademicWeek: Hashable, Sendable {
    enum Term: Hashable, Sendable {
        case autumn
        case spring
    }

    let number: Int
    let term: Term

    var isEven: Bool { number.isMultiple(of: 2) }

    init?(containing date: Date, calendar: Calendar = .currentRu) {
        var calendar = calendar
        calendar.firstWeekday = 2
        guard let monday = calendar.dateInterval(of: .weekOfYear, for: date)?.start,
              let year = calendar.dateComponents([.year], from: monday).year,
              let autumnStart = Self.autumnStart(of: year, calendar: calendar) else {
            return nil
        }

        if monday >= autumnStart {
            self.init(term: .autumn, termStart: autumnStart, monday: monday, calendar: calendar)
            return
        }

        guard let summerEdge = calendar.date(byAdding: .weekOfYear, value: -1, to: autumnStart),
              monday < summerEdge,
              let previousAutumn = Self.autumnStart(of: year - 1, calendar: calendar),
              let springStart = calendar.date(
                byAdding: .weekOfYear,
                value: Self.autumnTermWeeks,
                to: previousAutumn
              ) else {
            return nil
        }

        if monday >= springStart {
            self.init(term: .spring, termStart: springStart, monday: monday, calendar: calendar)
        } else {
            self.init(term: .autumn, termStart: previousAutumn, monday: monday, calendar: calendar)
        }
    }

    init(number: Int, term: Term) {
        self.number = number
        self.term = term
    }

    private init?(term: Term, termStart: Date, monday: Date, calendar: Calendar) {
        guard let days = calendar.dateComponents([.day], from: termStart, to: monday).day else {
            return nil
        }
        self.init(number: days / 7 + 1, term: term)
    }

    static let autumnTermWeeks = 23

    static func autumnStart(of year: Int, calendar: Calendar = .currentRu) -> Date? {
        var calendar = calendar
        calendar.firstWeekday = 2
        guard let septemberFirst = calendar.date(from: DateComponents(year: year, month: 9, day: 1)),
              let monday = calendar.dateInterval(of: .weekOfYear, for: septemberFirst)?.start else {
            return nil
        }

        let daysSinceMonday = calendar.dateComponents([.day], from: monday, to: septemberFirst).day ?? 0
        return daysSinceMonday <= 3
            ? monday
            : calendar.date(byAdding: .weekOfYear, value: 1, to: monday)
    }
}

extension AcademicWeek {
    var title: String { "\(number)-я неделя" }

    var parityTitle: String { isEven ? "чётная" : "нечётная" }

    var accessibilityLabel: String { "\(title), \(parityTitle)" }
}
