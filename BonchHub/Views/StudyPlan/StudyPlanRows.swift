import Combine
import SwiftUI

@MainActor
final class StudyPlanSummaryModel: ObservableObject {
    @Published var summary = StudyPlanSummary(semesters: [])
    @Published var progress: StudyPlanProgress?
}

struct StudyPlanSummaryCard: View {
    @ObservedObject var model: StudyPlanSummaryModel

    private var summary: StudyPlanSummary { model.summary }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(metrics) { metric in
                        StudyPlanMetricView(metric: metric)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                    GridRow {
                        StudyPlanMetricView(metric: metrics[0])
                        StudyPlanMetricView(metric: metrics[1])
                    }
                    GridRow {
                        StudyPlanMetricView(metric: metrics[2])
                        StudyPlanMetricView(metric: metrics[3])
                    }
                }
            }

            if let progress = model.progress {
                StudyPlanProgressBar(progress: progress)
            }
        }
        .padding(.vertical, 6)
    }

    private var metrics: [StudyPlanMetric] {
        [
            StudyPlanMetric(
                id: "disciplines",
                value: summary.disciplineCount,
                label: RussianPlural.form(summary.disciplineCount, "дисциплина", "дисциплины", "дисциплин"),
                color: .primary
            ),
            StudyPlanMetric(
                id: "exams",
                value: summary.examCount,
                label: RussianPlural.form(summary.examCount, "экзамен", "экзамена", "экзаменов"),
                color: StudyPlanControl.exam.color
            ),
            StudyPlanMetric(
                id: "zachets",
                value: summary.zachetCount,
                label: RussianPlural.form(summary.zachetCount, "зачёт", "зачёта", "зачётов"),
                color: StudyPlanControl.zachet.color
            ),
            StudyPlanMetric(
                id: "courseworks",
                value: summary.courseworkCount,
                label: RussianPlural.form(summary.courseworkCount, "курсовая", "курсовые", "курсовых"),
                color: StudyPlanControl.courseProject.color
            )
        ]
    }
}

struct StudyPlanMetric: Identifiable {
    let id: String
    let value: Int
    let label: String
    let color: Color
}

struct StudyPlanMetricView: View {
    let metric: StudyPlanMetric

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(metric.value, format: .number)
                .font(.title2.weight(.bold))
                .fontDesign(.rounded)
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(metric.value)))
                .foregroundStyle(metric.value == 0 ? Color.secondary : metric.color)
            Text(metric.label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

struct StudyPlanProgressBar: View {
    let progress: StudyPlanProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                Spacer(minLength: 8)
                Text("\(progress.percent)%")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(progress.percent)))
            }
            .font(.footnote)

            ProgressView(value: progress.fraction)
                .tint(progress.isFinished ? .green : .accentColor)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        if progress.isFinished { return "Пройден полностью" }
        if progress.isAhead { return "Ещё впереди" }
        if progress.includesCurrent {
            return "Идёт \(progress.passed + 1)-й семестр из \(progress.total)"
        }
        return "Пройдено \(progress.passed) из \(progress.total)"
    }
}

struct StudyPlanSubjectRow: View {
    let subject: StudyPlanSubject

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(subject.name)
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let hours = subject.hoursTotal {
                    Text("\(hours) ч")
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            if !subject.controls.isEmpty || auditHours != nil {
                TagFlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(subject.controls, id: \.self) { control in
                        StudyPlanControlBadge(control: control)
                    }
                    if let auditHours {
                        Text("\(auditHours) ауд.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var auditHours: Int? {
        guard let audit = subject.hoursAudit, audit > 0 else { return nil }
        return audit
    }
}

struct StudyPlanControlBadge: View {
    let control: StudyPlanControl

    var body: some View {
        Text(control.shortTitle)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(control.color.opacity(0.15), in: Capsule())
            .foregroundStyle(control.color)
            .accessibilityLabel(control.title)
    }
}

extension StudyPlanControl {
    var color: Color {
        switch self {
        case .exam: return .purple
        case .zachet: return .green
        case .zachetWithGrade: return .teal
        case .courseProject: return .orange
        case .courseWork: return .blue
        }
    }
}

struct StudyPlanEmptySelectionView: View {
    let query: String
    let canWidenCourse: Bool
    let canResetControl: Bool
    let onWidenCourse: () -> Void
    let onResetControl: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Ничего не найдено", systemImage: "magnifyingglass")
        } description: {
            if query.isEmpty {
                Text("В выбранном курсе нет дисциплин с такой формой контроля.")
            } else {
                Text("По запросу «\(query)» в выбранном отборе ничего нет.")
            }
        } actions: {
            if canWidenCourse {
                Button("Искать во всех курсах", action: onWidenCourse)
            }
            if canResetControl {
                Button("Любая форма контроля", action: onResetControl)
            }
        }
    }
}
