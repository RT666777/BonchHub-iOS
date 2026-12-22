import Foundation
import SwiftUI

nonisolated struct RoomDayResponse: Codable, Sendable {
    struct Group: Codable, Sendable {
        let group_id: Int
        let group_name: String?
    }

    struct Lesson: Codable, Sendable {
        let pair_number: String
        let time_start: String
        let time_end: String
        let subject: String
        let type: String
        let teacher: String
        let groups: [Group]
    }

    let room: String
    let date: String
    let complete: Bool
    let lessons: [Lesson]
}

nonisolated enum RoomOccupancyRooms {
    static func physical(in room: String) -> [String] {
        room.formattedRoom
            .components(separatedBy: CharacterSet(charactersIn: ";,"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { component in component.contains(where: \.isNumber) }
    }
}

nonisolated struct RoomLesson: Identifiable, Equatable, Hashable, Sendable, TeacherScheduledLesson {
    struct StudentGroup: Equatable, Hashable, Sendable, Identifiable {
        let id: Int
        let name: String

        var displayName: String { name.isEmpty ? "Группа \(id)" : name }
    }

    let date: Date
    let number: String
    let startTime: String
    let endTime: String
    let subject: String
    let type: LessonType
    let teacher: String
    let groups: [StudentGroup]

    var id: String { "\(startTime)-\(number)-\(subject)-\(type.rawValue)-\(teacher)" }

    var fullStartDate: Date? { LessonTime.moment(startTime, on: date) }
    var fullEndDate: Date? { LessonTime.moment(endTime, on: date) }

    var groupsText: String {
        let names = groups.map(\.displayName)
        guard names.count > 2 else { return names.joined(separator: ", ") }
        return names.prefix(2).joined(separator: ", ") + " +\(names.count - 2)"
    }

    func matches(start: String?) -> Bool {
        guard let start, !start.isEmpty else { return false }
        return LessonTime.start(of: start) == startTime
    }
}

nonisolated struct RoomDay: Equatable, Sendable {
    let room: String
    let day: Date
    let isComplete: Bool
    let lessons: [RoomLesson]

    static func make(from response: RoomDayResponse, calendar: Calendar) -> RoomDay? {
        guard let parsed = Formatters.makeServerDateFormatter().date(from: response.date) else { return nil }
        let day = calendar.startOfDay(for: parsed)

        let lessons = response.lessons.map { lesson in
            RoomLesson(
                date: day,
                number: lesson.pair_number.trimmingCharacters(in: .whitespaces),
                startTime: LessonTime.start(of: lesson.time_start),
                endTime: LessonTime.start(of: lesson.time_end),
                subject: lesson.subject,
                type: LessonType.from(serverType: lesson.type),
                teacher: lesson.teacher,
                groups: lesson.groups.map {
                    RoomLesson.StudentGroup(
                        id: $0.group_id,
                        name: ($0.group_name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                }
            )
        }
        return RoomDay(room: response.room, day: day, isComplete: response.complete, lessons: lessons)
    }
}

nonisolated enum RoomTimelineItem: Identifiable, Equatable, Sendable {
    case lesson(RoomLesson)
    case free(from: String, until: String?, minutes: Int?)

    var id: String {
        switch self {
        case .lesson(let lesson): return "lesson-\(lesson.id)"
        case .free(let from, let until, _): return "free-\(from)-\(until ?? "end")"
        }
    }
}

nonisolated enum RoomTimeline {
    static let dayStart = "09:00"

    static func items(for day: RoomDay) -> [RoomTimelineItem] {
        let minimum = Int(TeacherAvailabilityRules.minimumWindow / 60)
        var items: [RoomTimelineItem] = []
        var cursor: String? = nil

        for lesson in day.lessons {
            let gapStart = cursor ?? dayStart
            if let gap = minutesBetween(gapStart, lesson.startTime), gap >= minimum {
                items.append(.free(from: gapStart, until: lesson.startTime, minutes: gap))
            }
            items.append(.lesson(lesson))
            if let end = lesson.endTime.nilIfEmpty,
               cursor.map({ (minutesBetween($0, end) ?? 0) > 0 }) ?? true {
                cursor = end
            }
        }

        if day.isComplete, let cursor, !day.lessons.isEmpty {
            items.append(.free(from: cursor, until: nil, minutes: nil))
        }
        return items
    }

    static func minutesBetween(_ start: String, _ end: String) -> Int? {
        guard let from = minutes(of: start), let to = minutes(of: end) else { return nil }
        return to - from
    }

    private static func minutes(of time: String) -> Int? {
        let parts = time.split(separator: ":")
        guard parts.count == 2, let hours = Int(parts[0]), let minutes = Int(parts[1]) else { return nil }
        return hours * 60 + minutes
    }
}

nonisolated enum RoomAfterLesson: Equatable, Sendable {
    case occupied(next: RoomLesson)
    case freeUntil(next: RoomLesson)
    case freeRestOfDay
    case unknown

    static func make(after lessonEnd: String, lessonStart: String, in day: RoomDay) -> RoomAfterLesson {
        let minimum = Int(TeacherAvailabilityRules.minimumWindow / 60)
        let next = day.lessons.first { lesson in
            !lesson.matches(start: lessonStart)
                && (RoomTimeline.minutesBetween(lessonEnd, lesson.startTime) ?? -1) >= 0
        }
        guard let next else { return day.isComplete ? .freeRestOfDay : .unknown }

        let gap = RoomTimeline.minutesBetween(lessonEnd, next.startTime) ?? 0
        return gap < minimum ? .occupied(next: next) : .freeUntil(next: next)
    }
}

nonisolated enum RoomNowStatus: Equatable, Sendable {
    case occupied(RoomLesson, next: RoomLesson?, nextIsAdjacent: Bool, progress: Double?, minutesLeft: Int?)
    case freeUntil(RoomLesson, minutesLeft: Int?)
    case freeRestOfDay
    case noLessons

    static func make(_ day: RoomDay, now: Date, calendar: Calendar) -> RoomNowStatus {
        switch TeacherAvailability.resolve(day.lessons, now: now, calendar: calendar) {
        case .teaching(let current, let next):
            var progress: Double?
            var minutesLeft: Int?
            if case .ongoing(let fraction, let left) = LessonProgress.phase(of: current.interval, now: now, calendar: calendar) {
                progress = fraction
                minutesLeft = left
            }
            let adjacent = next.map { current.window(before: $0) == nil } ?? false
            return .occupied(current.lesson, next: next?.lesson, nextIsAdjacent: adjacent, progress: progress, minutesLeft: minutesLeft)
        case .upcoming(let next, _):
            let left = max(1, Int((next.start.timeIntervalSince(now) / 60).rounded(.up)))
            return .freeUntil(next.lesson, minutesLeft: left)
        case .finished:
            return .freeRestOfDay
        case .noLessons:
            return .noLessons
        }
    }
}

nonisolated struct RoomNowSchedule: TimelineSchedule {
    let lessons: [RoomLesson]

    func entries(from startDate: Date, mode: Mode) -> [Date] {
        let calendar = Calendar.currentRu
        let today = TeacherAvailability.timedLessons(lessons, on: startDate, calendar: calendar)
        var ticks = today.flatMap {
            LessonProgress.refreshDates(of: $0.interval, after: startDate, calendar: calendar)
        }
        if let next = today.first(where: { $0.start > startDate }) {
            var tick = startDate.addingTimeInterval(60 - startDate.timeIntervalSince1970.truncatingRemainder(dividingBy: 60))
            while tick < next.start {
                ticks.append(tick)
                tick = tick.addingTimeInterval(60)
            }
        }
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: startDate))
        return [startDate] + Set(ticks + [midnight].compactMap { $0 }).sorted()
    }
}

private extension String {
    nonisolated var nilIfEmpty: String? { isEmpty ? nil : self }
}
