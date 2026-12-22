import Foundation

struct ScheduleRequest: Codable {
    let group: String
    let date: String
}

struct ExamRequest: Encodable {
    let group: String
}

struct SessionRequest: Encodable {
    let group: Int
}

struct TeacherScheduleRequest: Encodable {
    let teacher_id: Int
    let date: String?
}

struct ServerPair: Codable {
    let pair_number: String
    let time_start: String
    let time_end: String
    let subject: String
    let teacher: String
    let room: String
    let type: String
}

struct ServerScheduleResponse: Codable {
    let day: Int
    let day_name: Int
    let pairs: [ServerPair]
}

struct ExamResponse: Codable {
    let date: String
    let day_of_week: String
    let pair_number: String
    let time_start: String
    let time_end: String
    let subject: String
    let teacher: String
    let room: String
    let type: String
}

struct SessionResponse: Codable {
    let date: String
    let day_of_week: String
    let pair_number: String
    let time_start: String
    let time_end: String
    let subject: String
    let teacher: String
    let room: String
    let type: String
}

struct TeacherScheduleLessonResponse: Codable {
    let pair_number: String
    let time_start: String
    let time_end: String
    let subject: String
    let teacher: String
    let room: String
    let type: String
    let group_id: Int
    let group_name: String?
}

struct TeacherScheduleDayResponse: Codable {
    let day: Int
    let day_name: Int
    let date: String
    let pairs: [TeacherScheduleLessonResponse]
}

struct ScheduleChangeRequest: Encodable {
    let group: Int
}

nonisolated struct ScheduleChangeItem: Codable, Identifiable, Equatable, Hashable {
    let id: String
    
    let week_date: String
    let day_index: Int
    let change_type: String
    let pair_number: String
    let time_start: String
    let time_end: String
    let old_subject: String?
    let old_teacher: String?
    let old_room: String?
    let old_type: String?
    let new_subject: String?
    let new_teacher: String?
    let new_room: String?
    let new_type: String?
    let detected_at: String
    
    private enum CodingKeys: String, CodingKey {
        case week_date, day_index, change_type, pair_number
        case time_start, time_end
        case old_subject, old_teacher, old_room, old_type
        case new_subject, new_teacher, new_room, new_type
        case detected_at
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        week_date = try container.decode(String.self, forKey: .week_date)
        day_index = try container.decode(Int.self, forKey: .day_index)
        change_type = try container.decode(String.self, forKey: .change_type)
        pair_number = try container.decode(String.self, forKey: .pair_number)
        time_start = try container.decode(String.self, forKey: .time_start)
        time_end = try container.decode(String.self, forKey: .time_end)
        old_subject = try container.decodeIfPresent(String.self, forKey: .old_subject)
        old_teacher = try container.decodeIfPresent(String.self, forKey: .old_teacher)
        old_room = try container.decodeIfPresent(String.self, forKey: .old_room)
        old_type = try container.decodeIfPresent(String.self, forKey: .old_type)
        new_subject = try container.decodeIfPresent(String.self, forKey: .new_subject)
        new_teacher = try container.decodeIfPresent(String.self, forKey: .new_teacher)
        new_room = try container.decodeIfPresent(String.self, forKey: .new_room)
        new_type = try container.decodeIfPresent(String.self, forKey: .new_type)
        detected_at = try container.decode(String.self, forKey: .detected_at)
        id = "\(week_date)-\(day_index)-\(pair_number)-\(change_type)-\(detected_at)"
    }
}

struct AvailableLessonResponse: Codable, Equatable {
    let rasp_id: String
    let week_id: String
    let subject: String
    let time: String
    let type: String?
}

struct AvailableAttendanceResponse: Codable {
    let lessons: [AvailableLessonResponse]
}

struct GetAttendanceMarksWeekRequest: Codable {
    let user_id: String
    let week_start: String
}

struct AttendanceMarkEntry: Codable, Equatable {
    let rasp_id: String
    let week_id: String
    let subject: String
    let lesson_time: String
    let lesson_date: String?
    let mark_type: String
    let marked_at: String?
}

struct GetAttendanceMarksWeekResponse: Codable {
    let week_start: String
    let marks: [AttendanceMarkEntry]
}

struct MarkManualAttendanceRequest: Codable {
    let user_id: String
    let rasp_id: String
    let week_id: String
}

struct MarkManualAttendanceResponse: Codable {
    let success: Bool
    let message: String
    let time: String?
}

extension AttendanceMarkEntry {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        rasp_id = try container.decode(String.self, forKey: .rasp_id)
        week_id = try container.decode(String.self, forKey: .week_id)
        subject = try container.decodeIfPresent(String.self, forKey: .subject) ?? ""
        lesson_time = try container.decodeIfPresent(String.self, forKey: .lesson_time) ?? ""
        lesson_date = try container.decodeIfPresent(String.self, forKey: .lesson_date)
        mark_type = try container.decode(String.self, forKey: .mark_type)
        marked_at = try container.decodeIfPresent(String.self, forKey: .marked_at)
    }

    var lessonDateValue: Date? {
        guard let lesson_date else { return nil }

        return Formatters.serverDate.date(from: lesson_date)
    }

    var markedAtValue: Date? {
        guard let marked_at else { return nil }

        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = isoFormatter.date(from: marked_at) {
            return date
        }

        let fallbackFormatter = ISO8601DateFormatter()
        fallbackFormatter.formatOptions = [.withInternetDateTime]
        return fallbackFormatter.date(from: marked_at)
    }

    var isAutomatic: Bool {
        let normalized = mark_type
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "ru_RU"))
            .lowercased()
        return normalized.contains("auto") || normalized.contains("авто")
    }
}
