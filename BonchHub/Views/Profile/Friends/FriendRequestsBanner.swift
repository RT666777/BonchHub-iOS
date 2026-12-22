import SwiftUI

struct FriendRequestsBannerSection: View {
    @ObservedObject private var social = SocialStore.shared
    @Environment(\.openProfileDestination) private var openDestination

    var body: some View {
        if let me = social.me, me.incomingRequests > 0 {
            Section {
                Button {
                    openDestination(.friendRequests)
                } label: {
                    FriendRequestsBanner(count: me.incomingRequests, preview: social.requestPreview)
                }
                .buttonStyle(FriendRequestsBannerButtonStyle())
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .accessibilityHint("Открывает заявки в друзья")
            }
            .listSectionSpacing(.custom(12))
        }
    }
}

struct FriendRequestsBanner: View {
    let count: Int
    let preview: [SocialPerson]

    var body: some View {
        HStack(spacing: 12) {
            if !preview.isEmpty {
                AvatarStack(people: Array(preview.prefix(3)), size: 34, ringColor: Self.fill)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("\(count) \(FeedFormat.plural(count, "заявка", "заявки", "заявок")) в друзья")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText(value: Double(count)))
                if let names {
                    Text(names)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(Self.fill, in: RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        .animation(.smooth(duration: 0.3), value: count)
    }

    private var names: String? {
        let shown = preview.prefix(2).map(\.firstName)
        guard !shown.isEmpty else { return nil }
        let rest = count - shown.count
        let joined = shown.joined(separator: ", ")
        return rest > 0 ? "\(joined) и ещё \(rest)" : joined
    }

    static let cornerRadius: CGFloat = 26

    static let fill = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.12, green: 0.24, blue: 0.15, alpha: 1)
            : UIColor(red: 0.85, green: 0.95, blue: 0.87, alpha: 1)
    })
}

private struct FriendRequestsBannerButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.easeOut(duration: configuration.isPressed ? 0.05 : 0.2), value: configuration.isPressed)
    }
}

struct AvatarStack: View {
    let people: [SocialPerson]
    var size: CGFloat = 32
    var ringColor: Color = Color(.secondarySystemGroupedBackground)

    var body: some View {
        HStack(spacing: -size * 0.36) {
            ForEach(Array(people.enumerated()), id: \.element.id) { index, person in
                AvatarView(url: person.avatarUrl, name: person.name, size: size)
                    .overlay(Circle().stroke(ringColor, lineWidth: 2))
                    .zIndex(Double(people.count - index))
            }
        }
        .accessibilityHidden(true)
    }
}
