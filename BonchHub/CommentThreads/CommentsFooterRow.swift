import SwiftUI
import UIKit

struct CommentsFooterRow: View {
    let count: Int?
    let contentInset: CGFloat
    let action: () -> Void

    @Environment(\.displayScale) private var displayScale

    private static let minHeight: CGFloat = 44

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Color(UIColor.separator))
                .frame(height: 1 / displayScale)
                .accessibilityHidden(true)

            Button(action: action) {
                HStack(spacing: 10) {
                    Image(systemName: "bubble.left")
                        .accessibilityHidden(true)
                    Text(title)
                        .lineLimit(1)
                        .contentTransition(.numericText(value: Double(count ?? 0)))
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .font(.body)
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, contentInset)
                .frame(maxWidth: .infinity, minHeight: Self.minHeight, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(CommentsFooterButtonStyle())
            .animation(.snappy, value: count)
        }
    }

    private var title: String {
        switch count {
        case nil:
            return "Комментарии"
        case 0?:
            return "Оставить комментарий"
        case let count?:
            return CommentsCountPhrase.text(for: count)
        }
    }
}

private struct CommentsFooterButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.4 : 1)
            .animation(configuration.isPressed ? nil : .easeOut(duration: 0.2), value: configuration.isPressed)
    }
}
