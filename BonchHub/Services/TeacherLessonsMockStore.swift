import Foundation

enum TeacherLessonsMockStore {
    static func lessons(forTeacherID teacherID: Int, now: Date = Date()) -> [TeacherLesson] {
        let calendar = Calendar.currentRu
        return lessons(forTeacherID: teacherID, anchor: anchor(for: now, calendar: calendar), calendar: calendar)
    }

    static func lessons(forTeacherID teacherID: Int, anchor: Date, calendar: Calendar) -> [TeacherLesson] {
        let builder = Builder(anchor: anchor, calendar: calendar)
        let subject = subjects[teacherID] ?? "Математический анализ"

        var lessons: [TeacherLesson]
        switch Scenario(teacherID: teacherID) {
        case .teaching:
            lessons = [
                builder.today(-50, 45, subject, .lecture, rooms: ["401/1", "401/1", "401/1"]),
                builder.today(80, 175, subject, .practice, rooms: ["504/2"])
            ].compactMap { $0 }
        case .onBreak:
            lessons = [
                builder.today(-120, -25, subject, .lecture, rooms: ["205/1"]),
                builder.today(20, 115, subject, .lab, rooms: ["410/1", "412/1"])
            ].compactMap { $0 }
        case .laterToday:
            lessons = [
                builder.today(90, 185, subject, .practice, rooms: ["303/2"])
            ].compactMap { $0 }
        case .finished:
            lessons = [
                builder.today(-200, -105, subject, .lecture, rooms: ["101/1"]),
                builder.today(-95, -10, subject, .practice, rooms: ["101/1"]),
                builder.later(days: 1, "09:00 - 10:35", subject, .lecture, rooms: ["401/1"])
            ].compactMap { $0 }
        case .noLessons:
            lessons = []
        }

        lessons.append(builder.later(days: 2, "10:45 - 12:20", subject, .practice, rooms: ["504/2"]))

        lessons.append(builder.later(days: 6, "13:00 - 13:45", subject, .consultation, rooms: ["338/1"]))
        lessons.append(builder.later(days: 7, "10:45 - 14:35", subject, .exam, rooms: ["338/1", "338/1"]))
        return lessons
    }

    private enum Scenario: CaseIterable {
        case teaching
        case onBreak
        case laterToday
        case finished
        case noLessons

        init(teacherID: Int) {
            let all = Self.allCases
            let index = ((teacherID - 1) % all.count + all.count) % all.count
            self = all[index]
        }
    }

    private static let subjects: [Int: String] = [
        1: "Разработка под iOS",
        2: "Сетевые технологии",
        3: "Swift Concurrency",
        4: "Архитектура мобильных приложений",
        5: "UI/UX проектирование"
    ]

    private static var cachedAnchor: Date?

    private static func anchor(for now: Date, calendar: Calendar) -> Date {
        if let cachedAnchor, calendar.isDate(cachedAnchor, inSameDayAs: now) {
            return cachedAnchor
        }
        let minute = calendar.dateInterval(of: .minute, for: now)?.start ?? now
        cachedAnchor = minute
        return minute
    }

    private struct Builder {
        let anchor: Date
        let calendar: Calendar

        private static let minimumDuration: TimeInterval = 15 * 60
        private static let furthestAhead: Double = 185
        private static let furthestBehind: Double = 200

        func today(
            _ startOffset: Int,
            _ endOffset: Int,
            _ subject: String,
            _ type: LessonType,
            rooms: [String]
        ) -> TeacherLesson? {
            let dayStart = calendar.startOfDay(for: anchor)
            guard let dayEnd = calendar.date(byAdding: DateComponents(day: 1, minute: -1), to: dayStart) else {
                return nil
            }
            let start = max(moment(startOffset, dayStart: dayStart, dayEnd: dayEnd), dayStart)
            let end = min(moment(endOffset, dayStart: dayStart, dayEnd: dayEnd), dayEnd)
            guard end.timeIntervalSince(start) >= Self.minimumDuration else { return nil }

            return lesson(on: dayStart, time: "\(clock(start)) - \(clock(end))", subject, type, rooms: rooms)
        }

        private func moment(_ offset: Int, dayStart: Date, dayEnd: Date) -> Date {
            let minutes = Double(offset)
            let scale: Double
            if minutes >= 0 {
                scale = min(1, dayEnd.timeIntervalSince(anchor) / 60 / Self.furthestAhead)
            } else {
                scale = min(1, anchor.timeIntervalSince(dayStart) / 60 / Self.furthestBehind)
            }
            return anchor.addingTimeInterval(minutes * scale * 60)
        }

        func later(days: Int, _ time: String, _ subject: String, _ type: LessonType, rooms: [String]) -> TeacherLesson {
            let day = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: anchor)) ?? anchor
            return lesson(on: day, time: time, subject, type, rooms: rooms)
        }

        private func lesson(on day: Date, time: String, _ subject: String, _ type: LessonType, rooms: [String]) -> TeacherLesson {
            TeacherLesson(
                date: day,
                number: "",
                time: time,
                subject: subject,
                type: type,
                groups: rooms.enumerated().map { index, room in
                    TeacherLesson.StudentGroup(id: index + 1, name: "ДЕМО-0\(index + 1)", room: room)
                }
            )
        }

        private func clock(_ date: Date) -> String {
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        }
    }
}
