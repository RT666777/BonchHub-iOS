import SwiftUI

struct TeacherAISummarySection: View {
    let teacher: TeacherProfile
    let isLoading: Bool
    let onWriteReview: (() -> Void)?

    private enum Content {
        case loading
        case summary(TeacherAISummary)
        case notEnoughReviews(have: Int)
        case hidden
    }

    private var content: Content {
        if let summary = teacher.aiSummary {
            return .summary(summary)
        }
        guard teacher.hasLoadedDetails else {
            return isLoading ? .loading : .hidden
        }
        if teacher.reviewCount < TeacherAISummary.minimumReviews {
            return .notEnoughReviews(have: teacher.reviewCount)
        }
        return .hidden
    }

    var body: some View {
        switch content {
        case .hidden:
            EmptyView()
        case .loading:
            section(title: "Коротко о преподавателе") { placeholder }
        case .summary(let summary):
            section(title: "Коротко о преподавателе") { summaryBody(summary) }
        case .notEnoughReviews(let have):
            section(title: "Конспекта пока нет", isMuted: true) { notEnoughBody(have: have) }
        }
    }

    private func section<Body: View>(
        title: String,
        isMuted: Bool = false,
        @ViewBuilder body: () -> Body
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: "sparkles")
                    .foregroundStyle(isMuted ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.purple))
            }
            .font(.headline)
            .foregroundStyle(isMuted ? .secondary : .primary)
            .padding(.horizontal, 4)

            body()
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Color(UIColor.secondarySystemGroupedBackground))
                )
        }
    }

    private func summaryBody(_ summary: TeacherAISummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(summary.text)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            Text(Self.sourceLine(for: summary))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func notEnoughBody(have: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Self.notEnoughText(have: have))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let onWriteReview {
                Button("Написать отзыв", action: onWriteReview)
                    .font(.subheadline.weight(.semibold))
            }
        }
    }

    private var placeholder: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Объясняет понятно и с примерами, на практиках строго отмечает. Лабораторные принимает только лично, сдавать лучше в срок.")
                .font(.subheadline)
            Text("По 30 отзывам · обновлено 1 ноября")
                .font(.footnote)
        }
        .redacted(reason: .placeholder)
        .accessibilityHidden(true)
    }

    static func sourceLine(for summary: TeacherAISummary, now: Date = Date()) -> String {
        var source = "По \(summary.reviewsCount) \(datives(summary.reviewsCount, one: "отзыву", many: "отзывам"))"
        if summary.tagsCount > 0 {
            source += " и \(summary.tagsCount) \(datives(summary.tagsCount, one: "тегу", many: "тегам"))"
        }
        guard let generatedAt = summary.generatedAt else { return source }
        return source + " · обновлено " + updatedText(generatedAt, now: now)
    }

    static func notEnoughText(have: Int) -> String {
        let need = TeacherAISummary.minimumReviews
        let base = "Он появится, когда наберётся \(need) отзывов."
        return have > 0 ? "\(base) Сейчас \(have)." : base
    }

    private static func datives(_ count: Int, one: String, many: String) -> String {
        count % 10 == 1 && count % 100 != 11 ? one : many
    }

    private static func updatedText(_ date: Date, now: Date) -> String {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = calendar.isDate(date, equalTo: now, toGranularity: .year) ? "d MMMM" : "d MMMM yyyy"
        return formatter.string(from: date)
    }
}
