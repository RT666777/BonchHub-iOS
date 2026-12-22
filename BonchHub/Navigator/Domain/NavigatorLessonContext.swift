import Foundation

struct NavigatorLessonContext: Equatable {
    struct Entry: Equatable {
        let lesson: Lesson
        let place: MapPlace
        let start: Date
        let end: Date
    }

    var current: Entry?
    var next: Entry?

    static let empty = NavigatorLessonContext()

    static let lingerInterval: TimeInterval = 20 * 60

    static func make(
        lessons: [Lesson],
        now: Date,
        calendar: Calendar,
        place: (String) -> MapPlace?
    ) -> NavigatorLessonContext {
        let entries: [Entry] = lessons.compactMap { lesson in
            guard calendar.isDate(lesson.date, inSameDayAs: now),
                  let start = lesson.fullStartDate,
                  let end = lesson.fullEndDate, end > start,
                  let mapped = place(lesson.room) else { return nil }
            return Entry(lesson: lesson, place: mapped, start: start, end: end)
        }
        .sorted { $0.start < $1.start }

        let current = entries.last { $0.start <= now && now < $0.end.addingTimeInterval(lingerInterval) }
        let next = entries.first { $0.start > now }
        return NavigatorLessonContext(current: current, next: next)
    }
}

@MainActor
enum NavigatorLessonSource {
    static func context(now: Date = Date(), map: BuildingMap, places: PlaceDirectory) -> NavigatorLessonContext {
        let lessons = SharedScheduleManager().loadSchedule(for: now) ?? []
        guard !lessons.isEmpty else { return .empty }

        let locator = ScheduleRoomLocator(map: map)
        return NavigatorLessonContext.make(lessons: lessons, now: now, calendar: .currentRu) { room in
            guard case .success(let node) = locator.locate(scheduleRoom: room) else { return nil }
            return places.place(node.id)
        }
    }
}
