import SwiftUI
import UIKit

struct FeedOpenAction {
    private let handler: (MenuRoute) -> Void

    init(_ handler: @escaping (MenuRoute) -> Void) {
        self.handler = handler
    }

    func callAsFunction(_ route: MenuRoute) {
        handler(route)
    }
}

private struct FeedOpenActionKey: EnvironmentKey {
    static let defaultValue = FeedOpenAction { _ in }
}

extension EnvironmentValues {
    var openFeedRoute: FeedOpenAction {
        get { self[FeedOpenActionKey.self] }
        set { self[FeedOpenActionKey.self] = newValue }
    }
}

struct FeedThreadLine: View {
    var body: some View {
        Capsule()
            .fill(Color(UIColor.separator))
            .frame(width: 2)
            .frame(maxHeight: .infinity)
            .accessibilityHidden(true)
    }
}

enum FeedMetrics {
    static let rowInset: CGFloat = 16
    static let avatarSize: CGFloat = 40
    static let replyAvatarSize: CGFloat = 36
    static let columnSpacing: CGFloat = 12
    static let textLeading = rowInset + avatarSize + columnSpacing
}

struct FeedAuthorAvatar: View {
    let author: FeedAuthor
    let size: CGFloat

    @Environment(\.openFeedRoute) private var open

    var body: some View {
        let avatar = AvatarView(url: author.avatarURL, name: author.name, size: size)
        if let profile = author.profile {
            Button {
                open(.publicProfile(profile))
            } label: {
                avatar
            }
            .buttonStyle(.feedPress)
            .accessibilityLabel("Профиль: \(author.name)")
        } else {
            avatar
                .accessibilityHidden(true)
        }
    }
}

struct FeedAuthorLine: View {
    let author: FeedAuthor
    let date: Date
    var isPostAuthor = false
    var opensProfile = true

    @Environment(\.openFeedRoute) private var open

    var body: some View {
        PostAuthorLine(
            name: author.name,
            date: date,
            isOfficial: author.isOfficial,
            onOpenName: opensProfile ? author.profile.map { profile in { open(.publicProfile(profile)) } } : nil
        ) {
            if isPostAuthor {
                Text("автор")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.tint)
            } else if let group = author.group {
                Text(group)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .layoutPriority(-1)
            }
        }
    }
}

struct PostAuthorLine<Detail: View>: View {
    let name: String
    let date: Date
    var isOfficial = false
    var isPinned = false
    var isEdited = false
    var onOpenName: (() -> Void)?
    @ViewBuilder var detail: () -> Detail

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            nameButton
            if isOfficial {
                Image(systemName: "checkmark.seal.fill")
                    .font(.footnote)
                    .foregroundStyle(.tint)
                    .accessibilityLabel("Официальный аккаунт")
            }
            detail()
            Spacer(minLength: 8)
            if isPinned {
                Image(systemName: "pin.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Закреплённая запись")
            }
            Text(isEdited ? "\(FeedFormat.relative(date)) · изм." : FeedFormat.relative(date))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .accessibilityLabel(isEdited ? "\(WallDateLabel.text(for: date)), изменено" : WallDateLabel.text(for: date))
        }
        .font(.subheadline)
    }

    @ViewBuilder
    private var nameButton: some View {
        let name = Text(name)
            .fontWeight(.semibold)
            .foregroundStyle(.primary)
            .lineLimit(1)
        if let onOpenName {
            Button(action: onOpenName) {
                name
            }
            .buttonStyle(.feedPress(scale: 0.95))
        } else {
            name
        }
    }
}

extension PostAuthorLine where Detail == EmptyView {
    init(
        name: String,
        date: Date,
        isOfficial: Bool = false,
        isPinned: Bool = false,
        isEdited: Bool = false,
        onOpenName: (() -> Void)? = nil
    ) {
        self.init(
            name: name,
            date: date,
            isOfficial: isOfficial,
            isPinned: isPinned,
            isEdited: isEdited,
            onOpenName: onOpenName,
            detail: { EmptyView() }
        )
    }
}

struct FeedPostActions: View {
    let post: FeedPost
    let reactionsBar: ReactionsBarHandle
    let onToggleReaction: (String) -> Void
    let onAddReaction: () -> Void
    let onReply: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: ChatReactionLayout.itemSpacing) {
            ReactionsBar(
                reactions: post.reactions,
                isInteractive: true,
                showsAddButton: post.reactions.isEmpty,
                handle: reactionsBar,
                onToggle: onToggleReaction,
                onAddReaction: onAddReaction
            )
            .frame(maxWidth: .infinity, alignment: .leading)

            if post.acceptsReplies || post.replyCount > 0 {
                Button(action: onReply) {
                    HStack(spacing: 5) {
                        Image(systemName: "bubble.right")
                        if post.replyCount > 0 {
                            Text(FeedFormat.count(post.replyCount))
                                .monospacedDigit()
                                .contentTransition(.numericText(value: Double(post.replyCount)))
                        }
                    }
                }
                .accessibilityLabel(post.replyCount > 0 ? FeedFormat.replies(post.replyCount) : "Ответить")
                .animation(.snappy, value: post.replyCount)
            }

            ShareLink(item: post.body) {
                Image(systemName: "square.and.arrow.up")
            }
            .accessibilityLabel("Поделиться")
        }
        .buttonStyle(FeedActionPillStyle())
    }
}

struct FeedActionPillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(minWidth: Self.height + 8, minHeight: Self.height)
            .background(Color(UIColor.tertiarySystemFill), in: Capsule())
            .contentShape(Capsule())
            .cardMenuPassThrough()
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.12) : .smooth(duration: 0.25), value: configuration.isPressed)
    }

    private static let height = AddReactionButton.size.height
}

struct FeedPressStyle: ButtonStyle {
    var scale: CGFloat = 0.92

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .cardMenuPassThrough()
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.12) : .smooth(duration: 0.25), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == FeedPressStyle {
    static var feedPress: FeedPressStyle { FeedPressStyle() }
    static func feedPress(scale: CGFloat) -> FeedPressStyle { FeedPressStyle(scale: scale) }
}

struct FeedFollowButton: View {
    let isFollowing: Bool
    let action: () -> Void

    var body: some View {
        Button {
            withAnimation(.snappy(duration: 0.3)) { action() }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isFollowing ? "checkmark" : "plus")
                    .font(.caption2.weight(.bold))
                    .contentTransition(.symbolEffect(.replace))
                Text(isFollowing ? "Вы подписаны" : "Подписаться")
                    .contentTransition(.interpolate)
            }
            .font(.footnote.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
        }
        .buttonStyle(FeedFollowButtonStyle(isFollowing: isFollowing))
        .sensoryFeedback(.selection, trigger: isFollowing)
        .accessibilityLabel(isFollowing ? "Вы подписаны" : "Подписаться")
        .accessibilityHint(isFollowing ? "Отписаться" : "")
    }
}

private struct FeedFollowButtonStyle: ButtonStyle {
    let isFollowing: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isFollowing ? AnyShapeStyle(.secondary) : AnyShapeStyle(.white))
            .padding(.horizontal, 10)
            .frame(minHeight: 26)
            .background {
                Capsule()
                    .fill(isFollowing ? AnyShapeStyle(Color(UIColor.tertiarySystemFill)) : AnyShapeStyle(.tint))
            }
            .contentShape(Capsule())
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .cardMenuPassThrough()
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.12) : .smooth(duration: 0.25), value: configuration.isPressed)
    }
}

struct FeedPollView: View {
    let poll: FeedPoll
    let onVote: (Int) -> Void
    let onRetract: () -> Void

    private static let rowHeight: CGFloat = 44
    private static let rowShape = RoundedRectangle(cornerRadius: 10, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            ForEach(poll.options) { option in
                row(option)
            }
            footer
        }
        .padding(10)
        .background(Color(UIColor.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .sensoryFeedback(.selection, trigger: poll.votedOptionID)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "chart.bar.fill")
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Опрос")
                .fontWeight(.semibold)
            Spacer(minLength: 8)
            Text(poll.deadline())
                .foregroundStyle(.secondary)
        }
        .font(.footnote)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }

    private func row(_ option: FeedPoll.Option) -> some View {
        let isMine = poll.votedOptionID == option.id
        let showsResults = poll.hasVoted || poll.isClosed()
        let share = showsResults ? poll.share(of: option) : 0
        return Button {
            withAnimation(.smooth) { onVote(option.id) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isMine ? "checkmark.circle.fill" : "circle")
                    .font(.body)
                    .foregroundStyle(isMine ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    .opacity(showsResults && !isMine ? 0 : 1)
                    .accessibilityHidden(true)
                Text(option.title)
                    .font(.subheadline.weight(isMine || isLeader(option) ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if showsResults {
                    Text(share, format: .percent.precision(.fractionLength(0)))
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(isMine ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: Self.rowHeight)
            .background(alignment: .leading) {
                Rectangle()
                    .fill(isMine ? Color.accentColor.opacity(0.2) : Color(UIColor.systemFill))
                    .scaleEffect(x: share, anchor: .leading)
            }
            .background(Color(UIColor.systemBackground))
            .clipShape(Self.rowShape)
            .contentShape(Self.rowShape)
        }
        .buttonStyle(.feedPress(scale: 0.98))
        .allowsHitTesting(!poll.hasVoted && !poll.isClosed())
        .accessibilityLabel(option.title)
        .accessibilityValue(showsResults ? share.formatted(.percent.precision(.fractionLength(0))) : "")
        .accessibilityAddTraits(isMine ? .isSelected : [])
    }

    private func isLeader(_ option: FeedPoll.Option) -> Bool {
        (poll.hasVoted || poll.isClosed()) && option.votes == poll.options.map(\.votes).max() && option.votes > 0
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(footerText)
                .contentTransition(.numericText(value: Double(poll.totalVotes)))
            Spacer(minLength: 8)
            if poll.hasVoted && !poll.isClosed() {
                Button("Отменить голос") {
                    withAnimation(.smooth) { onRetract() }
                }
                .buttonStyle(.feedPress)
                .fontWeight(.medium)
                .foregroundStyle(.tint)
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
        .frame(minHeight: 28)
    }

    private var footerText: String {
        let total = poll.totalVotes
        let votes = "\(total) \(FeedFormat.plural(total, "голос", "голоса", "голосов"))"
        return poll.hasVoted ? votes : "Один вариант · \(votes)"
    }
}

struct FeedLessonCard: View {
    let lesson: FeedLessonRef
    var onRemove: (() -> Void)?

    @Environment(\.openDeepLink) private var openDeepLink

    var body: some View {
        if let onRemove {
            content(accessory: AnyView(
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Открепить пару")
            ))
        } else {
            Button {
                openDeepLink(DeepLink(destination: .tabRoot(.schedule)))
            } label: {
                content(accessory: AnyView(
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                ))
            }
            .buttonStyle(.feedPress(scale: 0.97))
            .accessibilityHint("Открывает расписание")
        }
    }

    private func content(accessory: AnyView) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "calendar")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(lesson.subject)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(lesson.details)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            accessory
        }
        .padding(10)
        .background(Color(UIColor.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
