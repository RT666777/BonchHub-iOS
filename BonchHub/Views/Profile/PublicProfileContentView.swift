import SwiftUI
import UIKit

enum PublicProfileDisplayMode {
    case regular
}

struct PublicProfileActions {
    var offersFollow = false
    var follow: SocialRelation? = nil
    var canFollow = false
    var isUpdatingFollow = false
    var onToggleFollow: () -> Void = {}

    var isCreatingChat: Bool
    var onStartDirectChat: () -> Void

    var isUserMuted: Bool
    var isUpdatingMuteStatus: Bool
    var onToggleMuteStatus: () -> Void

    var isUserBlocked: Bool
    var isUpdatingBlockStatus: Bool
    var onToggleBlockStatus: () -> Void

    var isDeletingChat: Bool

    fileprivate var isBusyWithChat: Bool {
        isCreatingChat || isDeletingChat
    }
}

struct PublicProfileContentView: View {
    let user: PublicUserResponse
    let mode: PublicProfileDisplayMode
    let actions: PublicProfileActions?
    let friendsBand: UniversityCardFriendsBand?

    @State private var showEmojiSheet = false
    @State private var toast: ToastMessage?
    @StateObject private var cardStage: ProfileCardStage
    @ObservedObject private var awardsStore = AwardsStore.shared
    @ObservedObject private var stickerArtwork = CardStickerArtwork.shared
    @StateObject private var wall: WallScreenModel
    @FocusState private var wallFocus: WallField?

    init(
        user: PublicUserResponse,
        mode: PublicProfileDisplayMode,
        actions: PublicProfileActions?,
        friendsBand: UniversityCardFriendsBand? = nil,
        cardHeader: ProfileCardHeader
    ) {
        self.user = user
        self.mode = mode
        self.actions = actions
        self.friendsBand = friendsBand
        _cardStage = StateObject(wrappedValue: ProfileCardStage(header: cardHeader))
        _wall = StateObject(wrappedValue: WallScreenModel(ownerUserID: user.userId))
    }

    var body: some View {
        ScrollViewReader { proxy in
            list
                .keepsWallFieldVisible(proxy, focus: $wallFocus)
        }
    }

    private var list: some View {
        List {
            headerSection

            informationSection

            AwardsProfileSection(subject: awardsSubject)

            WallSections(model: wall, showsHeader: true, focus: $wallFocus)
        }
        .listStyle(.insetGrouped)
        .winterListBackground(.backdrop)
        .listSectionSpacing(.custom(10))
        .contentMargins(.top, 0, for: .scrollContent)
        .wallKeyboardHandling($wallFocus)
        .loadsAwards(userId: user.userId)
        .toast($toast)
        .wallPresentations(wall)
        .onAppear { wall.feed.start() }
        .onReceive(cardStage.minimizedChanges) { _ in
            HapticManager.shared.impact(.light)
        }
    }

    private var awardsSubject: AwardsSubject {
        AwardsSubject(userId: user.userId, audience: .visitor)
    }

    private var headerSection: some View {
        Section {
            let stickers = stickerArtwork.cardStickers(from: awardsStore.awards(for: awardsSubject))
            ProfileCardSlot(
                stage: cardStage, identity: StudentCardID.numericId(from: user.userId),
                stickerPasses: stickers.finishPasses
            ) {
                UniversityCardView(
                    name: user.displayName,
                    role: StudentCardRole.resolve(user.roles?.first?.name),
                    group: user.nonEmptyStatus,
                    idNumber: StudentCardID.numericId(from: user.userId),
                    avatarURL: user.avatar_url,
                    statusEmojiURL: user.emojiUrl,
                    badges: user.badges ?? [],
                    badgesOwnerUserId: user.userId,
                    friendsBand: friendsBand,
                    onEmojiTap: { showEmojiSheet = true },
                    stickers: stickers,
                    presenceUserId: user.userId
                )
            }
            .listRowInsets(EdgeInsets(top: Self.headerRowTopInset, leading: 0, bottom: 8, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        } footer: {
            if let actions {
                actionsRow(actions)
            }
        }
        .sheet(isPresented: $showEmojiSheet) {
            if let emojiUrl = user.emojiUrl {
                StatusEmojiBottomSheet(
                    emojiUrlString: emojiUrl,
                    roleName: user.statusRoleName
                )
            }
        }
    }

    private func actionsRow(_ actions: PublicProfileActions) -> some View {
        GlassActionsRow(items: actionItems(actions))
            .padding(.top, 8)
            .padding(.bottom, 6)
    }

    private func actionItems(_ actions: PublicProfileActions) -> [GlassActionItem] {
        let followIsPrimary = actions.offersFollow && actions.follow.map { !$0.following } == true
        var items: [GlassActionItem] = []
        if actions.offersFollow {
            items.append(followItem(actions, isPrimary: followIsPrimary))
        }
        return items + [
            GlassActionItem(
                title: "Написать",
                systemImage: "message.fill",
                style: followIsPrimary ? .regular : .prominent,
                feedback: .tap,
                isBusy: actions.isBusyWithChat,
                action: actions.onStartDirectChat
            ),
            GlassActionItem(
                title: actions.isUserMuted ? "Без звука" : "Звук",
                systemImage: actions.isUserMuted ? "bell.slash.fill" : "bell.fill",
                symbolEffect: .bellSwing,
                feedback: .toggle,
                isBusy: actions.isUpdatingMuteStatus || actions.isBusyWithChat,
                action: actions.onToggleMuteStatus
            ),
            GlassActionItem(
                title: actions.isUserBlocked ? "Разрешить" : "Ограничить",
                systemImage: actions.isUserBlocked ? "hand.raised.slash.fill" : "hand.raised.fill",
                symbolEffect: .bounce,
                feedback: .toggle,
                isBusy: actions.isUpdatingBlockStatus || actions.isBusyWithChat,
                action: actions.onToggleBlockStatus
            )
        ]
    }

    private func followItem(_ actions: PublicProfileActions, isPrimary: Bool) -> GlassActionItem {
        let title: String
        let systemImage: String
        switch actions.follow?.status {
        case .none?, nil:
            (title, systemImage) = ("Подписаться", "person.fill.badge.plus")
        case .follower?:
            let isRequest = actions.follow?.hasIncomingRequest == true
            (title, systemImage) = (isRequest ? "Принять" : "В ответ", "person.fill.badge.plus")
        case .following?:
            (title, systemImage) = ("Подписаны", "person.fill.checkmark")
        case .friends?:
            (title, systemImage) = ("Друзья", "person.2.fill")
        }
        let isFollowing = actions.follow?.following ?? false
        return GlassActionItem(
            title: title,
            systemImage: systemImage,
            style: isPrimary ? .prominent : .regular,
            symbolEffect: .bounce,
            feedback: .toggle,
            isBusy: actions.isUpdatingFollow,
            isEnabled: actions.follow != nil && (actions.canFollow || isFollowing),
            action: actions.onToggleFollow
        )
    }

    @ViewBuilder
    private var informationSection: some View {
        let description = user.nonEmptyDescription
        let username = user.nonEmptyUsername
        let academic = user.academic?.entries ?? []

        if username != nil || !academic.isEmpty || description != nil {
            Section {
                if let username {
                    UsernameInfoRow(
                        username: username,
                        displayName: user.displayName,
                        avatarURL: user.avatar_url,
                        onCopied: { toast = $0 }
                    )
                    .profileInfoRowInsets()
                }

                if let description {
                    ProfileInfoRow(title: "О себе") {
                        MentionText(text: description)
                            .font(ProfileInfoMetrics.valueFont)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .profileInfoRowInsets()
                    .contextMenu {
                        copyButton(description, message: "Текст скопирован")
                    }
                }

                ForEach(academic) { entry in
                    AcademicInfoRow(entry: entry)
                        .profileInfoRowInsets()
                        .academicInfoContextMenu(entry, toast: $toast)
                }

            }
        }
    }

    private func copyButton(_ value: String, message: String) -> some View {
        Button {
            UIPasteboard.general.string = value
            HapticManager.shared.notification(.success)
            toast = ToastMessage(message)
        } label: {
            Label("Скопировать", systemImage: "doc.on.doc")
        }
    }

    private static let headerRowTopInset: CGFloat = 8
}

extension PublicUserResponse {
    var displayName: String {
        let name = "\(firstName) \(lastName)".trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Пользователь" : name
    }

    var nonEmptyDescription: String? {
        description?.nilIfBlank
    }

    var nonEmptyStatus: String? {
        status?.nilIfBlank
    }

    var nonEmptyUsername: String? {
        username?.nilIfBlank
    }

    var emojiUrl: String? {
        guard let emojiId = emoji_id?.nilIfBlank else { return nil }
        return emojiURL(for: emojiId)
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

#Preview("Public Profile") {
    NavigationStack {
        PublicProfileContentView(
            user: .previewPublicProfile,
            mode: .regular,
            actions: PublicProfileActions(
                offersFollow: true,
                follow: SocialRelation(following: false, followedBy: true),
                canFollow: true,
                isCreatingChat: false,
                onStartDirectChat: {},
                isUserMuted: false,
                isUpdatingMuteStatus: false,
                onToggleMuteStatus: {},
                isUserBlocked: false,
                isUpdatingBlockStatus: false,
                onToggleBlockStatus: {},
                isDeletingChat: false
            ),
            friendsBand: UniversityCardFriendsBand(friends: 48, followers: 270, onTap: {}),
            cardHeader: ProfileCardHeader()
        )
        .navigationBarTitleDisplayMode(.inline)
    }
}

private extension PublicUserResponse {
    static let previewPublicProfile = PublicUserResponse(
        userId: "preview-user-001",
        firstName: "Александр",
        lastName: "Иванов",
        username: "alexandr",
        description: "Студент СПбГУТ. Люблю iOS, аккуратные интерфейсы и когда кнопки наконец-то выглядят как надо.",
        status: "в сети",
        email: "alex.ivanov@example.com",
        avatar_url: nil,
        emoji_id: nil,
        roles: [
            UserRole(id: "ios", name: "iOS developer", emoji: "📱")
        ],
        academic: AcademicValues([
            .group: "ИКПИ-21",
            .course: "3",
            .faculty: "Инфокоммуникационных сетей и систем"
        ])
    )
}
