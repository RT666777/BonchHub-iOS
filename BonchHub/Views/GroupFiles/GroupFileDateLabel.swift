import Foundation

nonisolated enum GroupFileDateLabel {
    static func timestamp(
        for date: Date,
        hasTime: Bool = true,
        calendar: Calendar = .currentRu,
        now: Date = Date()
    ) -> String {
        if isSameDay(date, as: now, offset: 0, calendar: calendar) {
            guard hasTime else { return "Сегодня" }
            return date.formatted(
                Date.FormatStyle(date: .omitted, time: .shortened, locale: Formatters.ruLocale)
            )
        }

        if isSameDay(date, as: now, offset: -1, calendar: calendar) {
            return "Вчера"
        }

        if calendar.isDate(date, equalTo: now, toGranularity: .year) {
            return date.formatted(.dateTime.day().month(.abbreviated).locale(Formatters.ruLocale))
        }

        return date.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year(.twoDigits).locale(Formatters.ruLocale))
    }

    static func section(for date: Date, calendar: Calendar = .currentRu, now: Date = Date()) -> (bucket: Date, title: String) {
        let day = calendar.startOfDay(for: date)

        if isSameDay(date, as: now, offset: 0, calendar: calendar) {
            return (day, "Сегодня")
        }
        if isSameDay(date, as: now, offset: -1, calendar: calendar) {
            return (day, "Вчера")
        }

        if let weekAgo = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: now)),
           date >= weekAgo {
            let weekday = date.formatted(.dateTime.weekday(.wide).locale(Formatters.ruLocale))
            return (day, capitalizingFirstLetter(weekday))
        }

        let monthComponents = calendar.dateComponents([.year, .month], from: date)
        let month = calendar.date(from: monthComponents) ?? day
        let name = capitalizingFirstLetter(
            date.formatted(.dateTime.month(.wide).locale(Formatters.ruLocale))
        )

        guard !calendar.isDate(date, equalTo: now, toGranularity: .year), let year = monthComponents.year else {
            return (month, name)
        }

        return (month, "\(name) \(year)")
    }

    static func refreshedAt(_ date: Date, calendar: Calendar = .currentRu, now: Date = Date()) -> String {
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Formatters.ruLocale))

        if isSameDay(date, as: now, offset: 0, calendar: calendar) {
            return "Обновлено в \(time)"
        }
        if isSameDay(date, as: now, offset: -1, calendar: calendar) {
            return "Обновлено вчера в \(time)"
        }

        let day = date.formatted(.dateTime.day().month(.abbreviated).locale(Formatters.ruLocale))
        return "Обновлено \(day) в \(time)"
    }

    private static func isSameDay(_ date: Date, as reference: Date, offset: Int, calendar: Calendar) -> Bool {
        guard let shifted = calendar.date(byAdding: .day, value: offset, to: reference) else { return false }
        return calendar.isDate(date, inSameDayAs: shifted)
    }

    private static func capitalizingFirstLetter(_ value: String) -> String {
        guard let first = value.first else { return value }
        return String(first).uppercased() + value.dropFirst()
    }
}
