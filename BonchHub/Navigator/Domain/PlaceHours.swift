import Foundation

nonisolated struct PlaceHours: Hashable, Sendable {
    nonisolated struct Interval: Hashable, Sendable {
        enum Kind: String, Hashable, Sendable {
            case open
            case reception
            case `break`
        }

        let kind: Kind
        let start: Int
        let end: Int
        let weekdays: Set<Int>?

        var timeRange: String { "\(Self.format(start))–\(Self.format(end))" }

        static func format(_ minutes: Int) -> String {
            String(format: "%02d:%02d", minutes / 60, minutes % 60)
        }

        static func minutes(from text: String) -> Int? {
            let parts = text.split(separator: ":")
            guard parts.count == 2, let hours = Int(parts[0]), let minutes = Int(parts[1]),
                  (0...24).contains(hours), (0..<60).contains(minutes) else { return nil }
            return hours * 60 + minutes
        }
    }

    enum Status: Hashable, Sendable {
        case open(until: Int)
        case onBreak(until: Int)
        case closed(opensAt: Int?)
    }

    let intervals: [Interval]

    var isEmpty: Bool { intervals.isEmpty }

    var opening: [Interval] { intervals.filter { $0.kind == .open } }
    var reception: [Interval] { intervals.filter { $0.kind == .reception } }
    var breaks: [Interval] { intervals.filter { $0.kind == .break } }

    var weekdaysTitle: String? {
        let sets = Set(opening.compactMap(\.weekdays))
        guard sets.count == 1, let days = sets.first else { return nil }
        if days == Set(1...5) { return "Пн–Пт" }
        if days == Set(1...6) { return "Пн–Сб" }
        if days == Set(1...7) { return "Ежедневно" }
        return nil
    }

    func status(at date: Date, calendar: Calendar) -> Status? {
        let opening = opening
        guard !opening.isEmpty, opening.allSatisfy({ $0.weekdays != nil }) else { return nil }

        let weekday = (calendar.component(.weekday, from: date) + 5) % 7 + 1
        let components = calendar.dateComponents([.hour, .minute], from: date)
        let now = (components.hour ?? 0) * 60 + (components.minute ?? 0)

        let today = opening.filter { $0.weekdays?.contains(weekday) == true }.sorted { $0.start < $1.start }
        if let current = today.first(where: { now >= $0.start && now < $0.end }) {
            if let pause = breaks.first(where: { now >= $0.start && now < $0.end }) {
                return .onBreak(until: pause.end)
            }
            let nextBreak = breaks.filter { $0.start > now && $0.start < current.end }.map(\.start).min()
            return .open(until: nextBreak ?? current.end)
        }
        return .closed(opensAt: today.first(where: { $0.start > now })?.start)
    }
}
