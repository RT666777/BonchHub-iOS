import Foundation

nonisolated struct WeekAgenda {
    nonisolated struct Entry: Identifiable {
        let lessons: [Lesson]

        var id: String { lessons[0].id }
        var first: Lesson { lessons[0] }
        var last: Lesson { lessons[lessons.count - 1] }

        var timeRange: String {
            let start = first.startTime
            let end = last.endTime
            if lessons.count == 1 || start.isEmpty || end.isEmpty { return start }
            return "\(start)–\(end)"
        }

        var interval: DateInterval? {
            guard let start = first.fullStartDate, let end = last.fullEndDate, end > start else { return nil }
            return DateInterval(start: start, end: end)
        }
    }

    nonisolated struct Day: Identifiable {
        let date: Date
        let entries: [Entry]

        var id: Date { date }
        var lessonCount: Int { entries.reduce(0) { $0 + $1.lessons.count } }
    }

    let days: [Day]

    var isEmpty: Bool { days.allSatisfy { $0.entries.isEmpty } }

    init(days: [(date: Date, lessons: [Lesson])]) {
        self.days = days.map { Day(date: $0.date, entries: Self.entries(from: $0.lessons)) }
    }

    static func entries(from lessons: [Lesson]) -> [Entry] {
        var groups: [[Lesson]] = []

        for lesson in lessons {
            if let previous = groups.last?.last, isContinuation(lesson, of: previous) {
                groups[groups.count - 1].append(lesson)
            } else {
                groups.append([lesson])
            }
        }

        return groups.map(Entry.init(lessons:))
    }

    private static func isContinuation(_ next: Lesson, of previous: Lesson) -> Bool {
        guard next.subject == previous.subject,
              next.type == previous.type,
              next.room == previous.room else { return false }

        if let previousNumber = Int(previous.number), let nextNumber = Int(next.number) {
            return nextNumber == previousNumber + 1
        }

        guard let previousEnd = previous.fullEndDate, let nextStart = next.fullStartDate else { return false }
        let gap = nextStart.timeIntervalSince(previousEnd)
        return gap >= 0 && gap <= 45 * 60
    }
}

nonisolated enum SubjectShortName {
    private static let commonNames: [(roots: [String], name: String)] = [
        (["физическ", "культур"], "Физкультура"),
        (["иностранн", "язык"], "Иностранный язык"),
    ]

    static func make(from subject: String) -> String {
        let lowered = subject.lowercased()
        if let common = commonNames.first(where: { entry in entry.roots.allSatisfy { lowered.contains($0) } }) {
            return common.name
        }

        let name = (subject.components(separatedBy: "(").first ?? subject)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? subject : name
    }
}
