import Foundation

nonisolated enum SnowSettings {
    static let storageKey = "isSnowEnabled"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: storageKey) as? Bool ?? true
    }

    static func isSeason(_ date: Date, calendar: Calendar = .current) -> Bool {
        [12, 1, 2].contains(calendar.component(.month, from: date))
    }

    static var isAvailable: Bool {
        return isSeason(Date())
    }
}
