import Foundation

nonisolated enum TeacherScheduleAssembler {

    private struct LessonKey: Hashable {
        let date: Date
        let slot: String
        let subject: String
        let type: LessonType
    }

    static func lessons(from response: [TeacherScheduleDayResponse]) -> [TeacherLesson] {
        var order: [LessonKey] = []
        var draftsByKey: [LessonKey: Draft] = [:]
        let dateFormatter = Formatters.makeServerDateFormatter()

        for day in response {
            guard let date = parsedDate(day.date, using: dateFormatter) else { continue }

            for pair in day.pairs {
                let subject = pair.subject.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !subject.isEmpty else { continue }

                let time = composedTime(start: pair.time_start, end: pair.time_end)
                let number = pair.pair_number.trimmingCharacters(in: .whitespacesAndNewlines)
                let startTime = LessonTime.start(of: time)

                let key = LessonKey(
                    date: date,
                    slot: startTime.isEmpty ? number : startTime,
                    subject: normalizedSubject(subject),
                    type: LessonType.from(serverType: pair.type)
                )

                let group = TeacherLesson.StudentGroup(
                    id: pair.group_id,
                    name: pair.group_name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                    room: pair.room.trimmingCharacters(in: .whitespacesAndNewlines)
                )

                if var draft = draftsByKey[key] {
                    draft.add(group)
                    draftsByKey[key] = draft
                } else {
                    order.append(key)
                    draftsByKey[key] = Draft(
                        date: date,
                        number: number,
                        time: time,
                        subject: subject,
                        type: key.type,
                        group: group
                    )
                }
            }
        }

        return order
            .compactMap { draftsByKey[$0]?.lesson() }
            .sorted(by: isOrderedBefore)
    }

    private struct Draft {
        let date: Date
        let number: String
        let time: String
        let subject: String
        let type: LessonType
        private(set) var groups: [TeacherLesson.StudentGroup]
        private var seenGroupIDs: Set<Int>

        init(
            date: Date,
            number: String,
            time: String,
            subject: String,
            type: LessonType,
            group: TeacherLesson.StudentGroup
        ) {
            self.date = date
            self.number = number
            self.time = time
            self.subject = subject
            self.type = type
            self.groups = [group]
            self.seenGroupIDs = [group.id]
        }

        mutating func add(_ group: TeacherLesson.StudentGroup) {
            guard seenGroupIDs.insert(group.id).inserted else { return }
            groups.append(group)
        }

        func lesson() -> TeacherLesson {
            TeacherLesson(
                date: date,
                number: number,
                time: time,
                subject: subject,
                type: type,
                groups: groups.sorted(by: isGroupOrderedBefore)
            )
        }
    }

    private static func isOrderedBefore(_ lhs: TeacherLesson, _ rhs: TeacherLesson) -> Bool {
        let lhsStart = lhs.fullStartDate ?? lhs.date
        let rhsStart = rhs.fullStartDate ?? rhs.date
        if lhsStart != rhsStart { return lhsStart < rhsStart }

        let lhsNumber = Int(lhs.number) ?? Int.max
        let rhsNumber = Int(rhs.number) ?? Int.max
        if lhsNumber != rhsNumber { return lhsNumber < rhsNumber }

        return lhs.subject.localizedCompare(rhs.subject) == .orderedAscending
    }

    private static func isGroupOrderedBefore(
        _ lhs: TeacherLesson.StudentGroup,
        _ rhs: TeacherLesson.StudentGroup
    ) -> Bool {
        let comparison = lhs.displayName.compare(
            rhs.displayName,
            options: [.numeric, .caseInsensitive],
            range: nil,
            locale: Formatters.ruLocale
        )

        switch comparison {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return lhs.id < rhs.id
        }
    }

    private static func parsedDate(_ raw: String, using formatter: DateFormatter) -> Date? {
        guard let parsed = formatter.date(from: raw) else { return nil }
        return Calendar.currentRu.startOfDay(for: parsed)
    }

    private static func composedTime(start: String, end: String) -> String {
        let start = start.trimmingCharacters(in: .whitespacesAndNewlines)
        let end = end.trimmingCharacters(in: .whitespacesAndNewlines)

        switch (start.isEmpty, end.isEmpty) {
        case (false, false): return "\(start) - \(end)"
        case (false, true): return start
        case (true, false): return end
        case (true, true): return ""
        }
    }

    private static func normalizedSubject(_ subject: String) -> String {
        subject
            .lowercased()
            .replacingOccurrences(of: "ё", with: "е")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
