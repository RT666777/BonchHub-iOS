import SwiftUI

enum SemesterRecordCopy {
    static func provenance(_ record: SemesterRecord) -> String {
        record.hasAttendanceData
            ? "Посещение — по отметкам в ЛК: автоотметка, кнопка в приложении или отметка на сайте. Оценки и «Н» — из дневника."
            : "Оценки и «Н» — из дневника ЛК."
    }

    static func dayMarksCaption(lessons: Int) -> String {
        lessons == 2
            ? "За обе пары дня"
            : "За \(lessons) " + RussianPlural.form(lessons, "пару", "пары", "пар") + " дня"
    }
    static let unplacedHeader = "Вне расписания"
    static let unplacedFooter = "Отметки дневника в дни, когда пар по этой дисциплине в расписании не было."

    static func attendanceTitle(isAutomatic: Bool) -> String {
        isAutomatic ? "Автоотметка" : "Отмечено"
    }

    static func attendanceColor(isAutomatic: Bool) -> Color {
        isAutomatic ? .teal : .green
    }

    static func averageText(_ value: Double) -> String {
        DiaryAverageStyle.format(value, digits: 1)
    }
}

struct CourseRecordPills: View {
    let summary: CourseRecordSummary

    var body: some View {
        HStack(spacing: 4) {
            if summary.absences > 0 {
                pill("\(summary.absences) Н", color: .red)
            }
            if let average = summary.average {
                pill("ср. \(SemesterRecordCopy.averageText(average))", color: DiaryAverageStyle.color(for: average))
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private func pill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.14)))
    }

    private var spoken: String {
        var parts: [String] = []
        if summary.absences > 0 {
            parts.append(RussianPlural.counted(summary.absences, "пропуск", "пропуска", "пропусков"))
        }
        if let average = summary.average {
            parts.append("средний балл \(SemesterRecordCopy.averageText(average))")
        }
        return parts.joined(separator: ", ")
    }
}

struct CourseRecordSummaryTiles: View {
    let summary: CourseRecordSummary
    let showsAttendance: Bool

    var body: some View {
        HStack(spacing: 8) {
            if showsAttendance {
                tile(
                    title: "Отметки",
                    value: Text("\(summary.markedCount)")
                        + Text(" из \(summary.passedCount)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary),
                    spoken: "Отметки: \(summary.markedCount) из \(summary.passedCount) прошедших"
                )
            }
            tile(
                title: "Пропуски",
                value: Text("\(summary.absences) Н")
                    .foregroundStyle(summary.absences > 0 ? Color.red : Color.primary),
                spoken: summary.absences > 0
                    ? RussianPlural.counted(summary.absences, "пропуск", "пропуска", "пропусков")
                    : "Пропусков нет"
            )
            tile(
                title: "Средний",
                value: averageValue,
                spoken: summary.average.map {
                    "Средний балл \(SemesterRecordCopy.averageText($0)), "
                        + RussianPlural.counted(summary.gradeValues.count, "оценка", "оценки", "оценок")
                } ?? "Оценок нет"
            )
        }
    }

    private var averageValue: Text {
        guard let average = summary.average else {
            return Text("—").foregroundStyle(.secondary)
        }
        return Text(SemesterRecordCopy.averageText(average))
            .foregroundStyle(DiaryAverageStyle.color(for: average))
            + Text(" · \(summary.gradeValues.count)")
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    private func tile(title: String, value: Text, spoken: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            value
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }
}

struct LessonAttendanceMark: View {
    let attendance: LessonAttendance

    static let columnWidth: CGFloat = 22

    var body: some View {
        Group {
            switch attendance {
            case .marked(let isAutomatic):
                Image(systemName: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(SemesterRecordCopy.attendanceColor(isAutomatic: isAutomatic))
            case .absent:
                Text("Н")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.red)
            case .unknown:
                Color.clear
            }
        }
        .frame(width: Self.columnWidth)
    }
}

struct LessonGrades: View {
    let grades: [String]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(grades.enumerated()), id: \.offset) { _, grade in
                Text(grade)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(GradeStyle.color(for: grade))
            }
        }
        .fixedSize()
    }
}

enum LessonRecordBadges {
    static func spoken(_ record: LessonRecord, includesDayMarks: Bool) -> String {
        var parts: [String] = []
        switch record.attendance {
        case .marked(let isAutomatic):
            parts.append(SemesterRecordCopy.attendanceTitle(isAutomatic: isAutomatic).lowercased())
        case .absent:
            parts.append("пропуск")
        case .unknown:
            break
        }
        if !record.grades.isEmpty {
            parts.append("оценка \(record.grades.joined(separator: " и "))")
        }
        if includesDayMarks, !record.sharedDayMarks.isEmpty {
            parts.append("за день: \(record.sharedDayMarks.joined(separator: " и "))")
        }
        return parts.joined(separator: ", ")
    }
}

struct DayMarksBadge: View {
    let marks: [String]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(marks.enumerated()), id: \.offset) { _, mark in
                Text(mark)
                    .foregroundStyle(GradeStyle.color(for: mark))
            }
        }
        .font(.system(.subheadline, design: .rounded).weight(.semibold))
        .padding(.horizontal, 7)
        .padding(.vertical, 1)
        .background(Capsule().fill(Color(.tertiarySystemFill)))
        .fixedSize()
    }
}
