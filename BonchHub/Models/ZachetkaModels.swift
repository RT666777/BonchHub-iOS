import Foundation

struct ZachetkaResponse: Codable, Hashable {
    let semesters: [ZachetkaSemester]
    let averageGrade: Double?
    let gradedCount: Int
    let updatedAt: String?
    let isCached: Bool

    enum CodingKeys: String, CodingKey {
        case semesters
        case averageGrade = "average_grade"
        case gradedCount = "graded_count"
        case updatedAt = "updated_at"
        case isCached = "is_cached"
    }
}

struct ZachetkaSemester: Codable, Hashable, Identifiable {
    let course: Int
    let semester: Int
    let entries: [ZachetkaEntry]
    let averageGrade: Double?

    enum CodingKeys: String, CodingKey {
        case course
        case semester
        case entries
        case averageGrade = "average_grade"
    }

    var id: String { "\(course)_\(semester)" }

    var title: String {
        "\(course) курс · \(semester) семестр"
    }
}

struct ZachetkaEntry: Codable, Hashable, Identifiable {
    let name: String
    let hours: Int?
    let control: ZachetkaControl
    let grade: String
    let gradeValue: Int?
    let teachers: [ZachetkaTeacher]
    let date: String?

    enum CodingKeys: String, CodingKey {
        case name
        case hours
        case control
        case grade
        case gradeValue = "grade_value"
        case teachers
        case date
    }

    var id: String { "\(name)_\(date ?? "")_\(grade)" }

    var isPending: Bool { grade.isEmpty }

    var formattedDate: String? {
        guard let date, let parsed = Self.isoFormatter.date(from: date) else { return date }
        return Self.displayFormatter.string(from: parsed)
    }

    private static let isoFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let displayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "d MMMM yyyy"
        return formatter
    }()
}

enum ZachetkaControl: String, Codable, Hashable {
    case exam
    case zachet
    case unknown

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = ZachetkaControl(rawValue: raw) ?? .unknown
    }

    var title: String {
        switch self {
        case .exam: return "Экзамен"
        case .zachet: return "Зачёт"
        case .unknown: return "Ожидается"
        }
    }
}

struct ZachetkaTeacher: Codable, Hashable, Identifiable {
    let name: String
    let teacherId: Int?

    enum CodingKeys: String, CodingKey {
        case name
        case teacherId = "teacher_id"
    }

    var id: String { "\(name)_\(teacherId ?? -1)" }
}
