import Foundation

enum ScheduleLayout: String {
    case day
    case week

    static let storageKey = "scheduleLayout"
}

enum ScheduleFreeDaySkipping {
    static let storageKey = "scheduleSkipsFreeDays"
}
