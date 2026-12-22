import Foundation
import Combine

enum DemoDataFactory {
    private struct WeeklyLessonTemplate {
        let day: Int
        let number: String
        let startTime: String
        let endTime: String
        let subject: String
        let teacher: String
        let room: String
        let type: String
    }
    
    static let availableGroups: [FacultyGroupsResponse] = [
        FacultyGroupsResponse(
            faculty_name: "Демо-набор",
            groups: [
                GroupResponse(group_name: "ДЕМО-01", group_id: "999001"),
                GroupResponse(group_name: "ДЕМО-02", group_id: "999002"),
                GroupResponse(group_name: "ДЕМО-03", group_id: "999003")
            ]
        )
    ]
    
    static let defaultGroup: GroupResponse = availableGroups[0].groups[0]
    static let recentGroups: [GroupResponse] = Array(availableGroups.flatMap { $0.groups }.prefix(3))
    
    static let course = 3
    static let semester = 6
    static let subjects = [
        "Разработка под iOS",
        "Swift Concurrency",
        "Архитектура мобильных приложений",
        "UI/UX проектирование",
        "Сетевые технологии",
        "Базы данных",
        "Английский язык"
    ]
    static let selectedSubjects = [
        "Разработка под iOS",
        "Swift Concurrency"
    ]
    static let subjectTypes: [String: [String]] = [
        "Разработка под iOS": ["Лекция", "Лабораторная", "Практические занятия"],
        "Swift Concurrency": ["Практические занятия", "Лабораторная"],
        "Архитектура мобильных приложений": ["Лекция", "Практические занятия"],
        "UI/UX проектирование": ["Практические занятия", "Лекция", "Лабораторная"],
        "Сетевые технологии": ["Лекция", "Практические занятия", "Лабораторная"],
        "Базы данных": ["Лекция", "Практические занятия", "Лабораторная"],
        "Английский язык": ["Практические занятия"]
    ]
    static let availableAttendances: [AvailableLessonResponse] = [
        AvailableLessonResponse(rasp_id: "demo-1", week_id: "demo-week", subject: "Разработка под iOS", time: "09:00 - 10:35", type: "Лекция"),
        AvailableLessonResponse(rasp_id: "demo-2", week_id: "demo-week", subject: "Базы данных", time: "09:00 - 10:35", type: "Лабораторная"),
        AvailableLessonResponse(rasp_id: "demo-3", week_id: "demo-week", subject: "Сетевые технологии", time: "09:00 - 10:35", type: "Лекция"),
        AvailableLessonResponse(rasp_id: "demo-4", week_id: "demo-week", subject: "Английский язык", time: "10:45 - 12:20", type: "Практические занятия"),
        AvailableLessonResponse(rasp_id: "demo-5", week_id: "demo-week", subject: "UI/UX проектирование", time: "09:00 - 10:35", type: "Лабораторная"),
        AvailableLessonResponse(rasp_id: "demo-6", week_id: "demo-week", subject: "Проектная работа", time: "09:00 - 10:35", type: "Практические занятия")
    ]
    
    private static let weeklyLessons: [WeeklyLessonTemplate] = [
        WeeklyLessonTemplate(day: 1, number: "1", startTime: "09:00", endTime: "10:35", subject: "Разработка под iOS", teacher: "Иванов И.И.", room: "А-201", type: "Лекция"),
        WeeklyLessonTemplate(day: 1, number: "2", startTime: "10:45", endTime: "12:20", subject: "Swift Concurrency", teacher: "Петров П.П.", room: "А-315", type: "Практические занятия"),
        WeeklyLessonTemplate(day: 1, number: "3", startTime: "13:00", endTime: "14:35", subject: "UI/UX проектирование", teacher: "Соколова А.В.", room: "Дистант", type: "Практические занятия"),
        WeeklyLessonTemplate(day: 1, number: "4", startTime: "14:45", endTime: "16:20", subject: "Базы данных", teacher: "Кузнецова М.С.", room: "В-118", type: "Лекция"),
        WeeklyLessonTemplate(day: 2, number: "1", startTime: "09:00", endTime: "10:35", subject: "Базы данных", teacher: "Кузнецова М.С.", room: "В-207", type: "Лабораторная"),
        WeeklyLessonTemplate(day: 2, number: "2", startTime: "10:45", endTime: "12:20", subject: "Архитектура мобильных приложений", teacher: "Смирнов Д.Н.", room: "Б-404", type: "Лекция"),
        WeeklyLessonTemplate(day: 2, number: "3", startTime: "13:00", endTime: "14:35", subject: "Разработка под iOS", teacher: "Иванов И.И.", room: "А-201", type: "Лабораторная"),
        WeeklyLessonTemplate(day: 2, number: "4", startTime: "14:45", endTime: "16:20", subject: "Английский язык", teacher: "Белова Е.П.", room: "Б-310", type: "Практические занятия"),
        WeeklyLessonTemplate(day: 3, number: "1", startTime: "09:00", endTime: "10:35", subject: "Сетевые технологии", teacher: "Кузнецова М.С.", room: "В-118", type: "Лекция"),
        WeeklyLessonTemplate(day: 3, number: "2", startTime: "10:45", endTime: "12:20", subject: "Swift Concurrency", teacher: "Петров П.П.", room: "А-315", type: "Лабораторная"),
        WeeklyLessonTemplate(day: 3, number: "3", startTime: "13:00", endTime: "14:35", subject: "Базы данных", teacher: "Кузнецова М.С.", room: "В-207", type: "Практические занятия"),
        WeeklyLessonTemplate(day: 4, number: "2", startTime: "10:45", endTime: "12:20", subject: "Английский язык", teacher: "Белова Е.П.", room: "Б-310", type: "Практические занятия"),
        WeeklyLessonTemplate(day: 4, number: "3", startTime: "13:00", endTime: "14:35", subject: "UI/UX проектирование", teacher: "Соколова А.В.", room: "Б-212", type: "Лекция"),
        WeeklyLessonTemplate(day: 4, number: "4", startTime: "14:45", endTime: "16:20", subject: "Архитектура мобильных приложений", teacher: "Смирнов Д.Н.", room: "Б-404", type: "Практические занятия"),
        WeeklyLessonTemplate(day: 5, number: "1", startTime: "09:00", endTime: "10:35", subject: "UI/UX проектирование", teacher: "Соколова А.В.", room: "Б-212", type: "Лабораторная"),
        WeeklyLessonTemplate(day: 5, number: "2", startTime: "10:45", endTime: "12:20", subject: "Разработка под iOS", teacher: "Иванов И.И.", room: "А-201", type: "Практические занятия"),
        WeeklyLessonTemplate(day: 5, number: "3", startTime: "13:00", endTime: "14:35", subject: "Сетевые технологии", teacher: "Кузнецова М.С.", room: "В-118", type: "Практические занятия"),
        WeeklyLessonTemplate(day: 6, number: "1", startTime: "09:00", endTime: "10:35", subject: "Проектная работа", teacher: "Куратор группы", room: "Коворкинг", type: "Практические занятия"),
        WeeklyLessonTemplate(day: 6, number: "2", startTime: "10:45", endTime: "12:20", subject: "Сетевые технологии", teacher: "Кузнецова М.С.", room: "В-118", type: "Лабораторная")
    ]
    
    static func scheduleResponse() -> [ServerScheduleResponse] {
        let groupedTemplates = Dictionary(grouping: weeklyLessons, by: \.day)
        
        return (1...6).map { day in
            let pairs = (groupedTemplates[day] ?? []).map { item in
                ServerPair(
                    pair_number: item.number,
                    time_start: item.startTime,
                    time_end: item.endTime,
                    subject: item.subject,
                    teacher: item.teacher,
                    room: item.room,
                    type: item.type
                )
            }
            
            return ServerScheduleResponse(day: day, day_name: day, pairs: pairs)
        }
    }
    
    static func semesterScheduleResponse(groupId: Int) -> SemesterScheduleResponse {
        let calendar = Calendar.currentRu
        let span = demoTermSpan(calendar: calendar)
        let dayFormatter = Formatters.makeServerDateFormatter()

        let pairsByDay = Dictionary(uniqueKeysWithValues: scheduleResponse().map { ($0.day, $0.pairs) })
        let days = (1...7).map { pairsByDay[$0] ?? [] }

        let weeks = (0 ..< span.weeksTotal).compactMap { offset -> SemesterScheduleWeekResponse? in
            guard let monday = calendar.date(byAdding: .weekOfYear, value: offset, to: span.firstMonday) else {
                return nil
            }
            return SemesterScheduleWeekResponse(
                weekStart: dayFormatter.string(from: monday),
                known: true,
                checkedAt: nil,
                days: days
            )
        }

        return SemesterScheduleResponse(
            groupId: groupId,
            term: SemesterTerm(
                key: "demo-term",
                title: "Текущий семестр",
                startsOn: dayFormatter.string(from: span.firstMonday),
                endsOn: dayFormatter.string(from: span.lastDay)
            ),
            coverage: SemesterCoverage(weeksTotal: span.weeksTotal, weeksKnown: weeks.count),
            weeks: weeks
        )
    }

    private static func demoTermSpan(calendar: Calendar) -> (firstMonday: Date, lastDay: Date, weeksTotal: Int) {
        let weeksBefore = 6
        let weeksTotal = 18
        let today = Date()

        let thisMonday = calendar.dateInterval(of: .weekOfYear, for: today)?.start
            ?? calendar.startOfDay(for: today)
        let firstMonday = calendar.date(byAdding: .weekOfYear, value: -weeksBefore, to: thisMonday)
            ?? thisMonday
        let lastDay = calendar.date(byAdding: .day, value: weeksTotal * 7 - 1, to: firstMonday)
            ?? thisMonday
        return (firstMonday, lastDay, weeksTotal)
    }

    private static func demoPassedLessons() -> [(index: Int, template: WeeklyLessonTemplate, day: String)] {
        let calendar = Calendar.currentRu
        let now = Date()
        let (firstMonday, _, weeksTotal) = demoTermSpan(calendar: calendar)
        let formatter = Formatters.makeServerDateFormatter()
        var result: [(Int, WeeklyLessonTemplate, String)] = []
        for week in 0 ..< weeksTotal {
            for template in weeklyLessons {
                guard let day = calendar.date(byAdding: .day, value: week * 7 + template.day - 1, to: firstMonday),
                      let minute = SubjectCourseOccurrence.minuteOfDay(fromTime: template.startTime),
                      let start = calendar.date(byAdding: .minute, value: minute, to: day),
                      start <= now
                else { continue }
                result.append((result.count, template, formatter.string(from: day)))
            }
        }
        return result
    }

    static func termAttendanceMarks() -> TermAttendanceMarksResponse {
        let progress = semesterProgressResponse()
        let marks = demoPassedLessons().compactMap { lesson -> AttendanceMarkEntry? in
            guard lesson.index % 7 != 3, lesson.index % 11 != 5 else { return nil }
            return AttendanceMarkEntry(
                rasp_id: "demo-\(lesson.index)",
                week_id: "demo-week",
                subject: lesson.template.subject,
                lesson_time: "\(lesson.template.startTime)-\(lesson.template.endTime)",
                lesson_date: lesson.day,
                mark_type: lesson.index % 3 == 0 ? "manual" : "auto",
                marked_at: nil
            )
        }
        return TermAttendanceMarksResponse(
            term_key: progress.term.key,
            starts_on: progress.term.startsOn,
            ends_on: progress.term.endsOn,
            group_id: progress.groupId,
            marks: marks
        )
    }

    static func semesterRecordJournal() -> [JournalEntry] {
        let grades = ["5", "4", "5", "3", "5", "4"]
        return demoPassedLessons().compactMap { lesson in
            if lesson.index % 7 == 3 {
                return JournalEntry(date: lesson.day, subject: lesson.template.subject, mark: "Н")
            }
            guard lesson.template.type != "Лекция", lesson.index % 2 == 0 else { return nil }
            return JournalEntry(
                date: lesson.day,
                subject: lesson.template.subject,
                mark: grades[(lesson.index + lesson.index / weeklyLessons.count) % grades.count]
            )
        }
    }

    static func semesterProgressResponse() -> SemesterProgressResponse {
        let calendar = Calendar.currentRu
        let today = Date()
        let (firstMonday, lastDay, weeksTotal) = demoTermSpan(calendar: calendar)

        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.dateFormat = "yyyy-MM-dd"

        var rows: [String: [String: [String]]] = [:]
        var titles: [String: String] = [:]

        for week in 0 ..< weeksTotal {
            for template in weeklyLessons {
                guard let day = calendar.date(
                    byAdding: .day,
                    value: week * 7 + template.day - 1,
                    to: firstMonday
                ) else { continue }

                let key = SubjectCourseMap.key(for: template.subject)
                titles[key] = template.subject

                let kind: String
                switch LessonType.from(serverType: template.type) {
                case .lecture: kind = "lecture"
                case .practice: kind = "practice"
                case .lab: kind = "lab"
                default: kind = "other"
                }

                rows[key, default: [:]][kind, default: []]
                    .append("\(dayFormatter.string(from: day)) \(template.startTime)")
            }
        }

        let subjects = rows
            .map { key, kinds in
                SemesterSubjectResponse(
                    key: key,
                    title: titles[key] ?? key,
                    kinds: kinds
                        .map { SemesterSubjectKindResponse(kind: $0.key, occurrences: $0.value.sorted()) }
                        .sorted { $0.kind < $1.kind }
                )
            }
            .sorted { $0.title < $1.title }

        return SemesterProgressResponse(
            groupId: Int(defaultGroup.group_id) ?? 0,
            term: SemesterTerm(
                key: "demo-term",
                title: "Текущий семестр",
                startsOn: dayFormatter.string(from: firstMonday),
                endsOn: dayFormatter.string(from: lastDay)
            ),
            coverage: SemesterCoverage(weeksTotal: weeksTotal, weeksKnown: weeksTotal),
            subjects: subjects,
            generatedAt: ISO8601DateFormatter().string(from: today)
        )
    }

    private static func demoDay(_ daysAgo: Int) -> String {
        Formatters.serverDate.string(from: demoDate(daysAgo))
    }

    private static func demoDayFirst(_ daysAgo: Int) -> String {
        Formatters.serverDayFirstDate.string(from: demoDate(daysAgo))
    }

    private static func demoDate(_ daysAgo: Int) -> Date {
        Calendar.currentRu.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
    }

    static func diaryEntries() -> [JournalEntry] {
        [
            JournalEntry(date: demoDay(3), subject: "Разработка под iOS", mark: "5"),
            JournalEntry(date: demoDay(10), subject: "Разработка под iOS", mark: "5"),
            JournalEntry(date: demoDay(24), subject: "Разработка под iOS", mark: "4"),
            JournalEntry(date: demoDay(2), subject: "Swift Concurrency", mark: "5"),
            JournalEntry(date: demoDay(9), subject: "Swift Concurrency", mark: "4"),
            JournalEntry(date: demoDay(23), subject: "Swift Concurrency", mark: "5"),
            JournalEntry(date: demoDay(5), subject: "Архитектура мобильных приложений", mark: "4"),
            JournalEntry(date: demoDay(19), subject: "Архитектура мобильных приложений", mark: "5"),
            JournalEntry(date: demoDay(4), subject: "Сетевые технологии", mark: "4"),
            JournalEntry(date: demoDay(11), subject: "Сетевые технологии", mark: "Н"),
            JournalEntry(date: demoDay(18), subject: "Сетевые технологии", mark: "5"),
            JournalEntry(date: demoDay(6), subject: "UI/UX проектирование", mark: "5"),
            JournalEntry(date: demoDay(20), subject: "UI/UX проектирование", mark: "5"),
            JournalEntry(date: demoDay(1), subject: "Базы данных", mark: "5"),
            JournalEntry(date: demoDay(8), subject: "Базы данных", mark: "4"),
            JournalEntry(date: demoDay(15), subject: "Базы данных", mark: "4"),
            JournalEntry(date: demoDay(7), subject: "Английский язык", mark: "5"),
            JournalEntry(date: demoDay(12), subject: "Английский язык", mark: "4")
        ]
    }
    
    static let demoCurrentSeason = LeaderboardSeason(
        key: "2026-2027",
        title: "2026/27",
        starts_on: "2026-09-01",
        ends_on: "2027-08-31",
        is_current: true,
        is_closed: false
    )

    static let demoClosedSeason = LeaderboardSeason(
        key: "2025-2026",
        title: "2025/26",
        starts_on: "2025-09-01",
        ends_on: "2026-08-31",
        is_current: false,
        is_closed: true
    )

    static let championBadgeEmojiId = "8f737b1e48b962496a87a3efc68778610b8cd0b4922bece182b2a3d9d87b870f.png"

    static let demoChampionBadge = UserBadge(
        id: "absence_champion",
        emoji_id: championBadgeEmojiId,
        title: "Топ-1 по прогулам",
        description: "Первое место в лидерборде по пропускам. Значок остаётся до конца текущего сезона."
    )

    static func leaderboardEntries() -> [AbsenceLeaderboardEntry] {
        [
            AbsenceLeaderboardEntry(rank: 1, user_id: "demo-user-1", first_name: "Алексей", last_name: "Смирнов", avatar_url: nil, emoji_id: nil, absences_count: 14, badges: [demoChampionBadge]),
            AbsenceLeaderboardEntry(rank: 2, user_id: "demo-user-2", first_name: "Мария", last_name: "Лебедева", avatar_url: nil, emoji_id: nil, absences_count: 12),
            AbsenceLeaderboardEntry(rank: 3, user_id: "demo-user-3", first_name: "Игорь", last_name: "Павлов", avatar_url: nil, emoji_id: nil, absences_count: 11),
            AbsenceLeaderboardEntry(rank: 4, user_id: "demo-user-4", first_name: "Софья", last_name: "Орлова", avatar_url: nil, emoji_id: nil, absences_count: 10),
            AbsenceLeaderboardEntry(rank: 5, user_id: "demo-user-5", first_name: "Даниил", last_name: "Морозов", avatar_url: nil, emoji_id: nil, absences_count: 9)
        ]
    }

    static func archivedLeaderboardEntries() -> [AbsenceLeaderboardEntry] {
        [
            AbsenceLeaderboardEntry(rank: 1, user_id: "demo-user-1", first_name: "Алексей", last_name: "Смирнов", avatar_url: nil, emoji_id: nil, absences_count: 68, badges: [demoChampionBadge]),
            AbsenceLeaderboardEntry(rank: 2, user_id: "demo-user-3", first_name: "Игорь", last_name: "Павлов", avatar_url: nil, emoji_id: nil, absences_count: 54),
            AbsenceLeaderboardEntry(rank: 3, user_id: "", first_name: "Пользователь", last_name: "", avatar_url: "", emoji_id: nil, absences_count: 47)
        ]
    }

    static func leaderboard(seasonKey: String? = nil) -> AbsenceLeaderboardResponse {
        if let seasonKey, seasonKey == demoClosedSeason.key {
            return AbsenceLeaderboardResponse(
                leaderboard: archivedLeaderboardEntries(),
                season: demoClosedSeason
            )
        }
        return AbsenceLeaderboardResponse(leaderboard: leaderboardEntries(), season: demoCurrentSeason)
    }

    static func leaderboardSeasons() -> [LeaderboardSeasonSummary] {
        [
            LeaderboardSeasonSummary(season: demoCurrentSeason),
            LeaderboardSeasonSummary(
                season: demoClosedSeason,
                champion: archivedLeaderboardEntries().first
            )
        ]
    }

    static func attestationResponse(selectedSemester: String) -> AttestationResponse {
        let fallbackSemester = "2025/2026_1"
        let activeSemester = selectedSemester.isEmpty ? fallbackSemester : selectedSemester

        return AttestationResponse(
            terms: [
                AttestationTerm(value: "2025/2026_0", label: "2 Аттестация 2025/2026", is_selected: activeSemester == "2025/2026_0"),
                AttestationTerm(value: "2025/2026_1", label: "1 Аттестация 2025/2026", is_selected: activeSemester == "2025/2026_1")
            ],
            attestations: [
                AttestationSection(
                    title: "2 семестр 2025/2026 (1 курс 2 семестр)",
                    entries: [
                        AttestationEntry(index: "1", discipline: "Высшая математика", grade: "аттестован", reason: "", teacher: "Иванов И.И."),
                        AttestationEntry(index: "2", discipline: "Программирование", grade: "аттестован", reason: "", teacher: "Петров П.П."),
                        AttestationEntry(index: "3", discipline: "Физика", grade: "не аттестован", reason: "Пропущены лабораторные работы", teacher: "Сидорова А.А.")
                    ]
                )
            ],
            updated_at: ISO8601DateFormatter().string(from: Date()),
            is_cached: false
        )
    }

    static func studyPlanResponse() -> StudyPlanResponse {
        func subject(
            _ code: String,
            _ name: String,
            hours: Int,
            audit: Int,
            exam: Bool = false,
            zachet: Bool = false,
            zachetWithGrade: Bool = false,
            courseProject: Bool = false,
            courseWork: Bool = false
        ) -> StudyPlanSubject {
            StudyPlanSubject(
                code: code,
                name: name,
                hoursTotal: hours,
                hoursAudit: audit,
                exam: exam,
                zachet: zachet,
                zachetWithGrade: zachetWithGrade,
                courseProject: courseProject,
                courseWork: courseWork
            )
        }

        return StudyPlanResponse(
            groupId: 0,
            updatedAt: ISO8601DateFormatter().string(from: Date()),
            isCached: false,
            semesters: [
                StudyPlanSemester(course: 1, semester: 1, subjects: [
                    subject("Б1.О.09", "Высшая математика", hours: 216, audit: 90, exam: true),
                    subject("Б1.О.02", "История России", hours: 72, audit: 58, zachet: true),
                    subject("Б1.В.15", "Информатика", hours: 108, audit: 50, zachet: true),
                    subject("Б1.О.05", "Физическая культура и спорт", hours: 72, audit: 32, zachet: true)
                ]),
                StudyPlanSemester(course: 1, semester: 2, subjects: [
                    subject("Б1.О.09", "Высшая математика", hours: 180, audit: 72, exam: true),
                    subject("Б1.О.12", "Физика", hours: 180, audit: 68, exam: true),
                    subject("Б1.О.15", "Технологии программирования", hours: 180, audit: 66, zachetWithGrade: true, courseProject: true),
                    subject("Б1.О.03", "Иностранный язык", hours: 108, audit: 64, zachet: true)
                ]),
                StudyPlanSemester(course: 2, semester: 3, subjects: [
                    subject("Б1.О.18", "Дискретная математика", hours: 144, audit: 64, exam: true),
                    subject("Б1.О.20", "Алгоритмы и структуры данных", hours: 180, audit: 72, exam: true, courseWork: true),
                    subject("Б1.О.01", "Философия", hours: 108, audit: 50, zachet: true)
                ]),
                StudyPlanSemester(course: 2, semester: 4, subjects: [
                    subject("Б1.О.22", "Теория вероятностей и математическая статистика", hours: 144, audit: 64, exam: true),
                    subject("Б1.О.24", "Базы данных", hours: 180, audit: 68, exam: true, courseProject: true),
                    subject("Б1.В.03", "Электроника и схемотехника", hours: 108, audit: 52, zachetWithGrade: true)
                ]),
                StudyPlanSemester(course: 3, semester: 5, subjects: [
                    subject("Б1.О.27", "Операционные системы", hours: 144, audit: 64, exam: true),
                    subject("Б1.О.29", "Компьютерные сети", hours: 144, audit: 64, exam: true),
                    subject("Б1.В.07", "Web-программирование", hours: 108, audit: 48, zachet: true, courseWork: true)
                ]),
                StudyPlanSemester(course: 3, semester: 6, subjects: [
                    subject("Б1.О.31", "Информационная безопасность", hours: 144, audit: 64, exam: true),
                    subject("Б1.О.33", "Проектирование программных систем", hours: 180, audit: 66, exam: true, courseProject: true),
                    subject("Б1.В.11", "Мобильная разработка", hours: 108, audit: 48, zachetWithGrade: true),
                    subject("Б1.О.04", "Безопасность жизнедеятельности", hours: 72, audit: 34, zachet: true)
                ]),
                StudyPlanSemester(course: 4, semester: 7, subjects: [
                    subject("Б1.В.14", "Машинное обучение", hours: 144, audit: 60, exam: true),
                    subject("Б1.В.16", "Распределённые системы", hours: 144, audit: 60, exam: true, courseWork: true),
                    subject("Б2.О.02", "Производственная практика", hours: 216, audit: 0, zachetWithGrade: true)
                ]),
                StudyPlanSemester(course: 4, semester: 8, subjects: [
                    subject("Б2.О.04", "Преддипломная практика", hours: 216, audit: 0, zachetWithGrade: true),
                    subject("Б3.01", "Выполнение и защита ВКР", hours: 324, audit: 0, exam: true)
                ])
            ]
        )
    }

    static func zachetkaResponse() -> ZachetkaResponse {
        ZachetkaResponse(
            semesters: [
                ZachetkaSemester(
                    course: 1,
                    semester: 2,
                    entries: [
                        ZachetkaEntry(name: "Высшая математика", hours: 216, control: .exam, grade: "4", gradeValue: 4, teachers: [ZachetkaTeacher(name: "Алексеев А.Б.", teacherId: nil)], date: "2026-06-26"),
                        ZachetkaEntry(name: "Дискретная математика", hours: 108, control: .zachet, grade: "зачтено", gradeValue: nil, teachers: [ZachetkaTeacher(name: "Лебедева Т.С.", teacherId: nil)], date: "2026-06-09"),
                        ZachetkaEntry(name: "Иностранный язык", hours: 108, control: .exam, grade: "4", gradeValue: 4, teachers: [ZachetkaTeacher(name: "Сычёва А.А.", teacherId: nil), ZachetkaTeacher(name: "Соколова Ю.М.", teacherId: nil)], date: "2026-06-17"),
                        ZachetkaEntry(name: "История России", hours: 72, control: .zachet, grade: "4", gradeValue: 4, teachers: [ZachetkaTeacher(name: "Воронов И.И.", teacherId: nil)], date: "2026-06-11"),
                        ZachetkaEntry(name: "Технологии программирования (КП)", hours: 180, control: .exam, grade: "5", gradeValue: 5, teachers: [ZachetkaTeacher(name: "Медведев В.А.", teacherId: nil)], date: "2026-05-20")
                    ],
                    averageGrade: 4.25
                ),
                ZachetkaSemester(
                    course: 1,
                    semester: 1,
                    entries: [
                        ZachetkaEntry(name: "Высшая математика", hours: 216, control: .exam, grade: "3", gradeValue: 3, teachers: [ZachetkaTeacher(name: "Алексеев А.Б.", teacherId: nil)], date: "2026-01-13"),
                        ZachetkaEntry(name: "Введение в профессию", hours: 72, control: .zachet, grade: "зачтено", gradeValue: nil, teachers: [ZachetkaTeacher(name: "Ликарь А.И.", teacherId: nil)], date: "2025-12-26"),
                        ZachetkaEntry(name: "Основы российской государственности", hours: 72, control: .zachet, grade: "5", gradeValue: 5, teachers: [ZachetkaTeacher(name: "Соловьев К.А.", teacherId: nil)], date: "2025-12-29"),
                        ZachetkaEntry(name: "Физическая культура и спорт", hours: 72, control: .zachet, grade: "зачтено", gradeValue: nil, teachers: [ZachetkaTeacher(name: "Астафьев В.В.", teacherId: nil)], date: "2025-12-30")
                    ],
                    averageGrade: 4.0
                )
            ],
            averageGrade: 4.17,
            gradedCount: 6,
            updatedAt: ISO8601DateFormatter().string(from: Date()),
            isCached: false
        )
    }

    static func serviceAccessResponse() -> ServiceAccessResponse {
        ServiceAccessResponse(
            wifiNetworks: [
                WifiNetwork(
                    ssid: "Bonch Lite",
                    label: "Сеть WiFi с web-аутентификацией",
                    password: "Demo2026",
                    security: nil,
                    eapMethods: [],
                    webAuth: true,
                    validateServerCertificate: nil
                ),
                WifiNetwork(
                    ssid: "Bonch",
                    label: "Основная сеть WiFi",
                    password: nil,
                    security: "WPA2-Enterprise",
                    eapMethods: ["EAP-PEAP", "MS-CHAPv2"],
                    webAuth: false,
                    validateServerCertificate: false
                )
            ],
            serviceLogin: "demo.student",
            updatedAt: ISO8601DateFormatter().string(from: Date()),
            isCached: false
        )
    }

    static func messages(for box: MessageBox) -> [SUTMessage] {
        switch box {
        case .inbox:
            return [
                SUTMessage(
                    id: "demo-teacher-in-003",
                    date: demoDayFirst(1),
                    time: "11:05",
                    subject: "По проекту",
                    sender: "Иванов И.И.",
                    fileName: nil,
                    fileLink: nil,
                    content: "Посмотрите комментарии к последнему коммиту: https://www.apple.com"
                ),
                SUTMessage(
                    id: "demo-teacher-in-002",
                    date: demoDayFirst(2),
                    time: "16:40",
                    subject: "Материалы к занятию",
                    sender: "Петров П.П.",
                    fileName: "concurrency-guide.pdf",
                    fileLink: "https://www.w3.org/WAI/ER/tests/xhtml/testfiles/resources/pdf/dummy.pdf",
                    content: "Прикрепляю PDF с разбором actor isolation."
                ),
                SUTMessage(
                    id: "demo-teacher-in-001",
                    date: demoDayFirst(4),
                    time: "09:15",
                    subject: "Вопрос по UX",
                    sender: "Соколова А.В.",
                    fileName: nil,
                    fileLink: nil,
                    content: "Подготовьте к следующей паре два варианта онбординга."
                )
            ]

        case .outbox:
            return [
                SUTMessage(
                    id: "demo-teacher-out-003",
                    date: demoDayFirst(1),
                    time: "11:32",
                    subject: "Re: По проекту",
                    sender: "Иванов Илья Игоревич",
                    fileName: nil,
                    fileLink: nil,
                    content: "Да, уже внёс правки по архитектуре и обновил README."
                ),
                SUTMessage(
                    id: "demo-teacher-out-002",
                    date: demoDayFirst(2),
                    time: "18:01",
                    subject: "Спасибо",
                    sender: "Петров Павел Павлович",
                    fileName: nil,
                    fileLink: nil,
                    content: "Принял, посмотрю материалы перед практикой."
                ),
                SUTMessage(
                    id: "demo-teacher-out-001",
                    date: demoDayFirst(4),
                    time: "10:02",
                    subject: "Re: Вопрос по UX",
                    sender: "Соколова Анна Викторовна",
                    fileName: "onboarding-sketch.png",
                    fileLink: "https://upload.wikimedia.org/wikipedia/commons/3/38/JPEG_example_JPG_RIP_100.jpg",
                    content: "Отправляю быстрый черновик экрана, который хочу обсудить."
                )
            ]
        }
    }

    static func messageDetail(for id: String) -> String {
        switch id {
        case "demo-teacher-in-003":
            return "Посмотрите комментарии к последнему коммиту: https://www.apple.com\n\nОсобенно обратите внимание на разбиение слоя данных и то, как сейчас у вас собран роутинг внутри приложения."
        case "demo-teacher-in-002":
            return "Прикрепляю PDF с разбором actor isolation и примерами перехода с completion handlers на async/await. Разберите раздел про MainActor до следующей пары."
        case "demo-teacher-in-001":
            return "Подготовьте к следующей паре два варианта онбординга: минималистичный и сценарный. Нужны короткое обоснование решений и акцент на первых 30 секундах пользовательского пути."
        case "demo-teacher-out-003":
            return "Да, уже внёс правки по архитектуре и обновил README. Отдельно вынес сетевой слой и подготовил черновик для UIKit-экрана чата."
        case "demo-teacher-out-002":
            return "Принял, посмотрю материалы перед практикой. Если успею, ещё соберу короткую шпаргалку по actor reentrancy."
        case "demo-teacher-out-001":
            return "Отправляю быстрый черновик экрана, который хочу обсудить. Основную идею вижу в более спокойной первой сцене и акценте на понятных следующем действии."
        default:
            return "Подробности обсудим на паре."
        }
    }

    static let reviewUserProfile = reviewUserProfile(userId: DemoModeStore.reviewUserId)

    static func reviewUserProfile(userId: String) -> UserResponse {
        UserResponse(
            userId: userId,
            email: "sasha.demo@bonch.local",
            firstName: "Саша",
            lastName: "Невский",
            username: "sasha_nevsky",
            description: "Третий курс, пишу приложения под iOS. Ищу компанию в столовую после второй пары.",
            status: "Делаю курсовой",
            emoji_id: nil,
            device_token: nil,
            platform: "ios",
            is_public: true,
            avatar_url: nil,
            roles: [],
            can_suggest_photos: true,
            show_in_leaderboards: true
        )
    }

    static let publicUsers: [PublicUserResponse] = [
        PublicUserResponse(
            userId: DemoModeStore.reviewUserId,
            firstName: "Саша",
            lastName: "Невский",
            username: "sasha_nevsky",
            description: "Третий курс, пишу приложения под iOS. Ищу компанию в столовую после второй пары.",
            status: "Делаю курсовой",
            email: "sasha.demo@bonch.local",
            avatar_url: nil,
            emoji_id: nil,
            roles: []
        ),
        PublicUserResponse(
            userId: "demo-user-1",
            firstName: "Алексей",
            lastName: "Смирнов",
            username: "alexey",
            description: "Не пропускаю пары и почти не опаздываю.",
            status: "На занятии",
            email: "alexey.demo@bonch.local",
            avatar_url: nil,
            emoji_id: nil,
            roles: [],
            badges: [demoChampionBadge]
        ),
        PublicUserResponse(
            userId: "demo-user-2",
            firstName: "Мария",
            lastName: "Лебедева",
            username: "maria",
            description: "Помогаю с расписанием и файлами группы.",
            status: "На связи",
            email: "maria.demo@bonch.local",
            avatar_url: nil,
            emoji_id: nil,
            roles: [UserRole(id: "student_council", name: "Студсовет", emoji: nil)]
        ),
        PublicUserResponse(
            userId: "demo-user-3",
            firstName: "Игорь",
            lastName: "Павлов",
            username: "igor",
            description: "Делаю лабы по iOS, иногда даже вовремя.",
            status: "Готовлю проект",
            email: "igor.demo@bonch.local",
            avatar_url: nil,
            emoji_id: nil,
            roles: [UserRole(id: "mentor", name: "Наставник", emoji: nil)]
        ),
        PublicUserResponse(
            userId: "demo-user-4",
            firstName: "Софья",
            lastName: "Орлова",
            description: "Собирает материалы по UX и проверяет групповые файлы.",
            status: "В библиотеке",
            email: "sofia.demo@bonch.local",
            avatar_url: nil,
            emoji_id: nil,
            roles: []
        ),
        PublicUserResponse(
            userId: "demo-user-5",
            firstName: "Даниил",
            lastName: "Морозов",
            description: "Настраивает проектную работу и проверяет уведомления.",
            status: "Работаю над задачей",
            email: "daniil.demo@bonch.local",
            avatar_url: nil,
            emoji_id: nil,
            roles: []
        ),
        PublicUserResponse(
            userId: "demo-user-6",
            firstName: "Анна",
            lastName: "Кузнецова",
            username: "anya",
            description: nil,
            status: "ИКПИ-32",
            email: nil,
            avatar_url: nil,
            emoji_id: nil,
            roles: []
        ),
        PublicUserResponse(
            userId: "demo-user-7",
            firstName: "Михаил",
            lastName: "Волков",
            username: "misha",
            description: nil,
            status: "ИКПИ-32",
            email: nil,
            avatar_url: nil,
            emoji_id: nil,
            roles: []
        ),
        PublicUserResponse(
            userId: "demo-user-8",
            firstName: "Ева",
            lastName: "Соколова",
            username: "eva",
            description: nil,
            status: "РТ-2511",
            email: nil,
            avatar_url: nil,
            emoji_id: nil,
            roles: []
        ),
        PublicUserResponse(
            userId: "demo-user-9",
            firstName: "Денис",
            lastName: "Попов",
            username: "denis",
            description: nil,
            status: "ИКПИ-31",
            email: nil,
            avatar_url: nil,
            emoji_id: nil,
            roles: []
        ),
        PublicUserResponse(
            userId: "demo-user-10",
            firstName: "Полина",
            lastName: "Новикова",
            username: nil,
            description: nil,
            status: "ИСТ-21",
            email: nil,
            avatar_url: nil,
            emoji_id: nil,
            roles: []
        ),
        PublicUserResponse(
            userId: "demo-user-11",
            firstName: "Кирилл",
            lastName: "Фёдоров",
            username: "kirill",
            description: nil,
            status: "ИКПИ-32",
            email: nil,
            avatar_url: nil,
            emoji_id: nil,
            roles: []
        ),
        PublicUserResponse(
            userId: "demo-user-12",
            firstName: "Вера",
            lastName: "Егорова",
            username: "vera",
            description: nil,
            status: "РТ-2511",
            email: nil,
            avatar_url: nil,
            emoji_id: nil,
            roles: []
        )
    ]

    static let notificationSettings = NotificationSettings(
        all_notifications: true,
        auto_mark: true,
        new_message: true,
        messenger_message: true,
        class_start: true,
        schedule_change: true
    )

    static let announcements: [Announcement] = [
        Announcement(
            id: 9001,
            internal_name: "demo_review",
            title: "Демо-режим активен",
            description: "Группа, пары и переписка вымышлены.",
            detailed_description: "Можно открывать любые разделы, писать сообщения и отмечаться на парах. Данные остаются на этом устройстве.",
            link: nil,
            is_published: true,
            created_at: "2026-05-04T09:00:00+03:00",
            updated_at: nil
        )
    ]

    static var groupFiles: GroupFilesResponse {
        GroupFilesResponse(
            groupName: defaultGroup.group_name,
            files: [
                GroupFileEntry(
                    id: "demo-file-5",
                    sender: "Белов Антон Петрович",
                    date: demoDayFirst(1),
                    time: "09:06:57",
                    subject: "Вычислительные машины и сети",
                    message: "",
                    messageMarkdown: """
                    Высылаю первую лабораторную работу.
                    Основная задача: **Сделать блок-схему работы команды** *choice /c*
                    Всё оформить в виде распечатанного отчёта.
                    Так же прикрепляю титульный лист, для вашего удобства его достаточно будет привести в чувство, если работать будете в бригадах. **Бригады до 3–4 человек.**
                    Методичка по ассемблеру: https://example.com/demo/tasm-guide
                    Успехов, А.П.
                    """,
                    isRead: false,
                    files: [
                        GroupFileAttachment(fileName: "tasm.zip", fileUrl: "https://example.com/demo/tasm.zip"),
                        GroupFileAttachment(fileName: "Лабораторная работа 1.pdf", fileUrl: "https://www.w3.org/WAI/ER/tests/xhtml/testfiles/resources/pdf/dummy.pdf"),
                        GroupFileAttachment(fileName: "Титульный лист.docx", fileUrl: "https://example.com/demo/title.docx")
                    ]
                ),
                GroupFileEntry(
                    id: "demo-file-4",
                    sender: "Кузнецова М.С.",
                    date: demoDayFirst(3),
                    time: "16:20:11",
                    subject: "Управление данными",
                    message: "",
                    messageMarkdown: """
                    Уважаемые студенты!

                    Материалы по курсу лежат тут:

                    [https://disk.yandex.ru/d/demo](<https://disk.yandex.ru/d/demo>)
                    """,
                    isRead: false,
                    files: []
                ),
                GroupFileEntry(
                    id: "demo-file-3",
                    sender: "Смирнов Д.Н.",
                    date: demoDayFirst(3),
                    time: "11:02:40",
                    subject: "Архитектура ЭВМ",
                    message: "",
                    messageMarkdown: """
                    Прикладываю табличку, кто что сдал.
                    [Актуальный список сданных работ](<https://docs.google.com/spreadsheets/d/demo>)

                    [Assembler для DOS, Windows и Unix](<https://example.com/demo/assembler>)
                    """,
                    isRead: true,
                    files: []
                ),
                GroupFileEntry(
                    id: "demo-file-1",
                    sender: "Иванов И.И.",
                    date: demoDayFirst(5),
                    time: "12:10",
                    subject: "Материалы к лабораторной",
                    message: "Прикрепляю требования к проекту и чек-лист сдачи.",
                    messageMarkdown: "Прикрепляю требования к проекту и чек-лист сдачи.\n[Список сданных работ](<https://docs.google.com/spreadsheets/d/demo>)",
                    isRead: false,
                    files: [
                        GroupFileAttachment(
                            fileName: "ios-lab-checklist.pdf",
                            fileUrl: "https://www.w3.org/WAI/ER/tests/xhtml/testfiles/resources/pdf/dummy.pdf"
                        )
                    ]
                ),
                GroupFileEntry(
                    id: "demo-file-2",
                    sender: "Соколова А.В.",
                    date: demoDayFirst(8),
                    time: "15:30",
                    subject: "UX-референсы",
                    message: "Подборка материалов для обсуждения на практике.",
                    isRead: true,
                    files: [
                        GroupFileAttachment(
                            fileName: "ux-notes.txt",
                            fileUrl: "https://example.com/demo/ux-notes.txt"
                        )
                    ]
                )
            ]
        )
    }

    static func exams() -> [ExamResponse] {
        let firstDay = SessionDay.starting(inDays: SessionDay.firstExam)
        let secondDay = SessionDay.starting(inDays: SessionDay.secondExam)

        return [
            ExamResponse(date: firstDay.date, day_of_week: firstDay.weekday, pair_number: "2", time_start: "10:45", time_end: "12:20", subject: "Разработка под iOS", teacher: "Иванов И.И.", room: "А-201", type: "Экзамен"),
            ExamResponse(date: secondDay.date, day_of_week: secondDay.weekday, pair_number: "1", time_start: "09:00", time_end: "10:35", subject: "Сетевые технологии", teacher: "Кузнецова М.С.", room: "В-118", type: "Зачет")
        ]
    }

    static func session() -> [SessionResponse] {
        let day = SessionDay.starting(inDays: SessionDay.consultation)

        return [
            SessionResponse(date: day.date, day_of_week: day.weekday, pair_number: "3", time_start: "13:00", time_end: "14:35", subject: "Архитектура мобильных приложений", teacher: "Смирнов Д.Н.", room: "Б-404", type: "Консультация")
        ]
    }

    private enum SessionDay {
        static let consultation = 3
        static let firstExam = 5
        static let secondExam = 8

        static func starting(inDays days: Int) -> (date: String, weekday: String) {
            let day = calendar.date(byAdding: .day, value: days, to: Date()) ?? Date()

            return (
                date: dateFormatter.string(from: day),
                weekday: weekdayFormatter.string(from: day).capitalized
            )
        }

        private static let timeZone = TimeZone(identifier: "Europe/Moscow")

        private static let calendar: Calendar = {
            var calendar = Calendar(identifier: .gregorian)
            if let timeZone {
                calendar.timeZone = timeZone
            }
            return calendar
        }()

        private static let dateFormatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = timeZone
            formatter.dateFormat = "dd.MM.yyyy"
            return formatter
        }()

        private static let weekdayFormatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Formatters.ruLocale
            formatter.timeZone = timeZone
            formatter.dateFormat = "EEEE"
            return formatter
        }()
    }

    static func attendanceMarks(weekStart: String) -> GetAttendanceMarksWeekResponse {
        let start = Formatters.serverDate.date(from: weekStart) ?? Date()
        let end = Calendar.currentRu.date(byAdding: .day, value: 7, to: start) ?? start
        let firstDay = Formatters.serverDate.string(from: start)
        let nextWeek = Formatters.serverDate.string(from: end)
        let today = demoDay(0)
        let marks = demoPassedLessons().compactMap { lesson -> AttendanceMarkEntry? in
            guard lesson.day >= firstDay, lesson.day < nextWeek, lesson.day < today,
                  lesson.index % 7 != 3 else { return nil }
            return AttendanceMarkEntry(
                rasp_id: "demo-week-\(lesson.index)",
                week_id: "demo-week",
                subject: lesson.template.subject,
                lesson_time: "\(lesson.template.startTime) - \(lesson.template.endTime)",
                lesson_date: lesson.day,
                mark_type: lesson.index % 3 == 0 ? "manual" : "auto",
                marked_at: nil
            )
        }
        return GetAttendanceMarksWeekResponse(week_start: weekStart, marks: marks)
    }

    static func roomPhotos(roomName: String) -> [RoomPhotoResponse] {
        [
            RoomPhotoResponse(
                id: 7001,
                room_name: roomName,
                user_id: DemoModeStore.reviewUserId,
                photo_url: "https://upload.wikimedia.org/wikipedia/commons/3/3f/Fronalpstock_big.jpg",
                status: "approved",
                created_at: "2026-03-18T12:00:00+03:00"
            )
        ]
    }

    static func roomDay(room: String, date: String) -> RoomDayResponse {
        func group(_ id: Int, _ name: String) -> RoomDayResponse.Group {
            RoomDayResponse.Group(group_id: id, group_name: name)
        }
        func lesson(_ number: String, _ start: String, _ end: String, _ subject: String, _ type: String,
                    _ teacher: String, _ groups: [RoomDayResponse.Group]) -> RoomDayResponse.Lesson {
            RoomDayResponse.Lesson(pair_number: number, time_start: start, time_end: end, subject: subject,
                                   type: type, teacher: teacher, groups: groups)
        }

        let lecture = lesson("1", "09:00", "10:35", "Высшая математика", "Лекция", "Иванов И.И.",
                             [group(1, "ИКПИ-21"), group(2, "ИКПИ-22"), group(3, "ИКПИ-23")])
        let practice = lesson("2", "10:45", "12:20", "Программирование", "Практические занятия", "Петров П.П.",
                              [group(4, "ИСТ-31")])
        let own = lesson("3", "13:00", "14:35", "Разработка под iOS", "Лабораторная работа", "Иванов И.И.",
                         [group(9001, "ДЕМО-01"), group(9002, "РТ-2511")])
        let physics = lesson("4", "14:45", "16:20", "Физика", "Лабораторная работа", "Сидорова А.В.",
                             [group(5, "ИКТ-12")])
        let english = lesson("5", "16:30", "18:05", "Английский язык", "Практические занятия", "Smith J.",
                             [group(6, "ИСТ-32")])
        let evening = lesson("6", "18:15", "19:50", "Базы данных", "Лекция", "Кузнецов К.К.",
                             [group(7, "ИКТ-21"), group(8, "ИКТ-22")])

        let weekday = Formatters.makeServerDateFormatter().date(from: date)
            .map { Calendar.currentRu.component(.weekday, from: $0) } ?? 3
        let lessons: [RoomDayResponse.Lesson]
        switch weekday {
        case 2: lessons = [practice, english]
        case 3: lessons = [lecture, practice, own, physics]
        case 4: lessons = [lecture, own, evening]
        case 5: lessons = [practice, physics, english, evening]
        case 6: lessons = [lecture]
        case 7: lessons = []
        default: lessons = [own]
        }

        return RoomDayResponse(room: room, date: date, complete: true, lessons: lessons)
    }

    static func mySuggestions() -> [Suggestion] {
        [
            Suggestion(
                id: 8101,
                user_id: nil,
                text: "Добавить быстрый переход из пары к карте корпуса.",
                images: [],
                status: "in_progress",
                created_at: demoDay(4) + " 12:40:00",
                updated_at: demoDay(2) + " 09:15:00",
                events: [
                    SuggestionEvent(status: "new", comment: nil, created_at: demoDay(4) + " 12:40:00"),
                    SuggestionEvent(status: "accepted", comment: "Хорошая идея, берём в план.", created_at: demoDay(3) + " 10:00:00"),
                    SuggestionEvent(status: "in_progress", comment: nil, created_at: demoDay(2) + " 09:15:00")
                ]
            ),
            Suggestion(
                id: 8102,
                user_id: nil,
                text: "Тёмная тема для виджета расписания на рабочем столе.",
                images: [],
                status: "done",
                created_at: demoDay(22) + " 18:05:00",
                updated_at: demoDay(12) + " 14:30:00",
                events: [
                    SuggestionEvent(status: "new", comment: nil, created_at: demoDay(22) + " 18:05:00"),
                    SuggestionEvent(status: "accepted", comment: nil, created_at: demoDay(21) + " 11:20:00"),
                    SuggestionEvent(status: "in_progress", comment: nil, created_at: demoDay(17) + " 12:00:00"),
                    SuggestionEvent(status: "done", comment: "Готово в версии 3.4. Спасибо!", created_at: demoDay(12) + " 14:30:00")
                ]
            ),
            Suggestion(
                id: 8103,
                user_id: nil,
                text: "Синхронизация заметок между устройствами.",
                images: [],
                status: "rejected",
                created_at: demoDay(40) + " 09:00:00",
                updated_at: demoDay(38) + " 16:45:00",
                events: [
                    SuggestionEvent(status: "new", comment: nil, created_at: demoDay(40) + " 09:00:00"),
                    SuggestionEvent(status: "rejected", comment: "Пока не планируем — нет облачного хранилища заметок.", created_at: demoDay(38) + " 16:45:00")
                ]
            )
        ]
    }

    static func userMessagingSnapshot(currentUserId: String = DemoModeStore.reviewUserId) -> UserMessagingSnapshot {
        struct Line {
            let isMine: Bool
            let text: String
            let minutesAgo: Double
        }
        func mine(_ text: String, _ minutesAgo: Double) -> Line { Line(isMine: true, text: text, minutesAgo: minutesAgo) }
        func theirs(_ text: String, _ minutesAgo: Double) -> Line { Line(isMine: false, text: text, minutesAgo: minutesAgo) }

        let now = Date()
        let hour = 60.0
        let day = 24 * hour
        var chats: [UserChat] = []
        var messagesByChat: [String: [UserMessage]] = [:]

        func addChat(
            _ id: Int,
            with userId: String,
            unread: Int = 0,
            isRead: Bool = true,
            reaction: String? = nil,
            _ lines: [Line]
        ) {
            guard let user = publicUsers.first(where: { $0.userId == userId }) else { return }
            let peer = UserChatPeer(
                userId: userId,
                firstName: user.firstName,
                lastName: user.lastName,
                avatarURL: nil,
                status: user.status,
                emojiId: nil,
                isPublic: true
            )
            let messages = lines.enumerated().map { index, line -> UserMessage in
                let sentAt = now.addingTimeInterval(-line.minutesAgo * 60)
                let isLast = index == lines.count - 1
                let isUnread = line.isMine ? isLast && !isRead : index >= lines.count - unread
                let reactions: UserMessageReactions? = isLast ? reaction.map {
                    UserMessageReactions(items: [UserMessageReaction(emoji: $0, count: 1, userIds: [userId])], version: 1)
                } : nil
                return UserMessage(
                    localId: "demo-msg-\(id)-\(index)",
                    messageId: id * 100 + index,
                    chatId: id,
                    senderUserId: line.isMine ? currentUserId : userId,
                    clientMessageId: nil,
                    body: line.text,
                    messageType: "text",
                    sentAt: sentAt,
                    deliveredAt: sentAt.addingTimeInterval(5),
                    readAt: isUnread ? nil : sentAt.addingTimeInterval(30),
                    editedAt: nil,
                    deletedAt: nil,
                    version: 1,
                    isDeleted: false,
                    localFailure: nil,
                    reactions: reactions ?? .empty
                )
            }
            guard let first = messages.first, let last = messages.last else { return }
            chats.append(UserChat(
                id: id,
                chatType: "direct",
                peer: peer,
                lastMessage: last,
                unreadCount: unread,
                lastEventId: 8500 + id,
                createdAt: first.sentAt,
                updatedAt: last.sentAt,
                unseenReaction: reaction.map {
                    UserChatUnseenReaction(
                        messageId: id * 100 + lines.count - 1,
                        userId: userId,
                        emoji: $0,
                        reactedAt: last.sentAt.addingTimeInterval(120),
                        messageBody: last.body
                    )
                },
                members: [peer]
            ))
            messagesByChat["\(id)"] = messages
        }

        addChat(501, with: "demo-user-2", reaction: "❤️", [
            theirs("Привет! Методичку к третьей лабе закинула в файлы группы", 3 * hour),
            mine("Спасибо! А отчёт нужен печатный?", 2.9 * hour),
            theirs("Да, но титульник можно один на бригаду", 2.8 * hour),
            mine("Ура, спасибо!", 2.7 * hour)
        ])
        addChat(502, with: "demo-user-3", unread: 2, [
            mine("Как там диаграммы?", 95),
            theirs("Почти готово, осталась схема базы", 70),
            theirs("Идём в столовую после второй?", 12),
            theirs("Там сегодня сырники", 11)
        ])
        addChat(505, with: "demo-user-1", isRead: false, [
            theirs("Займёшь место у розетки?", 5 * hour),
            mine("Уже держу, третий ряд слева", 4.9 * hour)
        ])
        addChat(506, with: "demo-user-6", [
            mine("Ты на консультацию по сетям идёшь?", day + 3 * hour),
            theirs("Да, в четверг. Могу взять твои вопросы", day + 2 * hour)
        ])
        addChat(508, with: "demo-user-8", [
            theirs("Как тебе новый экран профиля? Отступы не слишком большие?", 2 * day + hour),
            mine("Мне нравится! Только заголовок можно покрупнее", 2 * day)
        ])
        addChat(509, with: "demo-user-9", [
            mine("Твоя книга по Swift ждёт в коворкинге", 4 * day + hour),
            theirs("Супер, забрал", 4 * day)
        ])

        let groups = demoGroupChats(currentUserId: currentUserId)
        let loaded = UserChatPaginationState(nextBeforeMessageId: nil, hasLoadedInitialPage: true, isLoadingMore: false, reachedHistoryEnd: true)
        messagesByChat.merge(groups.messagesByChat) { current, _ in current }

        return UserMessagingSnapshot(
            chats: (groups.chats + chats).sorted { $0.listActivityDate > $1.listActivityDate },
            messagesByChat: messagesByChat,
            paginationByChat: Dictionary(uniqueKeysWithValues: messagesByChat.keys.map { ($0, loaded) }),
            pendingOperations: [],
            syncState: MessagingSyncState(cursor: 9100, connectionState: .disconnected, hydratedUserId: currentUserId)
        )
    }

    static func notificationFeed(beforeId: Int?) -> NotificationFeedPage {
        guard beforeId == nil else {
            return NotificationFeedPage(items: [], hasMore: false, unreadCount: 0)
        }

        let now = Date()
        func ago(_ hours: Double) -> Date { now.addingTimeInterval(-hours * 3600) }

        let items = [
            NotificationFeedItem(
                id: 9101,
                kind: NotificationKind.scheduleChange,
                title: "Изменения в расписании",
                body: "Расписание вашей группы изменилось — посмотрите, что именно",
                link: "bonchhub-demo://schedule/changes",
                createdAt: ago(2)
            ),
            NotificationFeedItem(
                id: 9102,
                kind: NotificationKind.lkZachetka,
                title: "Появились новые оценки",
                body: "В зачётке добавлены 2 оценки",
                link: "bonchhub-demo://menu/zachetka",
                occurrences: 2,
                createdAt: ago(6)
            ),
            NotificationFeedItem(
                id: 9103,
                kind: NotificationKind.award,
                title: "Новая награда",
                body: "Вам вручили награду «Первый отзыв»",
                link: "bonchhub-demo://profile",
                createdAt: ago(27),
                readAt: ago(20)
            ),
            NotificationFeedItem(
                id: 9104,
                kind: NotificationKind.lkGroupFiles,
                title: "Файлы группы",
                body: "Преподаватель добавил 3 файла",
                link: "bonchhub-demo://messages/files",
                createdAt: ago(30),
                readAt: ago(28)
            ),
            NotificationFeedItem(
                id: 9105,
                kind: NotificationKind.suggestionStatus,
                title: "Предложение в работе",
                body: "«Добавить быстрый переход из пары к карте корпуса» взято в работу",
                link: "bonchhub-demo://profile/my-suggestions",
                createdAt: ago(54),
                readAt: ago(50)
            )
        ]

        return NotificationFeedPage(
            items: items,
            hasMore: false,
            unreadCount: items.filter(\.isUnread).count
        )
    }
}
