import Foundation

nonisolated struct TaskItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: String { clientID }

    let clientID: String
    var serverID: Int?
    var title: String
    var notes: String?
    var due: TaskDue
    var reminder: TaskReminder
    var completedAt: Date?
    var createdAt: Date
    var version: Int
    var carryOver: Bool = false
    var shared: TaskSharedInfo? = nil

    var isCompleted: Bool { completedAt != nil }
    var isShared: Bool { shared != nil }

    var dueMoment: Date? { due.moment }

    var lesson: TaskLessonLink? {
        if case let .lesson(link) = due { return link }
        return nil
    }
}

nonisolated extension TaskItem {
    private enum CodingKeys: String, CodingKey {
        case clientID, serverID, title, notes, due, reminder, completedAt, createdAt, version, carryOver, shared
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            clientID: try container.decode(String.self, forKey: .clientID),
            serverID: try container.decodeIfPresent(Int.self, forKey: .serverID),
            title: try container.decode(String.self, forKey: .title),
            notes: try container.decodeIfPresent(String.self, forKey: .notes),
            due: try container.decode(TaskDue.self, forKey: .due),
            reminder: try container.decode(TaskReminder.self, forKey: .reminder),
            completedAt: try container.decodeIfPresent(Date.self, forKey: .completedAt),
            createdAt: try container.decode(Date.self, forKey: .createdAt),
            version: try container.decode(Int.self, forKey: .version),
            carryOver: try container.decodeIfPresent(Bool.self, forKey: .carryOver) ?? false,
            shared: try? container.decodeIfPresent(TaskSharedInfo.self, forKey: .shared)
        )
    }
}

nonisolated struct TaskSharedInfo: Codable, Equatable, Hashable, Sendable {
    var postID: Int
    var groupID: Int
    var authorName: String?
    var authorRole: String?
    var subgroup: Int?
    var attachments: [TaskSharedAttachment]
    var canEdit: Bool

    var caption: String { caption(isMine: false) }

    func caption(isMine: Bool) -> String {
        let author = isMine ? "от вас" : (authorRole == "assistant" ? "от помощника старосты" : "от старосты")
        var parts = [author]
        if let subgroup { parts.append("подгруппа \(subgroup)") }
        let photos = attachments.filter(\.isPhoto).count
        let files = attachments.count - photos
        if photos > 0 { parts.append("\(photos) фото") }
        if files > 0 { parts.append(TaskSharedInfo.filesWord(files)) }
        return parts.joined(separator: " · ")
    }

    static func filesWord(_ count: Int) -> String {
        let mod10 = count % 10, mod100 = count % 100
        if mod10 == 1 && mod100 != 11 { return "\(count) файл" }
        if (2...4).contains(mod10) && !(12...14).contains(mod100) { return "\(count) файла" }
        return "\(count) файлов"
    }
}

nonisolated struct TaskSharedAttachment: Codable, Equatable, Hashable, Sendable, Identifiable {
    var id: Int
    var kind: String
    var fileName: String
    var size: Int
    var mimeType: String?
    var url: String
    var previewUrl: String?
    var width: Int?
    var height: Int?
    var placeholder: String?

    var isPhoto: Bool { kind == "photo" }
}

nonisolated enum TaskDue: Codable, Equatable, Hashable, Sendable {
    case none
    case day(Date)
    case moment(Date)
    case lesson(TaskLessonLink)

    var moment: Date? {
        switch self {
        case .none: return nil
        case let .day(date): return date
        case let .moment(date): return date
        case let .lesson(link): return link.startsAt
        }
    }

    var isLesson: Bool {
        if case .lesson = self { return true }
        return false
    }

    var isAllDay: Bool {
        if case .day = self { return true }
        return false
    }
}

nonisolated struct TaskLessonLink: Codable, Equatable, Hashable, Sendable {
    enum State: String, Codable, Sendable {
        case ok
        case moved
        case cancelled
    }

    struct Origin: Codable, Equatable, Hashable, Sendable {
        var day: Date
        var pairNumber: String
        var timeStart: String?
    }

    var groupID: Int
    var groupName: String?
    var day: Date
    var pairNumber: String
    var subject: String
    var type: String
    var timeStart: String
    var timeEnd: String?
    var room: String?
    var teacher: String?
    var startsAt: Date
    var state: State
    var movedFrom: Origin?

    var key: TaskLessonKey {
        TaskLessonKey(groupID: groupID, day: day, pairNumber: pairNumber, subject: subject, type: type)
    }
}

nonisolated struct TaskLessonKey: Hashable, Sendable {
    let groupID: Int
    let dayString: String
    let pairNumber: String
    let subject: String
    let type: String

    init(groupID: Int, day: Date, pairNumber: String, subject: String, type: String) {
        self.groupID = groupID
        self.dayString = TaskDates.dayString(day)
        self.pairNumber = pairNumber.trimmingCharacters(in: .whitespaces)
        self.subject = TaskLessonKey.subjectKey(subject)
        self.type = TaskLessonKey.typeKey(type)
    }

    init(lesson: Lesson, groupID: Int) {
        self.init(
            groupID: groupID,
            day: lesson.date,
            pairNumber: lesson.number,
            subject: lesson.subject,
            type: lesson.type.rawValue
        )
    }

    static func subjectKey(_ raw: String) -> String {
        let head = raw.split(separator: "(", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? raw
        return head.lowercased()
            .replacingOccurrences(of: "ё", with: "е")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    static func typeKey(_ raw: String) -> String {
        let value = raw.lowercased().replacingOccurrences(of: "ё", with: "е")
        for (needle, key) in [("лекц", "lecture"), ("практ", "practice"), ("лаб", "lab"),
                              ("зачет", "exam"), ("экзам", "exam"), ("консул", "consultation")]
        where value.contains(needle) {
            return key
        }
        return value.trimmingCharacters(in: .whitespaces)
    }
}

nonisolated enum TaskReminder: Codable, Equatable, Hashable, Sendable {
    case none
    case hourBefore
    case morning
    case eveningBefore
    case at(Date)

    var wireValue: String {
        switch self {
        case .none: return "none"
        case .hourBefore: return "hour_before"
        case .morning: return "morning"
        case .eveningBefore: return "evening_before"
        case .at: return "custom"
        }
    }

    var customMoment: Date? {
        if case let .at(date) = self { return date }
        return nil
    }

    static func from(wire: String?, at: Date?) -> TaskReminder {
        switch wire {
        case "hour_before": return .hourBefore
        case "morning": return .morning
        case "evening_before": return .eveningBefore
        case "custom": return at.map(TaskReminder.at) ?? .none
        default: return .none
        }
    }

    func fireDate(for due: TaskDue, calendar: Calendar = .currentRu) -> Date? {
        switch self {
        case .none:
            return nil
        case let .at(date):
            return date
        case .hourBefore:
            guard let moment = due.moment, !due.isAllDay else { return nil }
            return moment.addingTimeInterval(-3600)
        case .morning:
            guard let moment = due.moment else { return nil }
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: moment)
        case .eveningBefore:
            guard let moment = due.moment,
                  let dayBefore = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: moment)) else {
                return nil
            }
            return calendar.date(bySettingHour: 18, minute: 0, second: 0, of: dayBefore)
        }
    }
}

nonisolated enum TaskDates {
    static func dayString(_ day: Date, calendar: Calendar = .currentRu) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func day(from string: String?, calendar: Calendar = .currentRu) -> Date? {
        guard let string else { return nil }
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func moment(from string: String?) -> Date? {
        guard let string, !string.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: string) { return date }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: string)
    }

    static func string(from moment: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: moment)
    }

    static func moscowStart(day: Date, time: String, calendar: Calendar = .currentRu) -> Date? {
        let parts = time.split(whereSeparator: { $0 == ":" || $0 == "." }).compactMap { Int($0) }
        guard parts.count >= 2 else { return nil }
        let local = calendar.dateComponents([.year, .month, .day], from: day)
        var moscow = Calendar(identifier: .gregorian)
        moscow.timeZone = TimeZone(identifier: "Europe/Moscow") ?? .current
        return moscow.date(from: DateComponents(
            year: local.year, month: local.month, day: local.day, hour: parts[0], minute: parts[1]
        ))
    }
}

nonisolated extension TaskLessonLink {
    init?(lesson: Lesson, groupID: Int, groupName: String?) {
        let start = lesson.startTime
        guard !start.isEmpty,
              let startsAt = TaskDates.moscowStart(day: lesson.date, time: start) else { return nil }
        let end = lesson.endTime
        self.init(
            groupID: groupID,
            groupName: groupName,
            day: lesson.date,
            pairNumber: lesson.number,
            subject: lesson.subject.components(separatedBy: "(").first?
                .trimmingCharacters(in: .whitespaces) ?? lesson.subject,
            type: lesson.type.rawValue,
            timeStart: start,
            timeEnd: end.isEmpty ? nil : end,
            room: lesson.room.isEmpty ? nil : lesson.room,
            teacher: lesson.professor.isEmpty ? nil : lesson.professor,
            startsAt: startsAt,
            state: .ok,
            movedFrom: nil
        )
    }

    var shortSubject: String {
        let words = subject.split(separator: " ")
        guard words.count > 2 else { return subject }
        return words.prefix(2).joined(separator: " ") + "…"
    }

    var lessonType: LessonType { LessonType(rawValue: type) ?? LessonType.from(serverType: type) }
}
