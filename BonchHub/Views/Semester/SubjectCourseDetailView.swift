import SwiftUI

struct SubjectCourseDetailView: View {
    let course: SubjectCourse
    var term: SemesterTerm?

    @State private var now = Date()
    @ObservedObject private var recordStore = SemesterRecordStore.shared

    private var calendar: Calendar { .currentRu }

    private var record: SemesterRecord? {
        guard let record = recordStore.record,
              record.hasAttendanceData || record.hasData(course: course) else { return nil }
        return record
    }

    var body: some View {
        List {
            Section {
                Text(course.title)
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 6, trailing: 20))
                    .accessibilityAddTraits(.isHeader)

                if let record {
                    CourseRecordSummaryTiles(
                        summary: record.summary(course: course, now: now, calendar: calendar),
                        showsAttendance: record.hasAttendanceData
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                }
            }

            ForEach(course.rows) { row in
                let lessonRecords = record?.lessons(course: course, row: row)
                Section {
                    CourseProgressRow(row: row, now: now, records: lessonRecords)
                        .padding(.vertical, 4)
                        .listRowSeparator(.hidden)

                    ForEach(Array(row.occurrences.enumerated()), id: \.element) { index, occurrence in
                        occurrenceRow(
                            row: row,
                            index: index,
                            occurrence: occurrence,
                            record: lessonRecords?[index]
                        )
                    }
                } header: {
                    Text(row.kind.pluralTitle)
                } footer: {
                    Text(footer(for: row))
                }
            }

            if let record {
                let unplaced = record.unplacedDays(course: course)
                if !unplaced.isEmpty {
                    Section {
                        ForEach(unplaced) { day in
                            unplacedRow(day)
                        }
                    } header: {
                        Text(SemesterRecordCopy.unplacedHeader)
                    } footer: {
                        Text(SemesterRecordCopy.unplacedFooter)
                    }
                }
            }

            Section {
            } footer: {
                Text(provenance)
            }
        }
        .winterListBackground()
        .listStyle(.insetGrouped)
        .navigationTitle("Ход дисциплины")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { now = Date() }
    }

    private func occurrenceRow(
        row: SubjectCourseRow,
        index: Int,
        occurrence: SubjectCourseOccurrence,
        record: LessonRecord?
    ) -> some View {
        let isPassed = occurrence.start(in: calendar) <= now
        let isNext = !isPassed && row.next(after: now, calendar: calendar) == occurrence
        let dayMarks = record?.sharedDayMarks ?? []
        let showsDayMarks = !dayMarks.isEmpty
            && row.occurrences.first(where: { $0.day == occurrence.day }) == occurrence

        var spokenLabel = "\(index + 1). \(occurrence.dayAndTimeTitle)"
        if isPassed {
            spokenLabel += ", прошло"
        } else if isNext {
            spokenLabel += ", следующее"
        }
        if let record {
            let details = LessonRecordBadges.spoken(record, includesDayMarks: showsDayMarks)
            if !details.isEmpty {
                spokenLabel += ", " + details
            }
        }

        return HStack(spacing: 12) {
            Text("\(index + 1)")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(isPassed ? AnyShapeStyle(.tertiary) : AnyShapeStyle(row.kind.lessonType.color))
                .frame(minWidth: 22, alignment: .trailing)

            VStack(alignment: .leading, spacing: 1) {
                Text(occurrence.dayTitle)
                    .foregroundStyle(isPassed ? .secondary : .primary)

                if showsDayMarks {
                    Text(SemesterRecordCopy.dayMarksCaption(lessons: lessonsCount(on: occurrence.day)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 8)

            if let record, !record.grades.isEmpty {
                LessonGrades(grades: record.grades)
            }

            if showsDayMarks {
                DayMarksBadge(marks: dayMarks)
            }

            if let record {
                LessonAttendanceMark(attendance: record.attendance)
            }

            if isNext {
                Text("Следующее")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(row.kind.lessonType.color)
            }

            Text(occurrence.timeTitle)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(spokenLabel))
    }

    private func lessonsCount(on day: Date) -> Int {
        course.rows.reduce(0) { count, row in
            count + row.occurrences.filter { $0.day == day }.count
        }
    }

    private func unplacedRow(_ day: UnplacedJournalDay) -> some View {
        HStack(spacing: 12) {
            Text(Formatters.fullDate.string(from: day.day))
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            ForEach(Array(day.marks.enumerated()), id: \.offset) { _, mark in
                Text(mark)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(GradeStyle.color(for: mark))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var provenance: String {
        var text = "Считается по опубликованному расписанию группы"
        if let term {
            text += ", \(term.title.lowercased())"
        }
        text += "."
        if let record {
            text += " " + SemesterRecordCopy.provenance(record)
        }
        return text
    }

    private func footer(for row: SubjectCourseRow) -> String {
        let remaining = row.remainingCount(now: now, calendar: calendar)

        guard remaining > 0 else {
            guard let last = row.last else { return "" }
            return "Закончились \(last.dayTitle)."
        }

        var text = "Осталось \(row.kind.counted(remaining))"
        if let last = row.last {
            text += ", последнее \(last.dayTitle)"
        }
        return text + "."
    }
}
