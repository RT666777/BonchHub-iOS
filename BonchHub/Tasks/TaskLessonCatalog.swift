import Foundation

@MainActor
enum TaskLessonCatalog {
    static let horizonWeeks = 5

    struct Group: Identifiable {
        let day: Date
        let lessons: [TaskLessonLink]
        var id: Date { day }
    }

    static var currentGroup: (id: Int, name: String)? {
        guard let group = SharedScheduleManager().selectedGroup, let id = Int(group.group_id) else { return nil }
        return (id, group.group_name)
    }

    static func upcoming(from now: Date = Date()) -> [TaskLessonLink] {
        guard let group = currentGroup else { return [] }
        let calendar = Calendar.currentRu
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }
        let manager = SharedScheduleManager()
        var result: [TaskLessonLink] = []
        var seen = Set<TaskLessonKey>()
        for offset in 0..<horizonWeeks {
            guard let weekStart = calendar.date(byAdding: .weekOfYear, value: offset, to: thisWeek) else { continue }
            let lessons = manager.loadSchedule(for: weekStart)
                ?? SemesterScheduleStore.shared.schedule?.lessons(forWeekContaining: weekStart)
                ?? []
            for lesson in lessons {
                guard let link = TaskLessonLink(lesson: lesson, groupID: group.id, groupName: group.name),
                      link.startsAt > now,
                      seen.insert(link.key).inserted else { continue }
                result.append(link)
            }
        }
        return result.sorted { $0.startsAt < $1.startsAt }
    }

    static func grouped(_ lessons: [TaskLessonLink]) -> [Group] {
        let calendar = Calendar.currentRu
        let byDay = Dictionary(grouping: lessons) { calendar.startOfDay(for: $0.day) }
        return byDay.keys.sorted().map { Group(day: $0, lessons: byDay[$0] ?? []) }
    }

    static func nextOccurrence(after lesson: TaskLessonLink, now: Date = Date()) -> TaskLessonLink? {
        let subject = TaskLessonKey.subjectKey(lesson.subject)
        let type = TaskLessonKey.typeKey(lesson.type)
        let after = max(lesson.startsAt, now)
        return upcoming(from: now).first { candidate in
            candidate.startsAt > after
                && TaskLessonKey.subjectKey(candidate.subject) == subject
                && TaskLessonKey.typeKey(candidate.type) == type
        }
    }

    static func nextLesson(subject: String, now: Date = Date()) -> TaskLessonLink? {
        let key = TaskLessonKey.subjectKey(subject)
        return upcoming(from: now).first { TaskLessonKey.subjectKey($0.subject) == key && $0.startsAt > now }
    }

    static func shortDescription(_ lesson: TaskLessonLink) -> String {
        let calendar = Calendar.currentRu
        let day = TaskDueText.dayLabel(lesson.day, now: Date(), calendar: calendar, omitNear: false) ?? ""
        return "\(day), \(lesson.timeStart)"
    }
}
