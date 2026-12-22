import SwiftUI

struct DiaryGradeSummary: Equatable {
    let counts: [Int: Int]
    let absences: Int

    init(badges: [DiaryBadgeItem]) {
        var counts: [Int: Int] = [:]
        var absences = 0
        for badge in badges {
            if badge.type == .absence {
                absences += 1
            } else if let value = Int(badge.mark), (2...5).contains(value) {
                counts[value, default: 0] += 1
            }
        }
        self.counts = counts
        self.absences = absences
    }

    var gradedCount: Int { counts.values.reduce(0, +) }

    var average: Double? {
        guard gradedCount > 0 else { return nil }
        let sum = counts.reduce(0) { $0 + $1.key * $1.value }
        return Double(sum) / Double(gradedCount)
    }
}

enum DiaryAverageStyle {
    static func color(for average: Double) -> Color {
        color(forMark: Int(average.rounded()))
    }

    static func color(forMark value: Int) -> Color {
        switch value {
        case 5...: return .green
        case 4: return .blue
        case 3: return .orange
        default: return .red
        }
    }

    static func format(_ value: Double, digits: Int) -> String {
        value.formatted(
            .number
                .precision(.fractionLength(digits))
                .locale(Locale(identifier: "ru_RU"))
        )
    }

    static func gradeWord(for count: Int) -> String {
        let remainder100 = count % 100
        let remainder10 = count % 10
        if (11...14).contains(remainder100) { return "оценок" }
        if remainder10 == 1 { return "оценка" }
        if (2...4).contains(remainder10) { return "оценки" }
        return "оценок"
    }

    static func absenceWord(for count: Int) -> String {
        let remainder100 = count % 100
        let remainder10 = count % 10
        if (11...14).contains(remainder100) { return "пропусков" }
        if remainder10 == 1 { return "пропуск" }
        if (2...4).contains(remainder10) { return "пропуска" }
        return "пропусков"
    }
}

struct DiaryAverageCard: View {
    let summary: DiaryGradeSummary

    private static let marks = [5, 4, 3, 2]

    var body: some View {
        if let average = summary.average {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Средний балл")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(DiaryAverageStyle.format(average, digits: 2))
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .foregroundStyle(DiaryAverageStyle.color(for: average))
                            .contentTransition(.numericText(value: average))
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(summary.gradedCount) \(DiaryAverageStyle.gradeWord(for: summary.gradedCount))")
                        if summary.absences > 0 {
                            Text("\(summary.absences) \(DiaryAverageStyle.absenceWord(for: summary.absences))")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }

                DistributionBar(counts: summary.counts, total: summary.gradedCount)
                    .frame(height: 8)

                HStack(spacing: 0) {
                    ForEach(Self.marks, id: \.self) { mark in
                        legendItem(mark: mark, count: summary.counts[mark, default: 0])
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(.vertical, 6)
            .animation(.snappy, value: summary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Средний балл \(DiaryAverageStyle.format(average, digits: 2)), \(summary.gradedCount) \(DiaryAverageStyle.gradeWord(for: summary.gradedCount))")
        }
    }

    private func legendItem(mark: Int, count: Int) -> some View {
        let color = DiaryAverageStyle.color(forMark: mark)
        return HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text("\(mark)")
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(color)
            Text("× \(count)")
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .opacity(count == 0 ? 0.4 : 1)
    }
}

private struct DistributionBar: View {
    let counts: [Int: Int]
    let total: Int

    var body: some View {
        GeometryReader { proxy in
            let segments = [5, 4, 3, 2].filter { counts[$0, default: 0] > 0 }
            let spacing: CGFloat = 2
            let available = proxy.size.width - spacing * CGFloat(max(segments.count - 1, 0))
            HStack(spacing: spacing) {
                ForEach(segments, id: \.self) { mark in
                    Capsule()
                        .fill(DiaryAverageStyle.color(forMark: mark).gradient)
                        .frame(width: max(available * CGFloat(counts[mark, default: 0]) / CGFloat(max(total, 1)), 4))
                }
            }
        }
        .background(Capsule().fill(Color(.tertiarySystemFill)))
        .clipShape(Capsule())
    }
}

struct DiarySubjectAverageBadge: View {
    let average: Double

    var body: some View {
        let color = DiaryAverageStyle.color(for: average)
        Text(DiaryAverageStyle.format(average, digits: 1))
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
            .accessibilityLabel("Средний балл \(DiaryAverageStyle.format(average, digits: 1))")
    }
}
