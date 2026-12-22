import SwiftUI

extension SuggestionStatus {
    var title: String {
        switch self {
        case .new: return "На рассмотрении"
        case .accepted: return "Принято"
        case .inProgress: return "В работе"
        case .done: return "Выполнено"
        case .rejected: return "Отклонено"
        case .deferred: return "Отложено"
        }
    }

    var barLabel: String {
        switch self {
        case .new: return "Новое"
        case .accepted: return "Принято"
        case .inProgress: return "В работе"
        case .done: return "Готово"
        case .rejected: return "Отклонено"
        case .deferred: return "Отложено"
        }
    }

    var actionTitle: String {
        switch self {
        case .new: return "Вернуть на рассмотрение"
        case .accepted: return "Принять"
        case .inProgress: return "Взять в работу"
        case .done: return "Отметить выполненным"
        case .rejected: return "Отклонить…"
        case .deferred: return "Отложить"
        }
    }

    var systemImage: String {
        switch self {
        case .new: return "sparkles"
        case .accepted: return "checkmark.circle"
        case .inProgress: return "hammer.fill"
        case .done: return "checkmark.seal.fill"
        case .rejected: return "xmark.circle.fill"
        case .deferred: return "pause.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .new: return .secondary
        case .accepted: return .blue
        case .inProgress: return .orange
        case .done: return .green
        case .rejected: return .red
        case .deferred: return Color(red: 0.82, green: 0.62, blue: 0.12)
        }
    }
}

struct SuggestionStatusBadge: View {
    let status: SuggestionStatus
    var size: Size = .regular

    enum Size { case small, regular }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: status.systemImage)
                .font(.system(size: size == .small ? 10 : 12, weight: .semibold))
            Text(status.title)
                .font(size == .small ? .caption2.weight(.semibold) : .caption.weight(.semibold))
        }
        .foregroundStyle(status.tint)
        .padding(.horizontal, size == .small ? 8 : 10)
        .padding(.vertical, size == .small ? 4 : 6)
        .background(
            Capsule().fill(status.tint.opacity(0.12))
        )
    }
}

struct SuggestionProgressBar: View {
    let suggestion: Suggestion

    private var status: SuggestionStatus { suggestion.kind ?? .new }
    private var reachedIndex: Int { suggestion.reachedPipelineIndex }
    private var pipeline: [SuggestionStatus] { SuggestionStatus.pipeline }

    private var trackTint: Color {
        switch status {
        case .rejected, .deferred: return status.tint
        case .done: return .green
        default: return .blue
        }
    }

    private var offRamp: SuggestionStatus? {
        (status == .rejected || status == .deferred) ? status : nil
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(pipeline.enumerated()), id: \.offset) { index, stage in
                node(index: index, stage: stage)
                if index < pipeline.count - 1 {
                    connector(after: index)
                }
            }

            if let offRamp {
                connector(after: reachedIndex, forced: true)
                offRampNode(offRamp)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: suggestion.status)
    }

    @ViewBuilder
    private func node(index: Int, stage: SuggestionStatus) -> some View {
        let reached = index <= reachedIndex
        let isCurrent = index == reachedIndex && offRamp == nil && status != .done

        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(reached ? trackTint : Color(.systemGray5))
                    .frame(width: 26, height: 26)

                if isCurrent {
                    Circle()
                        .stroke(trackTint.opacity(0.35), lineWidth: 4)
                        .frame(width: 34, height: 34)
                }

                Image(systemName: nodeIcon(index: index, reached: reached, isCurrent: isCurrent))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(reached ? Color.white : Color(.systemGray))
            }
            .frame(width: 34, height: 34)

            Text(stage.barLabel)
                .font(.system(size: 10, weight: reached ? .semibold : .regular))
                .foregroundStyle(reached ? Color.primary : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    private func nodeIcon(index: Int, reached: Bool, isCurrent: Bool) -> String {
        if status == .done { return "checkmark" }
        if index < reachedIndex { return "checkmark" }
        if isCurrent { return "ellipsis" }
        return "circle.fill"
    }

    @ViewBuilder
    private func offRampNode(_ offRamp: SuggestionStatus) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(offRamp.tint)
                    .frame(width: 26, height: 26)
                Image(systemName: offRamp == .rejected ? "xmark" : "pause.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 34, height: 34)

            Text(offRamp.barLabel)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(offRamp.tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    private func connector(after index: Int, forced: Bool = false) -> some View {
        let filled = forced || (index < reachedIndex)
        return Rectangle()
            .fill(filled ? trackTint : Color(.systemGray5))
            .frame(height: 3)
            .frame(maxWidth: .infinity)
            .offset(y: -10)
    }
}
