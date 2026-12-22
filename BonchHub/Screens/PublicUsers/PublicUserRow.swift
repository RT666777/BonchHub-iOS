import SwiftUI

struct PublicUserRow: View {
    let user: PublicUserResponse
    var searchQuery: String = ""

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(
                url: user.avatar_url,
                name: user.displayName,
                size: 48
            )
            .presenceDot(
                userId: user.userId,
                diameter: 14,
                ringColor: Color(.secondarySystemGroupedBackground)
            )

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 6) {
                    Text(user.displayName)
                        .font(.body)
                        .fontWeight(.medium)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if let emojiUrl = user.emojiUrl {
                        TappableStatusEmoji(
                            emojiUrlString: emojiUrl,
                            roleName: user.statusRoleName
                        )
                    }

                    UserBadgesRow(badges: user.badges, ownerUserId: user.userId)
                }

                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .listRowSeparatorStartsHere()

            Spacer(minLength: 0)
        }
    }

    private var subtitle: String? {
        if user.directorySearchMatch(searchQuery) == .username, let username = user.username {
            return Username.display(username)
        }
        return user.nonEmptyStatus
    }
}

struct PublicUsersPlaceholderRow: View {
    nonisolated enum Kind: Hashable {
        case loading
        case error(String)
        case emptySearch(String)
        case empty
    }

    let kind: Kind

    var body: some View {
        switch kind {
        case .loading:
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .padding(.vertical, 12)
        case let .error(message):
            ContentUnavailableView(
                "Не удалось загрузить пользователей",
                systemImage: "person.2.slash",
                description: Text(message)
            )
        case let .emptySearch(query):
            ContentUnavailableView.search(text: query)
        case .empty:
            ContentUnavailableView(
                "Пока нет публичных профилей",
                systemImage: "person.2"
            )
        }
    }
}
