import Foundation

enum ChatDateFormatter {
    private static let calendar = Calendar(identifier: .gregorian)

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = .current
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let listDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = .current
        formatter.dateFormat = "d MMM"
        return formatter
    }()

    private static let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = .current
        formatter.dateFormat = "dd.MM.yy"
        return formatter
    }()

    private static let sectionFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = .current
        formatter.dateFormat = "d MMMM"
        return formatter
    }()

    private static let viewerDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = .current
        formatter.dateFormat = "d MMMM"
        return formatter
    }()

    private static let viewerDayWithYearFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = .current
        formatter.dateFormat = "d MMMM yyyy"
        return formatter
    }()

    static func viewerTimestamp(for date: Date, now: Date = Date()) -> String {
        let calendar = Calendar.current
        let day: String
        if calendar.isDateInToday(date) {
            day = "Сегодня"
        } else if calendar.isDateInYesterday(date) {
            day = "Вчера"
        } else if calendar.isDate(date, equalTo: now, toGranularity: .year) {
            day = viewerDayFormatter.string(from: date)
        } else {
            day = viewerDayWithYearFormatter.string(from: date)
        }
        return "\(day), \(timeFormatter.string(from: date))"
    }

    static func parse(date: String, time: String) -> Date? {
        let dateParts = numericParts(in: date)
        guard dateParts.count >= 3 else { return nil }

        let timeParts = numericParts(in: time)

        let year: Int
        let month: Int
        let day: Int

        if String(dateParts[0]).count == 4 {
            year = dateParts[0]
            month = dateParts[1]
            day = dateParts[2]
        } else {
            day = dateParts[0]
            month = dateParts[1]
            let parsedYear = dateParts[2]
            year = parsedYear < 100 ? 2000 + parsedYear : parsedYear
        }

        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = .current
        components.year = year
        components.month = month
        components.day = day
        components.hour = timeParts.count > 0 ? timeParts[0] : 0
        components.minute = timeParts.count > 1 ? timeParts[1] : 0
        components.second = timeParts.count > 2 ? timeParts[2] : 0

        return calendar.date(from: components)
    }

    static func listTimestamp(for date: Date?, rawDate: String, rawTime: String, now: Date = Date()) -> String {
        guard let date else {
            let fallback = rawDate.trimmingCharacters(in: .whitespacesAndNewlines)
            return fallback.isEmpty ? rawTime.trimmingCharacters(in: .whitespacesAndNewlines) : fallback
        }

        let calendar = Calendar.current

        if calendar.isDateInToday(date) {
            return timeFormatter.string(from: date)
        }

        if calendar.isDate(date, equalTo: now, toGranularity: .year) {
            return listDayFormatter.string(from: date)
        }

        return shortDateFormatter.string(from: date)
    }

    static func bubbleTimestamp(for date: Date?, rawTime: String) -> String {
        guard let date else {
            return rawTime.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return timeFormatter.string(from: date)
    }

    static func sectionTitle(for date: Date?, rawDate: String, now: Date = Date()) -> String {
        guard let date else {
            return rawDate.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let calendar = Calendar.current

        if calendar.isDateInToday(date) {
            return "Сегодня"
        }

        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "Вчера"
        }

        return sectionFormatter.string(from: date).capitalized
    }

    static func dayIdentifier(for date: Date?, rawDate: String) -> String {
        guard let date else {
            return rawDate.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 0
        let month = components.month ?? 0
        let day = components.day ?? 0
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    private static func numericParts(in string: String) -> [Int] {
        string
            .components(separatedBy: CharacterSet.decimalDigits.inverted)
            .compactMap { part in
                guard !part.isEmpty else { return nil }
                return Int(part)
            }
    }
}
