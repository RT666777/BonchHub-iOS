import SwiftUI

struct ScheduleWeekCaption: Equatable {
    let dates: String
    let shortDates: String
    let week: AcademicWeek?

    init(weekStart: Date, calendar: Calendar = .currentRu) {
        let end = calendar.date(byAdding: .day, value: 5, to: weekStart) ?? weekStart
        let sameMonth = calendar.isDate(weekStart, equalTo: end, toGranularity: .month)
        let startDay = calendar.component(.day, from: weekStart)

        dates = sameMonth
            ? "\(startDay)–\(Formatters.fullDate.string(from: end))"
            : "\(Formatters.fullDate.string(from: weekStart)) – \(Formatters.fullDate.string(from: end))"
        shortDates = sameMonth
            ? "\(startDay)–\(Self.shortDate.string(from: end))"
            : "\(Self.shortDate.string(from: weekStart)) – \(Self.shortDate.string(from: end))"
        week = AcademicWeek(containing: weekStart, calendar: calendar)
    }

    private static let shortDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Formatters.ruLocale
        formatter.dateFormat = "d MMM"
        return formatter
    }()

    var accessibilityLabel: String {
        guard let week else { return dates }
        return "\(dates), \(week.accessibilityLabel)"
    }
}

struct ScheduleWeekCaptionText: View {
    let caption: ScheduleWeekCaption

    var body: some View {
        ViewThatFits(in: .horizontal) {
            line(dates: caption.dates, weekTitle: caption.week?.title)
            line(dates: caption.dates, weekTitle: caption.week.map { "\($0.number)-я" })
            line(dates: caption.shortDates, weekTitle: caption.week.map { "\($0.number)-я" })
                .minimumScaleFactor(0.8)
        }
    }

    private func line(dates: String, weekTitle: String?) -> some View {
        Group {
            if let week = caption.week, let weekTitle {
                Text("\(dates) · \(weekTitle), \(week.parityTitle)")
            } else {
                Text(dates)
            }
        }
        .lineLimit(1)
    }
}
