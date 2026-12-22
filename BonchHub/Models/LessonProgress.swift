import Foundation

nonisolated enum LessonPhase: Equatable, Sendable {
    case upcoming
    case ongoing(progress: Double, minutesLeft: Int)
    case finished

    var minutesLeft: Int? {
        guard case .ongoing(_, let minutesLeft) = self else { return nil }
        return minutesLeft
    }

    var isOngoing: Bool { minutesLeft != nil }

    var filledFraction: Double {
        switch self {
        case .upcoming: return 0
        case .ongoing(let progress, _): return progress
        case .finished: return 1
        }
    }
}

nonisolated enum LessonProgress {
    static func phase(of lesson: DateInterval, now: Date, calendar: Calendar) -> LessonPhase? {
        guard lesson.duration > 0, calendar.isDate(lesson.start, inSameDayAs: now) else { return nil }
        guard now >= lesson.start else { return .upcoming }
        guard now < lesson.end else { return .finished }

        let elapsed = now.timeIntervalSince(lesson.start)
        let left = lesson.end.timeIntervalSince(now)
        return .ongoing(
            progress: elapsed / lesson.duration,
            minutesLeft: max(1, Int((left / 60).rounded(.up)))
        )
    }

    static func refreshDates(of lesson: DateInterval, after now: Date, calendar: Calendar) -> [Date] {
        guard lesson.duration > 0 else { return [] }

        let dayStart = calendar.startOfDay(for: lesson.start)
        guard let nextDayStart = calendar.date(byAdding: .day, value: 1, to: dayStart),
              now < nextDayStart else { return [] }

        var dates: [Date] = []
        if dayStart > now {
            dates.append(dayStart)
        }

        var tick = lesson.start
        if tick <= now {
            let passedMinutes = (now.timeIntervalSince(lesson.start) / 60).rounded(.down) + 1
            tick = lesson.start.addingTimeInterval(passedMinutes * 60)
        }
        while tick < lesson.end {
            dates.append(tick)
            tick = tick.addingTimeInterval(60)
        }

        if lesson.end > now {
            dates.append(lesson.end)
        }
        dates.append(nextDayStart)
        return dates
    }

    static func shortText(minutesLeft: Int) -> String {
        let hours = minutesLeft / 60
        let minutes = minutesLeft % 60

        switch (hours, minutes) {
        case (0, _): return "\(minutes) мин"
        case (_, 0): return "\(hours) ч"
        default: return "\(hours) ч \(minutes) мин"
        }
    }

    static func spokenText(minutesLeft: Int) -> String {
        let hours = minutesLeft / 60
        let minutes = minutesLeft % 60
        let hoursText = RussianPlural.counted(hours, "час", "часа", "часов")
        let minutesText = RussianPlural.counted(minutes, "минута", "минуты", "минут")

        switch (hours, minutes) {
        case (0, _): return minutesText
        case (_, 0): return hoursText
        default: return "\(hoursText) \(minutesText)"
        }
    }
}
