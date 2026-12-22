import SwiftUI

struct TappableStatusEmoji: View {
    let emojiUrlString: String
    let roleName: String?
    var size: CGFloat = 20

    @Environment(\.statusDetailPresenter) private var presenter
    @State private var ownDetail: StatusDetail?

    private var detail: StatusDetail {
        .emoji(urlString: emojiUrlString, roleName: roleName)
    }

    var body: some View {
        if let presenter {
            button { presenter.present(detail) }
        } else {
            button { ownDetail = detail }
                .sheet(item: $ownDetail) { detail in
                    StatusEmojiBottomSheet(detail: detail)
                }
        }
    }

    private func button(action: @escaping () -> Void) -> some View {
        Button {
            HapticManager.shared.impact(.light)
            action()
        } label: {
            StatusEmojiView(urlString: emojiUrlString)
                .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(roleName.map { "Статус-роль: \($0)" } ?? "Статус-эмодзи")
        .accessibilityAddTraits(.isButton)
    }
}
