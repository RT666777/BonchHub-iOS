import Foundation

nonisolated enum TaskSection: Hashable, Sendable {
    case overdue
    case today
    case tomorrow
    case thisWeek
    case later
    case noDate
    case subject(key: String, title: String)
    case completed

    var title: String {
        switch self {
        case .overdue: return "Просрочено"
        case .today: return "Сегодня"
        case .tomorrow: return "Завтра"
        case .thisWeek: return "На этой неделе"
        case .later: return "Позже"
        case .noDate: return "Без срока"
        case let .subject(_, title): return title
        case .completed: return "Выполнено"
        }
    }
}

nonisolated struct TaskListOptions: Equatable, Codable, Sendable {
    enum Grouping: String, Codable, Sendable {
        case byDue
        case bySubject
    }

    var grouping: Grouping = .byDue
    var showsCompleted = true
    var onlyLessonTasks = false
}

nonisolated enum TaskBuckets {
    struct Section: Equatable, Sendable {
        let section: TaskSection
        let taskIDs: [String]
    }

    static func isOverdue(_ task: TaskItem, now: Date, calendar: Calendar) -> Bool {
        guard !task.isCompleted, let moment = task.dueMoment else { return false }
        if task.due.isAllDay {
            return calendar.startOfDay(for: moment) < calendar.startOfDay(for: now)
        }
        return moment < now
    }

    static func section(for task: TaskItem, now: Date, calendar: Calendar) -> TaskSection {
        if task.isCompleted { return .completed }
        guard let moment = task.dueMoment else { return .noDate }
        if isOverdue(task, now: now, calendar: calendar) { return .overdue }
        let today = calendar.startOfDay(for: now)
        let day = calendar.startOfDay(for: moment)
        if day == today { return .today }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: today), day == tomorrow { return .tomorrow }
        if let week = calendar.dateInterval(of: .weekOfYear, for: now), moment < week.end { return .thisWeek }
        return .later
    }

    static func sections(
        _ tasks: [TaskItem],
        options: TaskListOptions,
        searchText: String = "",
        now: Date,
        calendar: Calendar
    ) -> [Section] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let visible = tasks.filter { task in
            if options.onlyLessonTasks, task.lesson == nil { return false }
            if !query.isEmpty {
                let haystack = [task.title, task.notes ?? "", task.lesson?.subject ?? ""].joined(separator: " ").lowercased()
                if !haystack.contains(query) { return false }
            }
            return true
        }

        var open: [TaskSection: [TaskItem]] = [:]
        var completed: [TaskItem] = []
        for task in visible {
            if task.isCompleted {
                completed.append(task)
                continue
            }
            let section: TaskSection
            switch options.grouping {
            case .byDue:
                section = self.section(for: task, now: now, calendar: calendar)
            case .bySubject:
                if let lesson = task.lesson {
                    section = .subject(key: TaskLessonKey.subjectKey(lesson.subject), title: lesson.subject)
                } else {
                    section = .noDate
                }
            }
            open[section, default: []].append(task)
        }

        let order: [TaskSection]
        switch options.grouping {
        case .byDue:
            order = [.overdue, .today, .tomorrow, .thisWeek, .later, .noDate]
        case .bySubject:
            let subjects = open.keys.filter { if case .subject = $0 { return true } else { return false } }
            order = subjects.sorted { lhs, rhs in
                let left = open[lhs]?.compactMap(\.dueMoment).min() ?? .distantFuture
                let right = open[rhs]?.compactMap(\.dueMoment).min() ?? .distantFuture
                if left != right { return left < right }
                return lhs.title < rhs.title
            } + [.noDate]
        }

        var result: [Section] = order.compactMap { section in
            guard let items = open[section], !items.isEmpty else { return nil }
            let sorted = items.sorted(by: isOrderedBefore)
            return Section(section: section, taskIDs: sorted.map(\.clientID))
        }
        if options.showsCompleted, !completed.isEmpty {
            let sorted = completed.sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
            result.append(Section(section: .completed, taskIDs: sorted.map(\.clientID)))
        }
        return result
    }

    static func isOrderedBefore(_ lhs: TaskItem, _ rhs: TaskItem) -> Bool {
        let left = lhs.dueMoment ?? .distantFuture
        let right = rhs.dueMoment ?? .distantFuture
        if left != right { return left < right }
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
        return lhs.clientID < rhs.clientID
    }

    static func nextBoundary(after now: Date, tasks: [TaskItem], calendar: Calendar) -> Date {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        let nextDue = tasks.lazy
            .filter { !$0.isCompleted && !$0.due.isAllDay }
            .compactMap(\.dueMoment)
            .filter { $0 > now }
            .min()
        return min(tomorrow, nextDue ?? tomorrow)
    }
}

nonisolated enum TaskDueText {
    enum Tone: Sendable {
        case normal
        case soon
        case overdue
    }

    struct Text: Equatable, Sendable {
        let string: String
        let tone: Tone
    }

    static func text(for task: TaskItem, in section: TaskSection?, now: Date, calendar: Calendar) -> Text? {
        guard let moment = task.dueMoment else { return nil }
        let overdue = TaskBuckets.isOverdue(task, now: now, calendar: calendar)
        let isLesson = task.lesson != nil
        let tone: Tone = overdue ? .overdue : (isSoon(moment, now: now) && !task.due.isAllDay ? .soon : .normal)

        if task.due.isAllDay {
            let label = dayLabel(moment, now: now, calendar: calendar, omitNear: section == .today || section == .tomorrow)
            return Text(string: label ?? "Весь день", tone: tone)
        }

        if !overdue, !task.isCompleted, moment.timeIntervalSince(now) < 6 * 3600 {
            let relative = relativeText(until: moment, now: now)
            return Text(string: isLesson ? "к паре \(relative)" : relative, tone: tone)
        }

        let time = timeString(moment, calendar: calendar)
        let omitDay = section == .today || section == .tomorrow
        let day = dayLabel(moment, now: now, calendar: calendar, omitNear: omitDay)
        let when = [day, time].compactMap { $0 }.joined(separator: ", ")
        return Text(string: isLesson && !overdue ? "к паре · \(when)" : when, tone: tone)
    }

    private static func isSoon(_ moment: Date, now: Date) -> Bool {
        let interval = moment.timeIntervalSince(now)
        return interval >= 0 && interval < 3 * 3600
    }

    static func relativeText(until moment: Date, now: Date) -> String {
        let minutes = Int((moment.timeIntervalSince(now) / 60).rounded(.up))
        if minutes <= 0 { return "сейчас" }
        if minutes < 60 { return "через \(minutes) мин" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "через \(hours) ч" : "через \(hours) ч \(rest) мин"
    }

    static func timeString(_ moment: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: moment)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    static func dayLabel(_ moment: Date, now: Date, calendar: Calendar, omitNear: Bool) -> String? {
        let today = calendar.startOfDay(for: now)
        let day = calendar.startOfDay(for: moment)
        let offset = calendar.dateComponents([.day], from: today, to: day).day ?? 0
        switch offset {
        case 0: return omitNear ? nil : "Сегодня"
        case 1: return omitNear ? nil : "Завтра"
        case -1: return "Вчера"
        default:
            let sameYear = calendar.component(.year, from: day) == calendar.component(.year, from: today)
            var style = Date.FormatStyle(date: .omitted, time: .omitted, locale: Locale(identifier: "ru_RU"), calendar: calendar, timeZone: calendar.timeZone)
                .weekday(.abbreviated).day().month(.abbreviated)
            if !sameYear { style = style.year() }
            return moment.formatted(style)
        }
    }

    static func lessonLine(_ link: TaskLessonLink) -> String {
        "\(link.shortSubject) · \(link.lessonType.rawValue)"
    }

    static func lessonStateText(_ link: TaskLessonLink, calendar: Calendar) -> String? {
        switch link.state {
        case .ok: return nil
        case .moved: return "Пару перенесли"
        case .cancelled: return "Пару отменили"
        }
    }
}
