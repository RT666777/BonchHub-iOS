import Foundation

struct Formatters {
    nonisolated static let ruLocale = Locale(identifier: "ru_RU")

    nonisolated static let posixLocale = Locale(identifier: "en_US_POSIX")

    static let dayName: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = ruLocale
        formatter.dateFormat = "EEEE"
        return formatter
    }()
    
    static let shortDayName: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = ruLocale
        formatter.dateFormat = "EE"
        return formatter
    }()
    
    static let dayMonth: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = ruLocale
        formatter.dateFormat = "dd.MM"
        return formatter
    }()
    
    static let fullDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = ruLocale
        formatter.dateFormat = "d MMMM"
        return formatter
    }()

    static let fullDateWithYear: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = ruLocale
        formatter.dateFormat = "d MMMM yyyy"
        return formatter
    }()

    static let weekdayDayMonth: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = ruLocale
        formatter.dateFormat = "EEEE, d MMMM"
        return formatter
    }()

    static func dayTitle(for date: Date) -> String {
        let text = weekdayDayMonth.string(from: date)
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }

    static let serverDate: DateFormatter = makeFixedFormatter(format: serverDateFormat)

    nonisolated static let serverDateFormat = "yyyy-MM-dd"

    nonisolated static func makeServerDateFormatter() -> DateFormatter {
        makeFixedFormatter(format: serverDateFormat)
    }

    static let serverDayFirstDate: DateFormatter = makeFixedFormatter(format: "dd.MM.yyyy")

    nonisolated private static func makeFixedFormatter(format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = posixLocale
        formatter.dateFormat = format
        return formatter
    }
}

extension Calendar {
    nonisolated static var currentRu: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Formatters.ruLocale
        calendar.firstWeekday = 2
        return calendar
    }
}
