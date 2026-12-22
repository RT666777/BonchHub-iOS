import Foundation

nonisolated struct TeachersDayResponse: Codable, Sendable {
    struct Lesson: Codable, Sendable {
        let pair_number: String
        let time_start: String
        let time_end: String
        let type: String
        let rooms: [String]
    }

    struct Teacher: Codable, Sendable {
        let teacher_id: Int
        let lessons: [Lesson]
    }

    let date: String
    let teachers: [Teacher]
}

nonisolated struct TeacherDaySlot: Codable, Equatable, Hashable, Sendable, TeacherScheduledLesson {
    let date: Date
    let startTime: String
    let endTime: String
    let type: LessonType
    let rooms: [String]

    var fullStartDate: Date? { LessonTime.moment(startTime, on: date) }
    var fullEndDate: Date? { LessonTime.moment(endTime, on: date) }
}

nonisolated struct TeacherDaySchedule: Codable, Equatable, Sendable {
    let day: Date
    let slotsByTeacher: [Int: [TeacherDaySlot]]

    static func empty(on day: Date) -> TeacherDaySchedule {
        TeacherDaySchedule(day: day, slotsByTeacher: [:])
    }

    static func make(from response: TeachersDayResponse, calendar: Calendar) -> TeacherDaySchedule? {
        guard let parsed = Formatters.makeServerDateFormatter().date(from: response.date) else { return nil }
        let day = calendar.startOfDay(for: parsed)

        var slots: [Int: [TeacherDaySlot]] = [:]
        for teacher in response.teachers {
            let lessons = teacher.lessons.compactMap { lesson -> TeacherDaySlot? in
                let start = lesson.time_start.trimmingCharacters(in: .whitespaces)
                let end = lesson.time_end.trimmingCharacters(in: .whitespaces)
                guard !start.isEmpty, !end.isEmpty else { return nil }
                return TeacherDaySlot(
                    date: day,
                    startTime: start,
                    endTime: end,
                    type: LessonType.from(serverType: lesson.type),
                    rooms: lesson.rooms
                )
            }
            if !lessons.isEmpty {
                slots[teacher.teacher_id, default: []].append(contentsOf: lessons)
            }
        }
        return TeacherDaySchedule(day: day, slotsByTeacher: slots)
    }
}

nonisolated enum TeacherListStatus: Equatable, Sendable {
    case teaching(until: String, rooms: [String], type: LessonType)
    case upcoming(at: String, rooms: [String], type: LessonType)

    static func make(_ slots: [TeacherDaySlot], now: Date, calendar: Calendar) -> TeacherListStatus? {
        switch TeacherAvailability.resolve(slots, now: now, calendar: calendar) {
        case .teaching(let current, _):
            let slot = current.lesson
            return .teaching(until: slot.endTime, rooms: slot.rooms, type: slot.type)
        case .upcoming(let next, _):
            let slot = next.lesson
            return .upcoming(at: slot.startTime, rooms: slot.rooms, type: slot.type)
        case .finished, .noLessons:
            return nil
        }
    }

    var title: String {
        switch self {
        case .teaching(let until, _, let type):
            if let locative = type.sessionLocative { return "На \(locative) до \(until)" }
            return "На паре до \(until)"
        case .upcoming(let at, _, let type):
            if type.isSessionEvent { return "\(type.rawValue) с \(at)" }
            return "Пара с \(at)"
        }
    }

    var roomsText: String { TeacherRoomsText.compact(rooms) }

    var type: LessonType {
        switch self {
        case .teaching(_, _, let type), .upcoming(_, _, let type): return type
        }
    }

    var isTeaching: Bool {
        if case .teaching = self { return true }
        return false
    }

    var spokenText: String {
        let lead = title.prefix(1).lowercased() + title.dropFirst()
        let formatted = rooms.map(\.formattedRoom).filter { !$0.isEmpty }
        switch formatted.count {
        case 0: return lead
        case 1: return "\(lead), аудитория \(formatted[0])"
        default: return "\(lead), аудитории \(formatted.joined(separator: ", "))"
        }
    }

    private var rooms: [String] {
        switch self {
        case .teaching(_, let rooms, _), .upcoming(_, let rooms, _): return rooms
        }
    }
}
