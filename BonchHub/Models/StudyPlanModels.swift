import Foundation

struct StudyPlanResponse: Codable, Hashable {
    let groupId: Int?
    let updatedAt: String?
    let isCached: Bool
    let semesters: [StudyPlanSemester]

    enum CodingKeys: String, CodingKey {
        case groupId = "group_id"
        case updatedAt = "updated_at"
        case isCached = "is_cached"
        case semesters
    }
}

struct StudyPlanSemester: Codable, Hashable, Identifiable {
    let course: Int
    let semester: Int
    let subjects: [StudyPlanSubject]

    var id: String { "\(course)_\(semester)" }

    var title: String {
        "\(course) курс · \(semester) семестр"
    }
}

struct StudyPlanSubject: Codable, Hashable, Identifiable {
    let code: String
    let name: String
    let hoursTotal: Int?
    let hoursAudit: Int?
    let exam: Bool
    let zachet: Bool
    let zachetWithGrade: Bool
    let courseProject: Bool
    let courseWork: Bool

    enum CodingKeys: String, CodingKey {
        case code
        case name
        case hoursTotal = "hours_total"
        case hoursAudit = "hours_audit"
        case exam
        case zachet
        case zachetWithGrade = "zachet_with_grade"
        case courseProject = "course_project"
        case courseWork = "course_work"
    }

    var id: String { "\(code)_\(name)" }

    var controls: [StudyPlanControl] {
        var result: [StudyPlanControl] = []
        if exam { result.append(.exam) }
        if zachet { result.append(.zachet) }
        if zachetWithGrade { result.append(.zachetWithGrade) }
        if courseProject { result.append(.courseProject) }
        if courseWork { result.append(.courseWork) }
        return result
    }
}

enum StudyPlanControl: Hashable {
    case exam
    case zachet
    case zachetWithGrade
    case courseProject
    case courseWork

    var title: String {
        switch self {
        case .exam: return "Экзамен"
        case .zachet: return "Зачёт"
        case .zachetWithGrade: return "Зачёт с оценкой"
        case .courseProject: return "Курсовой проект"
        case .courseWork: return "Курсовая работа"
        }
    }

    var shortTitle: String {
        switch self {
        case .exam: return "Экзамен"
        case .zachet: return "Зачёт"
        case .zachetWithGrade: return "Зачёт с оц."
        case .courseProject: return "Курс. проект"
        case .courseWork: return "Курс. работа"
        }
    }
}

enum StudyPlanCourseFilter: Hashable {
    case all
    case course(Int)

    func includes(_ semester: StudyPlanSemester) -> Bool {
        switch self {
        case .all: return true
        case .course(let course): return semester.course == course
        }
    }
}

enum StudyPlanControlFilter: String, CaseIterable, Identifiable {
    case any
    case exam
    case zachet
    case coursework

    var id: String { rawValue }

    var title: String {
        switch self {
        case .any: return "Все формы контроля"
        case .exam: return "Экзамены"
        case .zachet: return "Зачёты"
        case .coursework: return "Курсовые"
        }
    }

    var systemImage: String {
        switch self {
        case .any: return "square.grid.2x2"
        case .exam: return "graduationcap"
        case .zachet: return "checkmark.seal"
        case .coursework: return "doc.text"
        }
    }

    func matches(_ subject: StudyPlanSubject) -> Bool {
        switch self {
        case .any: return true
        case .exam: return subject.exam
        case .zachet: return subject.zachet || subject.zachetWithGrade
        case .coursework: return subject.courseProject || subject.courseWork
        }
    }
}

nonisolated struct StudyPlanPosition: Hashable {
    let course: Int
    let semester: Int

    static func stored(in defaults: UserDefaults = .standard) -> StudyPlanPosition? {
        guard let course = defaults.object(forKey: "userCourse") as? Int,
              let semester = defaults.object(forKey: "userSemester") as? Int else {
            return nil
        }
        return StudyPlanPosition(course: course, semester: semester)
    }

    func stage(of semester: StudyPlanSemester) -> StudyPlanSemesterStage {
        let other = (semester.course, semester.semester)
        let current = (course, self.semester)
        if other == current { return .current }
        return other < current ? .past : .upcoming
    }
}

nonisolated enum StudyPlanSemesterStage: Hashable {
    case past
    case current
    case upcoming
}

struct StudyPlanSummary: Hashable {
    let disciplineCount: Int
    let examCount: Int
    let zachetCount: Int
    let courseworkCount: Int
    let hoursTotal: Int

    init(semesters: [StudyPlanSemester]) {
        let subjects = semesters.flatMap(\.subjects)
        disciplineCount = Set(subjects.map { $0.name.lowercased() }).count
        examCount = subjects.filter(StudyPlanControlFilter.exam.matches).count
        zachetCount = subjects.filter(StudyPlanControlFilter.zachet.matches).count
        courseworkCount = subjects.reduce(0) { total, subject in
            total + (subject.courseProject ? 1 : 0) + (subject.courseWork ? 1 : 0)
        }
        hoursTotal = subjects.reduce(0) { $0 + ($1.hoursTotal ?? 0) }
    }

    var loadLine: String {
        var parts: [String] = []
        if examCount > 0 { parts.append(RussianPlural.counted(examCount, "экзамен", "экзамена", "экзаменов")) }
        if zachetCount > 0 { parts.append(RussianPlural.counted(zachetCount, "зачёт", "зачёта", "зачётов")) }
        if courseworkCount > 0 { parts.append(RussianPlural.counted(courseworkCount, "курсовая", "курсовые", "курсовых")) }
        if hoursTotal > 0 { parts.append("\(hoursTotal) ч") }
        return parts.joined(separator: " · ")
    }
}

extension StudyPlanSubject {
    func matches(query: String) -> Bool {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return name.range(of: query, options: options) != nil
            || code.range(of: query, options: options) != nil
    }
}

extension StudyPlanSemester {
    func filtered(by isIncluded: (StudyPlanSubject) -> Bool) -> StudyPlanSemester {
        StudyPlanSemester(course: course, semester: semester, subjects: subjects.filter(isIncluded))
    }
}

nonisolated struct StudyPlanProgress: Hashable {
    let total: Int
    let passed: Int
    let includesCurrent: Bool
    let fraction: Double

    init(semesters: [StudyPlanSemester], position: StudyPlanPosition, currentFraction: Double?) {
        let stages = semesters.map(position.stage(of:))
        total = semesters.count
        passed = stages.filter { $0 == .past }.count
        includesCurrent = stages.contains(.current)
        let partial = includesCurrent ? min(max(currentFraction ?? 0, 0), 1) : 0
        fraction = total > 0 ? (Double(passed) + partial) / Double(total) : 0
    }

    var isFinished: Bool { total > 0 && passed == total }
    var isAhead: Bool { passed == 0 && !includesCurrent }
    var percent: Int { Int((fraction * 100).rounded(.down)) }

    static func elapsedFraction(of term: SemesterTerm, on date: Date, calendar: Calendar = .currentRu) -> Double? {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        guard let start = formatter.date(from: term.startsOn),
              let lastDay = formatter.date(from: term.endsOn),
              let end = calendar.date(byAdding: .day, value: 1, to: lastDay),
              end > start else {
            return nil
        }
        let day = calendar.startOfDay(for: date)
        guard day >= start, day < end else { return nil }
        return day.timeIntervalSince(start) / end.timeIntervalSince(start)
    }
}
