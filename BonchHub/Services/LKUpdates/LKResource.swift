import Foundation

enum LKResource: String, CaseIterable, Sendable {
    case academic
    case zachetka
    case attestations
    case messages
    case sentMessages = "sent_messages"
    case groupFiles = "group_files"
    case journal
    case studyPlan = "study_plan"
    case recipients
    case serviceAccess = "service_access"
    case attendance
}
