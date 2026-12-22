import Foundation

nonisolated enum RetryMomentFormatter {
    static func phrase(until date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let seconds = max(1, Int(date.timeIntervalSince(now).rounded(.up)))
        if seconds < 60 {
            return "через \(seconds) с"
        }
        if seconds <= 59 * 60 {
            let minutes = (seconds + 59) / 60
            return minutes == 1 ? "через минуту" : "через \(minutes) мин"
        }

        let time = date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        if calendar.isDate(date, inSameDayAs: now) {
            return "сегодня в \(time)"
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return "завтра в \(time)"
        }
        let day = date.formatted(.dateTime.locale(Locale(identifier: "ru_RU")).day().month(.wide))
        return "\(day) в \(time)"
    }

    static func retrySentence(until date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard date > now else { return "Можно попробовать снова." }
        return "Попробуйте снова \(phrase(until: date, now: now, calendar: calendar))."
    }
}
