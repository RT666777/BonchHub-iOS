import SwiftUI

struct CourseProgressScale: View {
    let total: Int
    let passed: Int
    var highlight: Int?
    let color: Color
    var height: CGFloat = 6
    var marks: [ScaleSegmentMark]? = nil

    private let maximumSegments = 24
    private let spacing: CGFloat = 3

    private var highlightedIndex: Int { (highlight ?? passed) - 1 }

    var body: some View {
        Group {
            if total <= 0 {
                Capsule().fill(.quaternary)
                    .frame(height: height)
            } else if total <= maximumSegments {
                VStack(spacing: 3) {
                    segments
                        .frame(height: height)
                    if showsLabels {
                        labels
                    }
                }
            } else {
                continuousBar
                    .frame(height: height)
            }
        }
        .accessibilityHidden(true)
    }

    private var showsLabels: Bool {
        guard let marks, marks.count == total else { return false }
        return marks.contains { $0.label != nil }
    }

    private var labels: some View {
        HStack(spacing: spacing) {
            ForEach(0 ..< total, id: \.self) { index in
                Group {
                    if let label = marks?[index].label {
                        Text(label.text)
                            .foregroundStyle(label.color)
                    } else {
                        Text(" ")
                    }
                }
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var segments: some View {
        HStack(spacing: spacing) {
            ForEach(0 ..< total, id: \.self) { index in
                Capsule()
                    .fill(fill(at: index))
                    .overlay {
                        if isAbsent(at: index) {
                            Capsule().strokeBorder(Color.red, lineWidth: 1.5)
                        }
                    }
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func isAbsent(at index: Int) -> Bool {
        guard let marks, marks.count == total else { return false }
        return marks[index].attendance == .absent
    }

    private var continuousBar: some View {
        GeometryReader { geometry in
            let fraction = min(max(Double(passed) / Double(total), 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(color)
                    .frame(width: geometry.size.width * fraction)
            }
        }
    }

    private func fill(at index: Int) -> AnyShapeStyle {
        if let marks, marks.count == total {
            return markedFill(marks[index], isPassed: index < passed)
        }
        if index == highlightedIndex {
            return AnyShapeStyle(color)
        }
        if index < passed {
            return AnyShapeStyle(color.opacity(0.35))
        }
        return AnyShapeStyle(.quaternary)
    }

    private func markedFill(_ mark: ScaleSegmentMark, isPassed: Bool) -> AnyShapeStyle {
        switch mark.attendance {
        case .attended:
            return AnyShapeStyle(color)
        case .absent:
            return AnyShapeStyle(Color.clear)
        case .unknown:
            return isPassed ? AnyShapeStyle(color.opacity(0.35)) : AnyShapeStyle(.quaternary)
        }
    }
}

struct ScaleSegmentMark: Equatable {
    enum Attendance: Equatable {
        case attended
        case absent
        case unknown
    }

    struct Label: Equatable {
        let text: String
        let color: Color
    }

    let attendance: Attendance
    let label: Label?

    init(record: LessonRecord) {
        switch record.attendance {
        case .marked: attendance = .attended
        case .absent: attendance = .absent
        case .unknown: attendance = .unknown
        }
        if !record.grades.isEmpty {
            let text = record.grades.joined(separator: " ")
            let color = record.grades.count == 1
                ? GradeStyle.color(for: record.grades[0])
                : Color.primary
            label = Label(text: text, color: color)
        } else if attendance == .absent {
            label = Label(text: "Н", color: .red)
        } else {
            label = nil
        }
    }
}

enum GradeStyle {
    static func color(for mark: String) -> Color {
        if JournalMarks.absenceCount(mark) > 0 { return .red }
        guard let value = JournalMarks.gradeValue(mark) else { return .primary }
        return DiaryAverageStyle.color(forMark: value)
    }
}

struct CourseProgressRow: View {
    let row: SubjectCourseRow
    let now: Date
    var showsTotal: Bool = true
    var highlight: Int?
    var records: [LessonRecord]? = nil

    private var passed: Int { row.passedCount(now: now, calendar: .currentRu) }

    private var segmentMarks: [ScaleSegmentMark]? {
        guard let records, records.count == row.total else { return nil }
        return records.map { ScaleSegmentMark(record: $0) }
    }

    private var spokenCount: String {
        showsTotal
            ? "\(row.kind.pluralTitle): \(passed) из \(row.total)"
            : "\(row.kind.pluralTitle): прошло \(passed)"
    }

    private var spokenMarks: String {
        guard let records else { return "" }
        let absences = records.filter { $0.attendance == .absent }.count
        let grades = records.flatMap(\.grades)
        var parts: [String] = []
        if absences > 0 {
            parts.append(RussianPlural.counted(absences, "пропуск", "пропуска", "пропусков"))
        }
        if !grades.isEmpty {
            parts.append("оценки \(grades.joined(separator: ", "))")
        }
        return parts.isEmpty ? "" : ", " + parts.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(row.kind.pluralTitle)
                    .font(.subheadline.weight(.medium))

                Spacer(minLength: 8)

                Text(showsTotal ? "\(passed) из \(row.total)" : "прошло \(passed)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(passed >= row.total ? .secondary : .primary)
            }

            CourseProgressScale(
                total: row.total,
                passed: passed,
                highlight: highlight,
                color: row.kind.lessonType.color,
                marks: segmentMarks
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenCount + spokenMarks)
    }
}

extension SubjectCourseOccurrence {
    var dayTitle: String {
        Formatters.fullDate.string(from: day)
    }

    var dayAndTimeTitle: String {
        "\(dayTitle), \(timeTitle)"
    }

    var timeTitle: String {
        String(format: "%02d:%02d", minuteOfDay / 60, minuteOfDay % 60)
    }
}

extension String {
    var sentenceCased: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}
