import SwiftUI
import UIKit

struct TagFlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(maxWidth: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let arrangement = arrange(maxWidth: bounds.width, subviews: subviews)

        for (subview, frame) in zip(subviews, arrangement.frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrange(maxWidth: CGFloat, subviews: Subviews) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var rowStart = 0
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0

        func closeRow() {
            for index in rowStart..<frames.count {
                frames[index].origin.y = y + (rowHeight - frames[index].height) / 2
            }
            widest = max(widest, x - spacing)
        }

        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if size.width > maxWidth {
                size = subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
                size.width = min(size.width, maxWidth)
            }

            if x > 0, x + size.width > maxWidth {
                closeRow()
                y += rowHeight + lineSpacing
                x = 0
                rowHeight = 0
                rowStart = frames.count
            }

            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }

        guard !frames.isEmpty else { return ([], .zero) }
        closeRow()

        return (frames, CGSize(width: widest, height: y + rowHeight))
    }
}

struct TeacherTagChip: View {
    let title: String
    var category: TeacherTagCategory?
    var count: Int?
    var isSelected: Bool
    var isDisputed = false
    var isPendingReview = false

    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        HStack(spacing: 5) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(symbolStyle)
                    .contentTransition(.symbolEffect(.replace))
            }

            Text(title)
                .lineLimit(1)

            if let count, !isPendingReview {
                Text(count, format: .number)
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                    .contentTransition(.numericText(value: Double(count)))
            }
        }
        .font(.subheadline)
        .foregroundStyle(titleStyle)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background {
            Capsule(style: .continuous)
                .fill(isSelected ? AnyShapeStyle(Color.accentColor.opacity(0.15)) : AnyShapeStyle(Color(UIColor.tertiarySystemFill)))
        }
        .contentShape(Capsule(style: .continuous))
    }

    private var symbol: String? {
        if isPendingReview { return "clock" }
        if isDisputed, category != nil { return "hand.thumbsdown" }
        if let category { return isSelected ? "checkmark" : category.systemImage }
        return isSelected && differentiateWithoutColor ? "checkmark" : nil
    }

    private var symbolStyle: AnyShapeStyle {
        if isPendingReview || isDisputed { return AnyShapeStyle(.secondary) }
        if isSelected { return AnyShapeStyle(Color.accentColor) }
        return AnyShapeStyle(category?.tint ?? .secondary)
    }

    private var titleStyle: AnyShapeStyle {
        if isSelected { return AnyShapeStyle(Color.accentColor) }
        if isDisputed { return AnyShapeStyle(.secondary) }
        return AnyShapeStyle(.primary)
    }
}

struct TeacherTagAddChip: View {
    var title: String?

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "plus")
                .font(.caption.weight(.bold))

            if let title {
                Text(title)
            }
        }
        .font(.subheadline)
        .foregroundStyle(Color.accentColor)
        .padding(.horizontal, title == nil ? 10 : 12)
        .padding(.vertical, 7)
        .background {
            Capsule(style: .continuous)
                .fill(Color(UIColor.tertiarySystemFill))
        }
        .contentShape(Capsule(style: .continuous))
    }
}

struct TeacherTagChipButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

extension TeacherTagCategory {
    var tint: Color {
        switch self {
        case .attendance: .green
        case .assignments: .orange
        case .assessment: .purple
        case .classroom: .blue
        case .custom: .secondary
        }
    }
}

extension TeacherTagEntry {
    var accessibilityValue: String {
        if tag.isPendingReview {
            return "На проверке, видно только вам"
        }

        let agree = RussianPlural.counted(agreeCount, "человек согласен", "человека согласны", "человек согласны")
        let value: String
        switch myVote {
        case .agree: value = "\(agree), включая вас"
        case .disagree: value = "\(agree), вы отметили, что это не так"
        case nil: value = agree
        }
        return effectiveLens.map { "\(value), \($0.locative)" } ?? value
    }

    var votesSummary: String {
        var summary = RussianPlural.counted(agreeCount, "согласен", "согласны", "согласны")
        if disagreeCount > 0 { summary += " · \(disagreeCount) против" }
        return effectiveLens.map { "\(summary) \($0.locative)" } ?? summary
    }
}
