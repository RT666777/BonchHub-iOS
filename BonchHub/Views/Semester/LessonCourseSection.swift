import SwiftUI

struct LessonCourseSection: View {
    let lesson: Lesson

    @ObservedObject private var store = SemesterProgressStore.shared

    private var course: SubjectCourse? {
        store.map?.course(forSubject: lesson.subject)
    }

    private var standing: SubjectCourseStanding? {
        store.standing(for: lesson)
    }

    var body: some View {
        if let standing, let course, let row = course.row(standing.kind) {
            NavigationLink {
                SubjectCourseDetailView(course: course, term: store.map?.term)
            } label: {
                card(standing: standing, row: row)
            }
            .buttonStyle(.plain)
        }
    }

    private func card(standing: SubjectCourseStanding, row: SubjectCourseRow) -> some View {
        let color = standing.kind.lessonType.color
        let passed = row.passedCount(now: Date(), calendar: .currentRu)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                Image(systemName: "list.number")
                    .font(.caption)
                    .foregroundColor(color)

                Text("Ход дисциплины")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .textCase(.uppercase)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }

            Text(title(for: standing))
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)

            CourseProgressScale(
                total: standing.isTotalKnown ? standing.total : max(standing.total, standing.ordinal),
                passed: passed,
                highlight: standing.ordinal,
                color: color,
                height: 8
            )

            Text(footnote(for: standing))
                .font(.footnote)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 5)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(standing.spokenText). \(footnote(for: standing))")
        .accessibilityHint("Открыть все занятия дисциплины")
    }

    private func title(for standing: SubjectCourseStanding) -> String {
        standing.isTotalKnown
            ? "\(standing.kind.singularTitle) \(standing.ordinal) из \(standing.total)"
            : standing.kind.ordinalTitle(standing.ordinal).sentenceCased
    }

    private func footnote(for standing: SubjectCourseStanding) -> String {
        switch standing.confidence {
        case .partialSemester:
            return "Расписание семестра ещё собирается — занятий может быть больше"
        case .lessonAddedLater:
            return "Пара появилась в расписании позже — занятий может быть больше"
        case .exact:
            guard standing.remaining > 0 else {
                return "Последнее занятие этого вида в семестре"
            }
            var parts = ["дальше ещё \(standing.kind.counted(standing.remaining))"]
            if let last = standing.last {
                parts.append("последнее \(last.dayTitle)")
            }
            return parts.joined(separator: " · ").sentenceCased
        }
    }
}
