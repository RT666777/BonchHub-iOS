import SwiftUI

struct StatusEmojiBottomSheet: View {
    let emojiUrlString: String
    private let badge: UserBadge?
    private let heading: String?
    private let title: String
    private let descriptionText: String

    @Environment(\.dismiss) private var dismiss

    init(emojiUrlString: String, roleName: String?) {
        self.emojiUrlString = emojiUrlString
        self.badge = nil

        let trimmedRoleName = roleName?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let trimmedRoleName, !trimmedRoleName.isEmpty {
            self.heading = "Роль пользователя"
            self.title = trimmedRoleName
            self.descriptionText = "Этот значок — статус-роль пользователя в приложении. Роли выдаются администрацией и отображаются рядом с именем."
        } else {
            self.heading = nil
            self.title = "Статус-эмодзи"
            self.descriptionText = "Этот значок — персональный статус-эмодзи пользователя, который отображается рядом с его именем."
        }
    }

    init(badge: UserBadge) {
        self.emojiUrlString = emojiURL(for: badge.emoji_id)
        self.badge = badge
        self.heading = "Достижение"
        self.title = badge.title
        self.descriptionText = badge.description
    }

    init(detail: StatusDetail) {
        switch detail {
        case .emoji(let urlString, let roleName):
            self.init(emojiUrlString: urlString, roleName: roleName)
        case .badge(let badge):
            self.init(badge: badge)
        }
    }

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Group {
                if let badge {
                    BadgeImageView(badge: badge)
                } else {
                    StatusEmojiView(urlString: emojiUrlString)
                }
            }
            .frame(width: 96, height: 96)
            .shadow(color: .primary.opacity(0.08), radius: 16, x: 0, y: 8)

            VStack(spacing: 8) {
                if let heading {
                    Text(heading)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Text(title)
                    .font(.title3)
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)

                Text(descriptionText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 2)
            }
            .padding(.horizontal, 24)

            Spacer()
            
            Button {
                dismiss()
            } label: {
                Text("Ок")
                    .font(.body)
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.accentColor)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(UIScreen.currentDisplayCornerRadius)
    }
}
