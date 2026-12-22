import Foundation

nonisolated struct SemesterJournalCell: Equatable, Hashable, Sendable {
    let date: String
    let subject: String
    let text: String
}

nonisolated struct SemesterAttendanceMark: Equatable, Hashable, Sendable {
    let lessonDate: String
    let lessonTime: String
    let subject: String
    let isAutomatic: Bool
}

nonisolated enum LessonAttendance: Equatable, Hashable, Sendable {
    case marked(isAutomatic: Bool)
    case absent
    case unknown
}

nonisolated struct LessonRecord: Equatable, Hashable, Sendable {
    var attendance: LessonAttendance = .unknown
    var grades: [String] = []
    var sharedDayMarks: [String] = []

    static let empty = LessonRecord()
}

nonisolated struct UnplacedJournalDay: Equatable, Hashable, Sendable, Identifiable {
    let day: Date
    let marks: [String]
    var id: Date { day }
}

nonisolated struct CourseRecordSummary: Equatable, Sendable {
    let absences: Int
    let gradeValues: [Int]
    let markedCount: Int
    let passedCount: Int

    var average: Double? {
        guard !gradeValues.isEmpty else { return nil }
        return Double(gradeValues.reduce(0, +)) / Double(gradeValues.count)
    }
}

nonisolated enum JournalMarks {
    static func split(_ text: String) -> [String] {
        text.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func absenceCount(_ mark: String) -> Int {
        let letters = mark.lowercased()
        guard !letters.isEmpty, letters.allSatisfy({ $0 == "н" }) else { return 0 }
        return letters.count
    }

    static func gradeValue(_ mark: String) -> Int? {
        guard let value = Int(mark), (2...5).contains(value) else { return nil }
        return value
    }
}

nonisolated struct SemesterRecord: Equatable, Sendable {
    let termKey: String
    let hasAttendanceData: Bool

    private let lessons: [LessonKey: LessonRecord]
    private let unplacedByCourse: [String: [UnplacedJournalDay]]
    private let absencesByCourse: [String: Int]
    private let gradesByCourse: [String: [Int]]

    private struct LessonKey: Hashable, Sendable {
        let courseKey: String
        let kind: SubjectCourseKind
        let occurrence: SubjectCourseOccurrence
    }

    init(
        map: SubjectCourseMap,
        journal: [SemesterJournalCell],
        attendance: [SemesterAttendanceMark],
        calendar: Calendar = .currentRu
    ) {
        termKey = map.term.key
        let matcher = SemesterSubjectMatcher(courses: map.courses)
        let termStart = Self.day(map.term.startsOn, calendar: calendar)
        let termEnd = Self.day(map.term.endsOn, calendar: calendar)

        func inTerm(_ day: Date) -> Bool {
            guard let termStart, let termEnd else { return false }
            return day >= termStart && day <= termEnd
        }

        var lessonsByDay: [String: [Date: [(SubjectCourseKind, SubjectCourseOccurrence)]]] = [:]
        for course in map.courses {
            for row in course.rows {
                for occurrence in row.occurrences {
                    lessonsByDay[course.key, default: [:]][occurrence.day, default: []]
                        .append((row.kind, occurrence))
                }
            }
        }

        var lessons: [LessonKey: LessonRecord] = [:]

        var markedCount = 0
        for mark in attendance {
            guard let day = Self.day(mark.lessonDate, calendar: calendar), inTerm(day),
                  let minute = Self.startMinute(mark.lessonTime),
                  let courseKey = matcher.courseKey(for: mark.subject),
                  let match = lessonsByDay[courseKey]?[day]?.first(where: { $0.1.minuteOfDay == minute })
            else { continue }
            let key = LessonKey(courseKey: courseKey, kind: match.0, occurrence: match.1)
            if case .marked(let wasAutomatic) = lessons[key]?.attendance {
                lessons[key]?.attendance = .marked(isAutomatic: wasAutomatic || mark.isAutomatic)
            } else {
                lessons[key, default: .empty].attendance = .marked(isAutomatic: mark.isAutomatic)
            }
            markedCount += 1
        }
        hasAttendanceData = markedCount > 0

        var dayMarks: [String: [Date: [String]]] = [:]
        var dayOrder: [String: [Date]] = [:]
        for cell in journal {
            guard let day = Self.day(cell.date, calendar: calendar), inTerm(day),
                  let courseKey = matcher.courseKey(for: cell.subject) else { continue }
            let marks = JournalMarks.split(cell.text)
            guard !marks.isEmpty else { continue }
            if dayMarks[courseKey]?[day] == nil {
                dayOrder[courseKey, default: []].append(day)
            }
            dayMarks[courseKey, default: [:]][day, default: []].append(contentsOf: marks)
        }

        var unplaced: [String: [UnplacedJournalDay]] = [:]
        var absences: [String: Int] = [:]
        var grades: [String: [Int]] = [:]

        for (courseKey, days) in dayMarks {
            for day in (dayOrder[courseKey] ?? []) {
                let marks = days[day] ?? []
                absences[courseKey, default: 0] += marks.reduce(0) { $0 + JournalMarks.absenceCount($1) }
                grades[courseKey, default: []].append(contentsOf: marks.compactMap(JournalMarks.gradeValue))

                let dayLessons = (lessonsByDay[courseKey]?[day] ?? [])
                    .sorted { $0.1.minuteOfDay < $1.1.minuteOfDay }
                guard !dayLessons.isEmpty else {
                    unplaced[courseKey, default: []].append(UnplacedJournalDay(day: day, marks: marks))
                    continue
                }
                let keys = dayLessons.map { LessonKey(courseKey: courseKey, kind: $0.0, occurrence: $0.1) }
                Self.distribute(marks: marks, over: keys, into: &lessons)
            }
        }

        self.lessons = lessons
        self.unplacedByCourse = unplaced.mapValues { $0.sorted { $0.day < $1.day } }
        self.absencesByCourse = absences
        self.gradesByCourse = grades
    }

    private static func distribute(
        marks: [String],
        over keys: [LessonKey],
        into lessons: inout [LessonKey: LessonRecord]
    ) {
        let absenceTotal = marks.reduce(0) { $0 + JournalMarks.absenceCount($1) }
        let absenceMarks = marks.filter { JournalMarks.absenceCount($0) > 0 }
        let otherMarks = marks.filter { JournalMarks.absenceCount($0) == 0 }

        if keys.count == 1 {
            let key = keys[0]
            if absenceTotal > 0 { lessons[key, default: .empty].attendance = .absent }
            if !otherMarks.isEmpty { lessons[key, default: .empty].grades.append(contentsOf: otherMarks) }
            return
        }

        func isMarked(_ key: LessonKey) -> Bool {
            if case .marked = lessons[key]?.attendance { return true }
            return false
        }

        var shared: [String] = []
        var absent: Set<LessonKey> = []

        if absenceTotal > 0 {
            let unmarked = keys.filter { !isMarked($0) }
            if absenceTotal == keys.count {
                absent = Set(keys)
            } else if absenceTotal == unmarked.count {
                absent = Set(unmarked)
            } else {
                shared.append(contentsOf: absenceMarks)
            }
        }

        if !otherMarks.isEmpty {
            let present = keys.filter { !absent.contains($0) }
            if present.count == 1 {
                lessons[present[0], default: .empty].grades.append(contentsOf: otherMarks)
            } else {
                shared.append(contentsOf: otherMarks)
            }
        }

        for key in absent {
            lessons[key, default: .empty].attendance = .absent
        }
        if !shared.isEmpty {
            for key in keys {
                lessons[key, default: .empty].sharedDayMarks.append(contentsOf: shared)
            }
        }
    }

    func lesson(
        course: SubjectCourse,
        kind: SubjectCourseKind,
        occurrence: SubjectCourseOccurrence
    ) -> LessonRecord {
        lessons[LessonKey(courseKey: course.key, kind: kind, occurrence: occurrence)] ?? .empty
    }

    func lessons(course: SubjectCourse, row: SubjectCourseRow) -> [LessonRecord] {
        row.occurrences.map { lesson(course: course, kind: row.kind, occurrence: $0) }
    }

    func unplacedDays(course: SubjectCourse) -> [UnplacedJournalDay] {
        unplacedByCourse[course.key] ?? []
    }

    func hasData(course: SubjectCourse) -> Bool {
        (absencesByCourse[course.key] ?? 0) > 0
            || !(gradesByCourse[course.key] ?? []).isEmpty
            || !(unplacedByCourse[course.key] ?? []).isEmpty
            || course.rows.contains { row in
                lessons(course: course, row: row).contains { $0 != .empty }
            }
    }

    func summary(course: SubjectCourse, now: Date, calendar: Calendar = .currentRu) -> CourseRecordSummary {
        var marked = 0
        var passed = 0
        for row in course.rows {
            for occurrence in row.occurrences where occurrence.start(in: calendar) <= now {
                passed += 1
                if case .marked = lesson(course: course, kind: row.kind, occurrence: occurrence).attendance {
                    marked += 1
                }
            }
        }
        return CourseRecordSummary(
            absences: absencesByCourse[course.key] ?? 0,
            gradeValues: gradesByCourse[course.key] ?? [],
            markedCount: marked,
            passedCount: passed
        )
    }

    static func day(_ raw: String, calendar: Calendar) -> Date? {
        let parts = raw.prefix(10).split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]), let month = Int(parts[1]), let dayNumber = Int(parts[2])
        else { return nil }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = dayNumber
        guard let date = calendar.date(from: components) else { return nil }
        return calendar.startOfDay(for: date)
    }

    static func startMinute(_ raw: String) -> Int? {
        let pattern = #"(\d{1,2})[:.](\d{2})"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)),
              let hourRange = Range(match.range(at: 1), in: raw),
              let minuteRange = Range(match.range(at: 2), in: raw),
              let hour = Int(raw[hourRange]), let minute = Int(raw[minuteRange]),
              hour < 24, minute < 60
        else { return nil }
        return hour * 60 + minute
    }
}

nonisolated struct SemesterSubjectMatcher: Sendable {
    private let byKey: [String: String]
    private let byLetters: [String: String]
    private let letters: [(courseKey: String, letters: String)]

    private static let minimumContainmentLength = 5

    init(courses: [SubjectCourse]) {
        var byKey: [String: String] = [:]
        var byLetters: [String: String] = [:]
        var letters: [(String, String)] = []
        for course in courses {
            byKey[course.key] = course.key
            byKey[SubjectCourseMap.key(for: course.title)] = course.key
            let normalized = Self.letters(course.title)
            if !normalized.isEmpty {
                byLetters[normalized] = byLetters[normalized] == nil ? course.key : ""
                letters.append((course.key, normalized))
            }
        }
        self.byKey = byKey
        self.byLetters = byLetters
        self.letters = letters
    }

    func courseKey(for subject: String) -> String? {
        if let key = byKey[SubjectCourseMap.key(for: subject)] { return key }

        let normalized = Self.letters(subject)
        guard !normalized.isEmpty else { return nil }
        if let key = byLetters[normalized] { return key.isEmpty ? nil : key }

        let candidates = Set(letters.compactMap { entry -> String? in
            let shorter = min(entry.letters.count, normalized.count)
            guard shorter >= Self.minimumContainmentLength else { return nil }
            return entry.letters.contains(normalized) || normalized.contains(entry.letters)
                ? entry.courseKey : nil
        })
        return candidates.count == 1 ? candidates.first : nil
    }

    static func letters(_ value: String) -> String {
        let head = value.components(separatedBy: "(").first ?? value
        return head.lowercased()
            .replacingOccurrences(of: "ё", with: "е")
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
    }
}
