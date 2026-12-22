import Foundation

nonisolated enum LKWire {
    struct FileLink: Codable, Hashable {
        let file_name: String
        let file_url: String
    }

    struct Message: Codable, Hashable {
        let id: String
        let date: String
        let time: String
        let subject: String
        let sender: String
        let fileName: String?
        let fileLink: String?
        let files: [FileLink]
        let content: String
    }

    struct MessagesList: Codable {
        let messages: [Message]
        let updated_at: String?
        let is_cached: Bool
    }

    struct MessageDetail: Codable {
        let annotation: String
        let annotation_markdown: String
    }

    struct Recipient: Codable, Hashable {
        let id: String
        let name: String
    }

    struct RecipientsList: Codable {
        let recipients: [Recipient]
    }

    struct SendMessageResult: Codable {
        let success: Bool
        let message: String
        let recipient_id: String
        let recipient_name: String
        let uploaded_files: [String]
    }

    struct AttestationTerm: Codable, Hashable {
        let value: String
        let label: String
        let is_selected: Bool
    }

    struct AttestationEntry: Codable, Hashable {
        let index: String
        let discipline: String
        let grade: String
        let reason: String
        let teacher: String
    }

    struct AttestationSection: Codable, Hashable {
        let title: String
        var entries: [AttestationEntry]
    }

    struct Attestations: Codable {
        let terms: [AttestationTerm]
        let attestations: [AttestationSection]
        var updated_at: String?
        var is_cached: Bool?
    }

    struct StudyPlanRow: Codable, Hashable {
        let course: Int
        let semester: Int
        let code: String
        let name: String
        let hours_total: Int?
        let hours_audit: Int?
        let exam: Bool
        let zachet: Bool
        let zachet_with_grade: Bool
        let course_project: Bool
        let course_work: Bool
    }

    struct StudyPlanSubject: Codable {
        let code: String
        let name: String
        let hours_total: Int?
        let hours_audit: Int?
        let exam: Bool
        let zachet: Bool
        let zachet_with_grade: Bool
        let course_project: Bool
        let course_work: Bool
    }

    struct StudyPlanSemester: Codable {
        let course: Int
        let semester: Int
        let subjects: [StudyPlanSubject]
    }

    struct StudyPlan: Codable {
        let group_id: Int?
        let updated_at: String?
        let is_cached: Bool
        let semesters: [StudyPlanSemester]
    }

    struct ZachetkaTeacher: Codable {
        let name: String
        let teacher_id: Int?
    }

    struct ZachetkaEntry: Codable {
        let name: String
        let hours: Int?
        let control: String
        let grade: String
        let grade_value: Int?
        let teachers: [ZachetkaTeacher]
        let date: String?
    }

    struct ZachetkaSemester: Codable {
        let course: Int
        let semester: Int
        let entries: [ZachetkaEntry]
        let average_grade: Double?
    }

    struct Zachetka: Codable {
        let semesters: [ZachetkaSemester]
        let average_grade: Double?
        let graded_count: Int
        let updated_at: String?
        let is_cached: Bool
    }

    struct WifiNetwork: Codable, Hashable {
        let ssid: String
        let label: String
        let password: String?
        let security: String?
        let eap_methods: [String]
        let web_auth: Bool
        let validate_server_certificate: Bool?
    }

    struct ServiceAccess: Codable {
        let wifi_networks: [WifiNetwork]
        let service_login: String?
        var updated_at: String?
        var is_cached: Bool = false
    }

    struct GroupFileEntry: Codable, Hashable {
        let id: String
        let sender: String
        let date: String
        let time: String
        let subject: String
        let message: String
        let message_markdown: String?
        var is_read: Bool
        let files: [FileLink]
        let source: String
    }

    struct GroupFiles: Codable {
        let group_name: String?
        let files: [GroupFileEntry]
        let updated_at: String?
        let is_cached: Bool
    }

    struct AvailableLesson: Codable, Hashable {
        let rasp_id: String
        let week_id: String
        let subject: String
        let time: String
        let type: String?
    }

    struct AvailableAttendance: Codable {
        let lessons: [AvailableLesson]
    }

    struct ManualMark: Codable {
        let success: Bool
        let message: String
        let time: String?
    }

    struct JournalMark: Codable, Hashable {
        let date: String
        let subject: String
        let mark: String
    }

    struct Journal: Codable {
        let status: String
        let data: [JournalMark]
        let updated_at: String?
        let is_cached: Bool
    }

    struct Course: Codable {
        let course: Int?
    }

    struct SemesterInfo: Codable {
        let course: Int?
        let semester: Int?
    }

    struct Subjects: Codable {
        let subjects: [String]
    }

    @MainActor
    static func transcode<Wire: Encodable, Model: Decodable>(_ wire: Wire, to type: Model.Type) throws -> Model {
        try JSONDecoder().decode(type, from: JSONEncoder().encode(wire))
    }

    static func timestamp(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Europe/Moscow")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter.string(from: date)
    }
}
