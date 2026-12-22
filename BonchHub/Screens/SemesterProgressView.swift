import SwiftUI

struct SemesterProgressView: View {
    @ObservedObject private var store = SemesterProgressStore.shared
    @ObservedObject private var recordStore = SemesterRecordStore.shared
    @AppStorage("semesterProgressSortsByDeadline") private var sortsByDeadline = true
    @State private var now = Date()

    private var courses: [SubjectCourse] {
        guard let map = store.map else { return [] }
        return sortsByDeadline ? map.coursesByDeadline(now: now) : map.coursesByTitle()
    }

    var body: some View {
        Group {
            if let map = store.map, !map.isEmpty {
                content(map: map)
            } else if store.isLoading {
                ProgressView("Загружаем")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                emptyState
            }
        }
        .navigationTitle("Ход семестра")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if store.map != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    sortMenu
                }
            }
        }
        .task {
            now = Date()
            if let groupId = currentGroupId {
                store.load(groupId: groupId)
            }
            recordStore.load()
        }
        .refreshable {
            recordStore.load(forceRefresh: true)
            guard let groupId = currentGroupId else { return }
            store.load(groupId: groupId, forceRefresh: true)
        }
    }

    private func content(map: SubjectCourseMap) -> some View {
        List {
            Section {
                ForEach(courses) { course in
                    NavigationLink {
                        SubjectCourseDetailView(course: course, term: map.term)
                    } label: {
                        courseRow(
                            course,
                            showsTotal: map.coverage.isComplete,
                            record: recordStore.record
                        )
                    }
                }
            } header: {
                Text(map.term.title)
            } footer: {
                Text(footer(for: map))
            }
        }
        .winterListBackground()
        .listStyle(.insetGrouped)
    }

    private func courseRow(_ course: SubjectCourse, showsTotal: Bool, record: SemesterRecord?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(course.title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(subtitle(for: course))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let record, record.hasData(course: course) {
                        CourseRecordPills(summary: record.summary(course: course, now: now))
                    }
                }
            }

            ForEach(course.rows) { row in
                CourseProgressRow(
                    row: row,
                    now: now,
                    showsTotal: showsTotal,
                    records: lessonRecords(record, course: course, row: row)
                )
            }
        }
        .padding(.vertical, 6)
    }

    private func lessonRecords(
        _ record: SemesterRecord?,
        course: SubjectCourse,
        row: SubjectCourseRow
    ) -> [LessonRecord]? {
        guard let record, record.hasAttendanceData || record.hasData(course: course) else { return nil }
        return record.lessons(course: course, row: row)
    }

    private func subtitle(for course: SubjectCourse) -> String {
        let remaining = course.remainingCount(now: now, calendar: .currentRu)

        guard remaining > 0 else {
            guard let last = course.lastOccurrence else { return "Занятий не осталось" }
            return "Занятия закончились \(last.dayTitle)"
        }

        var text = RussianPlural.counted(remaining, "занятие", "занятия", "занятий") + " впереди"
        if let last = course.lastOccurrence {
            text += ", последнее \(last.dayTitle)"
        }
        return text
    }

    private func footer(for map: SubjectCourseMap) -> String {
        var text: String
        if map.coverage.isComplete {
            text = "Считается по опубликованному расписанию группы: занятие в расписании — занятие в счёте."
        } else {
            text = "Известно \(map.coverage.weeksKnown) "
                + RussianPlural.form(map.coverage.weeksKnown, "неделя", "недели", "недель")
                + " семестра из \(map.coverage.weeksTotal) — пока показываем только то, сколько занятий уже прошло."
        }
        if let record = recordStore.record {
            text += "\n\n" + SemesterRecordCopy.provenance(record)
        }
        return text
    }

    @ViewBuilder
    private var emptyState: some View {
        if currentGroupId == nil {
            ContentUnavailableView {
                Label("Группа не выбрана", systemImage: "person.2")
            } description: {
                Text("Ход семестра считается по расписанию группы. Выберите её на экране расписания.")
            }
        } else {
            ContentUnavailableView {
                Label("Ход семестра не посчитан", systemImage: "list.number")
            } description: {
                if let errorMessage = store.errorMessage {
                    Text(errorMessage)
                } else {
                    Text("Расписание семестра ещё собирается. Загляните позже — счёт появится сам.")
                }
            }
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Порядок", selection: $sortsByDeadline) {
                Text("Что закончится раньше").tag(true)
                Text("По алфавиту").tag(false)
            }
            .pickerStyle(.inline)
        } label: {
            Label("Порядок", systemImage: "arrow.up.arrow.down")
        }
    }

    private var currentGroupId: Int? {
        UserDefaults.standard.string(forKey: "selectedGroupId").flatMap(Int.init)
    }
}
