import Foundation
import SwiftUI
import UIKit

enum PresenceFormatter {
    static func statusText(for presence: UserPresence?, now: Date = Date()) -> String? {
        guard let presence else { return nil }
        if presence.online { return "в сети" }
        guard let lastSeen = presence.lastSeen else { return nil }
        return relative(from: lastSeen, now: now)
    }

    static func relative(from date: Date, now: Date = Date()) -> String {
        let seconds = max(0, now.timeIntervalSince(date))

        if seconds < 60 {
            return "только что"
        }
        if seconds < 3600 {
            let minutes = Int(seconds / 60)
            return "\(minutes) \(plural(minutes, "минуту", "минуты", "минут")) назад"
        }

        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "сегодня в " + timeString(date)
        }
        if calendar.isDateInYesterday(date) {
            return "вчера в " + timeString(date)
        }

        return Self.dayFormatter.string(from: date)
    }

    private static func timeString(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "H:mm"
        return formatter
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.setLocalizedDateFormatFromTemplate("d MMMM")
        return formatter
    }()

    private static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let mod100 = n % 100
        let mod10 = n % 10
        if mod100 >= 11 && mod100 <= 14 { return many }
        if mod10 == 1 { return one }
        if mod10 >= 2 && mod10 <= 4 { return few }
        return many
    }
}

enum PresenceStyle {
    static let onlineGreen = Color(red: 0.30, green: 0.80, blue: 0.37)
    static let onlineGreenUIColor = UIColor(red: 0.30, green: 0.80, blue: 0.37, alpha: 1)
}
