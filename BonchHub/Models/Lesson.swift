import Foundation
import SwiftUI

nonisolated enum LessonType: String, Codable, Equatable, Sendable {
    case lecture = "Лекция"
    case practice = "Практика"
    case lab = "Лабораторная"
    case credit = "Зачёт"
    case exam = "Экзамен"
    case consultation = "Консультация"
    case unknown = "Другое"

    nonisolated var isAssessment: Bool { self == .credit || self == .exam }

    nonisolated var isSessionEvent: Bool { isAssessment || self == .consultation }

    nonisolated var sessionLocative: String? {
        switch self {
        case .credit: return "зачёте"
        case .exam: return "экзамене"
        case .consultation: return "консультации"
        case .lecture, .practice, .lab, .unknown: return nil
        }
    }

    nonisolated var nearestTitle: String {
        switch self {
        case .credit: return "Ближайший зачёт"
        case .exam: return "Ближайший экзамен"
        case .consultation: return "Ближайшая консультация"
        case .lecture, .practice, .lab, .unknown: return "Ближайшая"
        }
    }

    nonisolated init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = LessonType(rawValue: raw) ?? LessonType.from(serverType: raw)
    }
    
    var color: Color {
        switch self {
        case .lecture: return .blue
        case .practice: return .green
        case .lab: return .red
        case .credit, .exam: return .purple
        case .consultation: return .orange
        case .unknown: return .gray
        }
    }
    
    static func from(serverType: String) -> LessonType {
        let normalized = serverType.lowercased().replacingOccurrences(of: "ё", with: "е")
        if normalized.contains("лекция") { return .lecture }
        if normalized.contains("практич") { return .practice }
        if normalized.contains("лаборатор") { return .lab }
        if normalized.contains("экзамен") { return .exam }
        if normalized.contains("зачет") { return .credit }
        if normalized.contains("консультация") { return .consultation }
        return .unknown
    }
}

struct Lesson: Identifiable, Codable, Equatable, Hashable, Sendable {
    nonisolated var id: String {
        let dateInt = Int(date.timeIntervalSince1970)
        return "\(dateInt)-\(number)-\(subject)-\(type.rawValue)"
    }
    
    let subject: String
    let type: LessonType
    let time: String
    let room: String
    let professor: String
    let number: String
    let date: Date
    
    nonisolated var cleanSubjectName: String {
        return subject.components(separatedBy: "(").first?.trimmingCharacters(in: .whitespaces) ?? subject
    }
    
    nonisolated var startTime: String { LessonTime.start(of: time) }

    nonisolated var fullStartDate: Date? { LessonTime.moment(startTime, on: date) }
    
    init(from serverPair: ServerPair, date: Date) {
        self.subject = serverPair.subject
        self.type = LessonType.from(serverType: serverPair.type)
        self.time = "\(serverPair.time_start) - \(serverPair.time_end)"
        self.room = serverPair.room
        self.professor = serverPair.teacher
        self.number = serverPair.pair_number
        self.date = Calendar.currentRu.startOfDay(for: date)
    }
    
    init(from exam: ExamResponse) {
        self.subject = exam.subject
        self.type = LessonType.from(serverType: exam.type)
        self.time = "\(exam.time_start) - \(exam.time_end)"
        self.room = exam.room
        self.professor = exam.teacher
        self.number = exam.pair_number
        
        let parsedDate = Formatters.serverDayFirstDate.date(from: exam.date) ?? Date()
        self.date = Calendar.currentRu.startOfDay(for: parsedDate)
    }
    
    init(from session: SessionResponse) {
        self.subject = session.subject
        self.type = LessonType.from(serverType: session.type)
        
        if session.time_start.isEmpty && session.time_end.isEmpty {
            self.time = ""
        } else {
            self.time = "\(session.time_start) - \(session.time_end)"
        }
        
        self.room = session.room
        self.professor = session.teacher
        self.number = session.pair_number
        
        if let parsedDate = Formatters.serverDayFirstDate.date(from: session.date) {
             self.date = Calendar.currentRu.startOfDay(for: parsedDate)
        } else {
             self.date = Calendar.currentRu.startOfDay(for: Date())
        }
    }
    
    init(subject: String, type: LessonType, time: String, room: String, professor: String, number: Int, date: Date) {
        self.subject = subject
        self.type = type
        self.time = time
        self.room = room
        self.professor = professor
        self.number = String(number)
        self.date = Calendar.currentRu.startOfDay(for: date)
    }

    init(subject: String, type: LessonType, time: String, room: String, professor: String, number: String, date: Date) {
        self.subject = subject
        self.type = type
        self.time = time
        self.room = room
        self.professor = professor
        self.number = number.trimmingCharacters(in: .whitespacesAndNewlines)
        self.date = Calendar.currentRu.startOfDay(for: date)
    }
    
    static func == (lhs: Lesson, rhs: Lesson) -> Bool {
        return lhs.id == rhs.id &&
               lhs.time == rhs.time &&
               lhs.room == rhs.room &&
               lhs.professor == rhs.professor
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(time)
        hasher.combine(room)
        hasher.combine(professor)
    }
    
    func merged(with other: Lesson) -> Lesson {
        let currentProfs = self.professor.components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        let otherProfs = other.professor.components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        var uniqueProfs = currentProfs
        for prof in otherProfs {
            if !uniqueProfs.contains(prof) && !prof.isEmpty {
                uniqueProfs.append(prof)
            }
        }
        
        let currentRooms = self.room.components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        let otherRooms = other.room.components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }
        var uniqueRooms = currentRooms
        for r in otherRooms {
            if !uniqueRooms.contains(r) && !r.isEmpty {
                uniqueRooms.append(r)
            }
        }

        return Lesson(
            subject: self.cleanSubjectName,
            type: self.type,
            time: self.time,
            room: uniqueRooms.joined(separator: "; "),
            professor: uniqueProfs.joined(separator: "; "),
            number: Int(self.number) ?? 0,
            date: self.date
        )
    }
}

extension Lesson {
    static func dayLessons(from pairs: [ServerPair], on date: Date) -> [Lesson] {
        var merged: [Lesson] = []

        for lesson in pairs.map({ Lesson(from: $0, date: date) }) {
            if let index = merged.firstIndex(where: { existing in
                existing.time == lesson.time &&
                existing.cleanSubjectName == lesson.cleanSubjectName &&
                existing.type == lesson.type
            }) {
                merged[index] = merged[index].merged(with: lesson)
            } else {
                merged.append(lesson)
            }
        }

        return merged
    }

    nonisolated static func isOrderedBefore(_ lhs: Lesson, _ rhs: Lesson) -> Bool {
        if let lhsDate = lhs.fullStartDate, let rhsDate = rhs.fullStartDate, lhsDate != rhsDate {
            return lhsDate < rhsDate
        }

        if lhs.date != rhs.date {
            return lhs.date < rhs.date
        }

        if lhs.time != rhs.time {
            return lhs.time < rhs.time
        }

        return lhs.id < rhs.id
    }

    nonisolated var endTime: String { LessonTime.end(of: time) }

    nonisolated var fullEndDate: Date? { LessonTime.moment(endTime, on: date) }
    
    var noteStorageKey: String {
        "notes_\(id)"
    }
    
    var hasNote: Bool {
        guard let saved = UserDefaults.standard.string(forKey: noteStorageKey) else { return false }
        return !saved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
