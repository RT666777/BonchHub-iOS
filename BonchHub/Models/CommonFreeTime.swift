import Foundation

nonisolated struct CommonFreeTime: Equatable, Sendable {
    nonisolated struct Participant: Equatable, Sendable {
        let id: String
        let busy: [DateInterval]
    }

    let windows: [DateInterval]
    let allFreeAt: Date?
    let endByParticipant: [String: Date]
    let lastToFinish: [String]

    static let minimumWindow: TimeInterval = 60 * 60

    init(participants: [Participant], minimumWindow: TimeInterval = Self.minimumWindow) {
        var ends: [String: Date] = [:]
        var all: [DateInterval] = []
        var spans: [DateInterval?] = []

        for participant in participants {
            let busy = participant.busy.filter { $0.duration > 0 }
            all += busy
            if let start = busy.map(\.start).min(), let end = busy.map(\.end).max() {
                ends[participant.id] = max(end, ends[participant.id] ?? end)
                spans.append(DateInterval(start: start, end: end))
            } else {
                spans.append(nil)
            }
        }

        let blocks = Self.merged(all)
        var windows: [DateInterval] = []
        for (previous, next) in zip(blocks, blocks.dropFirst()) {
            let gap = DateInterval(start: previous.end, end: next.start)
            let everyoneStays = spans.allSatisfy { span in
                guard let span else { return false }
                return span.start <= gap.start && span.end >= gap.end
            }
            if gap.duration >= minimumWindow, everyoneStays {
                windows.append(gap)
            }
        }

        let allFreeAt = blocks.last?.end
        self.windows = windows
        self.allFreeAt = allFreeAt
        self.endByParticipant = ends
        var seen = Set<String>()
        self.lastToFinish = participants.compactMap { participant in
            guard let allFreeAt, ends[participant.id] == allFreeAt,
                  seen.insert(participant.id).inserted else { return nil }
            return participant.id
        }
    }

    private static func merged(_ intervals: [DateInterval]) -> [DateInterval] {
        var blocks: [DateInterval] = []
        for interval in intervals.sorted(by: { $0.start < $1.start }) {
            if let last = blocks.last, interval.start <= last.end {
                blocks[blocks.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
            } else {
                blocks.append(interval)
            }
        }
        return blocks
    }
}

nonisolated extension CommonFreeTime {
    static func clock(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    static func windowText(_ window: DateInterval, calendar: Calendar) -> String {
        let minutes = Int((window.duration / 60).rounded())
        return "\(clock(window.start, calendar: calendar))–\(clock(window.end, calendar: calendar)) · \(LessonProgress.shortText(minutesLeft: minutes))"
    }

    static func spokenWindowText(_ window: DateInterval, calendar: Calendar) -> String {
        let minutes = Int((window.duration / 60).rounded())
        return "Общий перерыв с \(clock(window.start, calendar: calendar)) до \(clock(window.end, calendar: calendar)), \(LessonProgress.spokenText(minutesLeft: minutes))"
    }
}
