import Foundation

nonisolated struct SemesterTerm: Codable, Equatable, Hashable, Sendable {
    let key: String
    let title: String
    let startsOn: String
    let endsOn: String

    enum CodingKeys: String, CodingKey {
        case key, title
        case startsOn = "starts_on"
        case endsOn = "ends_on"
    }
}

nonisolated struct SemesterCoverage: Codable, Equatable, Hashable, Sendable {
    let weeksTotal: Int
    let weeksKnown: Int

    enum CodingKeys: String, CodingKey {
        case weeksTotal = "weeks_total"
        case weeksKnown = "weeks_known"
    }

    var isComplete: Bool { weeksTotal > 0 && weeksKnown >= weeksTotal }
}

nonisolated struct SemesterSubjectKindResponse: Codable, Equatable, Hashable, Sendable {
    let kind: String
    let occurrences: [String]
}

nonisolated struct SemesterSubjectResponse: Codable, Equatable, Hashable, Sendable {
    let key: String
    let title: String
    let kinds: [SemesterSubjectKindResponse]
}

nonisolated struct SemesterProgressResponse: Codable, Equatable, Hashable, Sendable {
    let groupId: Int
    let term: SemesterTerm
    let coverage: SemesterCoverage
    let subjects: [SemesterSubjectResponse]
    let generatedAt: String

    enum CodingKeys: String, CodingKey {
        case groupId = "group_id"
        case term, coverage, subjects
        case generatedAt = "generated_at"
    }
}

nonisolated enum SubjectCourseKind: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    case lecture
    case practice
    case lab
    case other

    init?(lessonType: LessonType) {
        switch lessonType {
        case .lecture: self = .lecture
        case .practice: self = .practice
        case .lab: self = .lab
        case .unknown: self = .other
        case .credit, .exam, .consultation: return nil
        }
    }

    var lessonType: LessonType {
        switch self {
        case .lecture: return .lecture
        case .practice: return .practice
        case .lab: return .lab
        case .other: return .unknown
        }
    }

    var singularTitle: String { lessonType.rawValue }

    var pluralTitle: String {
        switch self {
        case .lecture: return "Лекции"
        case .practice: return "Практики"
        case .lab: return "Лабораторные"
        case .other: return "Другие занятия"
        }
    }

    func ordinalTitle(_ ordinal: Int) -> String {
        switch self {
        case .lecture, .practice, .lab:
            return "\(ordinal)-я \(singularTitle.lowercased())"
        case .other:
            return "\(ordinal)-е занятие"
        }
    }

    func counted(_ count: Int) -> String {
        switch self {
        case .lecture: return RussianPlural.counted(count, "лекция", "лекции", "лекций")
        case .practice: return RussianPlural.counted(count, "практика", "практики", "практик")
        case .lab:
            return RussianPlural.counted(count, "лабораторная", "лабораторные", "лабораторных")
        case .other: return RussianPlural.counted(count, "занятие", "занятия", "занятий")
        }
    }
}

nonisolated struct SubjectCourseOccurrence: Equatable, Hashable, Comparable, Sendable {
    let day: Date
    let minuteOfDay: Int

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.day != rhs.day { return lhs.day < rhs.day }
        return lhs.minuteOfDay < rhs.minuteOfDay
    }

    func start(in calendar: Calendar) -> Date {
        calendar.date(
            byAdding: .minute,
            value: minuteOfDay,
            to: calendar.startOfDay(for: day)
        ) ?? day
    }

    static func parse(_ raw: String, calendar: Calendar) -> SubjectCourseOccurrence? {
        let parts = raw.split(separator: " ")
        guard parts.count == 2 else { return nil }

        let dayParts = parts[0].split(separator: "-")
        guard dayParts.count == 3,
              let year = Int(dayParts[0]),
              let month = Int(dayParts[1]),
              let dayNumber = Int(dayParts[2]) else { return nil }

        guard let minuteOfDay = minuteOfDay(fromTime: String(parts[1])) else { return nil }

        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = dayNumber
        guard let day = calendar.date(from: components) else { return nil }

        return SubjectCourseOccurrence(day: calendar.startOfDay(for: day), minuteOfDay: minuteOfDay)
    }

    static func minuteOfDay(fromTime raw: String) -> Int? {
        let normalized = raw.replacingOccurrences(of: ".", with: ":")
        let parts = normalized.split(separator: ":")
        guard parts.count >= 2, let hour = Int(parts[0]), let minute = Int(parts[1]) else {
            return nil
        }
        return hour * 60 + minute
    }
}

nonisolated struct SubjectCourseRow: Identifiable, Equatable, Hashable, Sendable {
    let kind: SubjectCourseKind
    let occurrences: [SubjectCourseOccurrence]

    var id: SubjectCourseKind { kind }

    var total: Int { occurrences.count }

    func passedCount(now: Date, calendar: Calendar) -> Int {
        occurrences.filter { $0.start(in: calendar) <= now }.count
    }

    func remainingCount(now: Date, calendar: Calendar) -> Int {
        total - passedCount(now: now, calendar: calendar)
    }

    func next(after now: Date, calendar: Calendar) -> SubjectCourseOccurrence? {
        occurrences.first { $0.start(in: calendar) > now }
    }

    var last: SubjectCourseOccurrence? { occurrences.last }
}

nonisolated struct SubjectCourse: Identifiable, Equatable, Hashable, Sendable {
    let key: String
    let title: String
    let rows: [SubjectCourseRow]

    var id: String { key }

    func row(_ kind: SubjectCourseKind) -> SubjectCourseRow? {
        rows.first { $0.kind == kind }
    }

    var total: Int { rows.reduce(0) { $0 + $1.total } }

    func passedCount(now: Date, calendar: Calendar) -> Int {
        rows.reduce(0) { $0 + $1.passedCount(now: now, calendar: calendar) }
    }

    func remainingCount(now: Date, calendar: Calendar) -> Int {
        total - passedCount(now: now, calendar: calendar)
    }

    var lastOccurrence: SubjectCourseOccurrence? {
        rows.compactMap(\.last).max()
    }

    func nextOccurrence(after now: Date, calendar: Calendar) -> SubjectCourseOccurrence? {
        rows.compactMap { $0.next(after: now, calendar: calendar) }.min()
    }
}

nonisolated struct SubjectCourseStanding: Equatable, Hashable, Sendable {
    let kind: SubjectCourseKind
    let ordinal: Int
    let total: Int
    var remaining: Int { max(0, total - ordinal) }
    let confidence: TotalConfidence

    var isTotalKnown: Bool { confidence == .exact }

    nonisolated enum TotalConfidence: Equatable, Hashable, Sendable {
        case exact
        case partialSemester
        case lessonAddedLater
    }
    let last: SubjectCourseOccurrence?

    var shortText: String {
        isTotalKnown ? "\(ordinal)/\(total)" : "№\(ordinal)"
    }

    var spokenText: String {
        isTotalKnown
            ? "\(kind.singularTitle), \(ordinal) из \(total)"
            : "\(kind.singularTitle), номер \(ordinal)"
    }
}

nonisolated struct SubjectCourseMap: Equatable, Sendable {
    let term: SemesterTerm
    let coverage: SemesterCoverage
    let groupId: Int
    let courses: [SubjectCourse]

    private let coursesByKey: [String: SubjectCourse]

    init(response: SemesterProgressResponse, calendar: Calendar = .currentRu) {
        self.term = response.term
        self.coverage = response.coverage
        self.groupId = response.groupId

        let courses: [SubjectCourse] = response.subjects.compactMap { subject in
            let rows: [SubjectCourseRow] = subject.kinds.compactMap { row in
                guard let kind = SubjectCourseKind(rawValue: row.kind) else { return nil }
                let occurrences = row.occurrences
                    .compactMap { SubjectCourseOccurrence.parse($0, calendar: calendar) }
                guard !occurrences.isEmpty else { return nil }
                return SubjectCourseRow(kind: kind, occurrences: occurrences.sorted())
            }
            guard !rows.isEmpty else { return nil }
            return SubjectCourse(key: subject.key, title: subject.title, rows: rows)
        }

        self.courses = courses
        self.coursesByKey = Dictionary(courses.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
    }

    var isEmpty: Bool { courses.isEmpty }

    static func key(for subject: String) -> String {
        let head = subject.components(separatedBy: "(").first ?? subject
        let collapsed = head.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return collapsed.lowercased().replacingOccurrences(of: "ё", with: "е")
    }

    func course(forSubject subject: String) -> SubjectCourse? {
        coursesByKey[Self.key(for: subject)]
    }

    func standing(for lesson: Lesson, calendar: Calendar = .currentRu) -> SubjectCourseStanding? {
        guard let kind = SubjectCourseKind(lessonType: lesson.type),
              let row = course(forSubject: lesson.subject)?.row(kind),
              let minuteOfDay = SubjectCourseOccurrence.minuteOfDay(fromTime: lesson.startTime)
        else { return nil }

        let moment = SubjectCourseOccurrence(
            day: calendar.startOfDay(for: lesson.date),
            minuteOfDay: minuteOfDay
        )

        if let index = row.occurrences.firstIndex(of: moment) {
            return SubjectCourseStanding(
                kind: kind,
                ordinal: index + 1,
                total: row.total,
                confidence: coverage.isComplete ? .exact : .partialSemester,
                last: row.last
            )
        }

        let before = row.occurrences.filter { $0 < moment }.count
        return SubjectCourseStanding(
            kind: kind,
            ordinal: before + 1,
            total: row.total + 1,
            confidence: .lessonAddedLater,
            last: row.last
        )
    }

    func coursesByDeadline(now: Date, calendar: Calendar = .currentRu) -> [SubjectCourse] {
        courses.sorted { left, right in
            let leftLast = left.lastOccurrence?.start(in: calendar)
            let rightLast = right.lastOccurrence?.start(in: calendar)
            let leftFinished = (leftLast ?? .distantPast) <= now
            let rightFinished = (rightLast ?? .distantPast) <= now

            if leftFinished != rightFinished { return !leftFinished }
            if let leftLast, let rightLast, leftLast != rightLast {
                return leftFinished ? leftLast > rightLast : leftLast < rightLast
            }
            return left.title.localizedCaseInsensitiveCompare(right.title) == .orderedAscending
        }
    }

    func coursesByTitle() -> [SubjectCourse] {
        courses.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }
}
