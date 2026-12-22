import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct ProfileNavigationRow<Label: View>: View {
    let destination: ProfileDestination
    @ViewBuilder var label: () -> Label

    @Environment(\.profileNavigationHostReady) private var isNavigationHostReady
    @Environment(\.openProfileDestination) private var openDestination

    var body: some View {
        if isNavigationHostReady {
            NavigationLink(value: destination) {
                label()
            }
        } else {
            Button {
                openDestination(destination)
            } label: {
                HStack {
                    label()
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
        }
    }
}

private enum ProfileHeaderMetrics {
    static let rowTopInset: CGFloat = 8
}

struct ProfileHeaderSection<Footer: View>: View {
    let stage: ProfileCardStage
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        Section {
            ProfileCardSlot(stage: stage)
                .padding(.vertical, 4)
                .listRowInsets(EdgeInsets(top: ProfileHeaderMetrics.rowTopInset, leading: 0, bottom: 8, trailing: 0))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        } footer: {
            footer()
                .listRowInsets(EdgeInsets())
        }
        .listSectionSpacing(.custom(12))
    }
}

extension View {
    func ownProfileCard(viewModel: ProfileViewModel, stage: ProfileCardStage) -> some View {
        modifier(OwnProfileCard(viewModel: viewModel, stage: stage))
    }
}

private struct OwnProfileCard: ViewModifier {
    @ObservedObject var viewModel: ProfileViewModel
    let stage: ProfileCardStage
    @State private var showEmojiSheet = false
    @State private var isConfirmingAvatarDeletion = false
    @State private var avatarDeletionError: String?
    @ObservedObject private var social = SocialStore.shared
    @ObservedObject private var awardsStore = AwardsStore.shared
    @ObservedObject private var stickerArtwork = CardStickerArtwork.shared
    @Environment(\.openProfileDestination) private var openDestination

    private var cardRole: String {
        StudentCardRole.resolve(viewModel.roles.first?.name)
    }

    private var cardGroup: String? {
        let stored = UserDefaults.standard.string(forKey: "selectedGroupName")?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (stored?.isEmpty == false) ? stored : nil
    }

    func body(content: Content) -> some View {
        content
            .background(
                ProfileCardContent(stage: stage, identity: viewModel.studentCardID, stickerPasses: stickers.finishPasses) {
                    UniversityCardView(
                        name: viewModel.formattedName,
                        role: cardRole,
                        group: cardGroup,
                        idNumber: viewModel.studentCardID,
                        avatarURL: viewModel.avatarUrl,
                        isAvatarBusy: viewModel.isAvatarBusy,
                        statusEmojiURL: viewModel.statusEmoji,
                        badges: viewModel.badges,
                        badgesOwnerUserId: viewModel.lastUserId,
                        badgesIsSelf: true,
                        avatarSelection: $viewModel.selectedAvatarItem,
                        onAvatarDelete: { isConfirmingAvatarDeletion = true },
                        friendsBand: friendsBand,
                        onEmojiTap: { showEmojiSheet = true },
                        stickers: stickers,
                        presenceUserId: viewModel.lastUserId.isEmpty ? nil : viewModel.lastUserId
                    )
                }
            )
            .onChange(of: editorCard, initial: true) { _, card in
                CardStickerEditorContext.shared.ownCard = card
            }
            .confirmationDialog(
                "Удалить фото профиля?",
                isPresented: $isConfirmingAvatarDeletion,
                titleVisibility: .visible
            ) {
                Button("Удалить фото", role: .destructive) {
                    deleteAvatar()
                }
                Button("Отмена", role: .cancel) {}
            }
            .alert("Не удалось удалить фото", isPresented: Binding(
                get: { avatarDeletionError != nil },
                set: { if !$0 { avatarDeletionError = nil } }
            )) {
                Button("OK", role: .cancel) { avatarDeletionError = nil }
            } message: {
                Text(avatarDeletionError ?? "")
            }
            .onReceive(stage.minimizedChanges) { _ in
                HapticManager.shared.impact(.light)
            }
            .sheet(isPresented: $showEmojiSheet) {
                if let emoji = viewModel.statusEmoji {
                    StatusEmojiBottomSheet(
                        emojiUrlString: emoji,
                        roleName: viewModel.emojiRoleName
                    )
                }
            }
    }

    private var stickers: [UniversityCardSticker] {
        guard !viewModel.lastUserId.isEmpty else { return [] }
        return stickerArtwork.cardStickers(from: awardsStore.awards(for: AwardsSubject(userId: viewModel.lastUserId, audience: .owner)))
    }

    private var editorCard: CardStickerEditorContext.OwnCard? {
        guard !viewModel.lastUserId.isEmpty else { return nil }
        return CardStickerEditorContext.OwnCard(
            userId: viewModel.lastUserId,
            name: viewModel.formattedName,
            role: cardRole,
            group: cardGroup,
            idNumber: viewModel.studentCardID,
            avatarURL: viewModel.avatarUrl,
            statusEmojiURL: viewModel.statusEmoji,
            friends: social.me?.friends,
            followers: social.me?.followers
        )
    }

    private var friendsBand: UniversityCardFriendsBand? {
        guard let me = social.me else { return nil }
        let openDestination = openDestination
        return UniversityCardFriendsBand(
            friends: me.friends,
            followers: me.followers,
            unseenRequests: me.unseenRequests,
            isOwn: true,
            onTap: {
                openDestination(me.unseenRequests > 0 ? .friendRequests : .friends)
            }
        )
    }

    private func deleteAvatar() {
        Task {
            do {
                try await viewModel.deleteAvatar()
            } catch where !error.isCancellation {
                avatarDeletionError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            } catch {}
        }
    }
}

struct UniversitySection: View {
    @ObservedObject var viewModel: ProfileViewModel
    
    var body: some View {
        Section {
            Button {
                viewModel.handleUniversityAction()
            } label: {
                HStack(spacing: 12) {
                    TGIconBox(icon: "building.columns.fill", color: .blue)
                    
                    if viewModel.isUniversityAccountLinked {
                        Text(viewModel.isDemoMode ? "Демо-режим активен" : "Аккаунт привязан")
                            .foregroundStyle(viewModel.isDemoMode ? .orange : (viewModel.isSutSessionValid ? .green : .red))
                        Spacer()
                        Image(systemName: viewModel.isDemoMode ? "sparkles.rectangle.stack.fill" : (viewModel.isSutSessionValid ? "checkmark.circle.fill" : "exclamationmark.circle.fill"))
                            .foregroundStyle(viewModel.isDemoMode ? .orange : (viewModel.isSutSessionValid ? .green : .red))
                    } else {
                        Text("Привязать аккаунт")
                            .foregroundStyle(.primary)
                    }
                }
            }
            .deepLinkHighlightedRow(.universityAccount)
        } header: {
            Text("Личный кабинет")
        }
    }
}

struct SettingsHubSection: View {
    @ObservedObject var viewModel: ProfileViewModel
    
    var body: some View {
        Section {
            ProfileNavigationRow(destination: .notifications) {
                TGRow(icon: "bell.badge.fill", color: .red, title: "Настройки уведомлений")
            }

            ProfileNavigationRow(destination: .calendarSync) {
                CalendarSyncHubRow()
            }
            
            ProfileNavigationRow(destination: .privacy) {
                TGRow(icon: "hand.raised.fill", color: .gray, title: "Приватность")
            }
            
            ProfileNavigationRow(destination: .appSettings) {
                TGRow(icon: "gearshape.fill", color: .orange, title: "Приложение")
            }
        } header: {
            Text("Настройки")
        }
    }
}

struct SuggestionsSection: View {
    @ObservedObject var viewModel: ProfileViewModel
    @ObservedObject private var suggestionsStore = MySuggestionsStore.shared

    var body: some View {
        Section {
            Button {
                viewModel.isSuggestionSheetPresented = true
            } label: {
                TGRow(icon: "info.bubble", color: .accentColor, title: "Предложить улучшение")
            }
            .deepLinkHighlightedRow(.suggestImprovement)

            if suggestionsStore.hasSuggestions {
                ProfileNavigationRow(destination: .mySuggestions) {
                    TGRow(icon: "list.bullet.rectangle.portrait", color: .indigo, title: "Мои предложения")
                }
            }

            ProfileNavigationRow(destination: .roadmap) {
                TGRow(icon: "point.topleft.down.to.point.bottomright.curvepath", color: .teal, title: "Дорожная карта")
            }
        }
        .task { await suggestionsStore.revalidateIfNeeded() }
    }
}

struct PrivacySettingsView: View {
    @ObservedObject var viewModel: ProfileViewModel

    @State private var usernameToRelease: String?
    @State private var visibilityError: String?

    var body: some View {
        Form {
            Section {
                TGToggleRow(
                    icon: "lock.fill",
                    color: .gray,
                    title: "Публичный профиль",
                    isOn: Binding(
                        get: { viewModel.isPublicProfile },
                        set: { requestPublicProfile($0) }
                    )
                )
                .disabled(viewModel.isUpdatingPublicProfile)
                .deepLinkHighlightedRow(.publicProfile)
                .confirmationDialog(
                    "Скрыть профиль?",
                    isPresented: Binding(
                        get: { usernameToRelease != nil },
                        set: { if !$0 { usernameToRelease = nil } }
                    ),
                    titleVisibility: .visible,
                    presenting: usernameToRelease
                ) { username in
                    Button("Скрыть и удалить \(Username.display(username))", role: .destructive) {
                        setPublicProfile(false)
                    }
                    Button("Отмена", role: .cancel) {}
                } message: { username in
                    Text("Имя пользователя есть только у публичного профиля. Ссылка на \(Username.display(username)) перестанет работать, а имя сможет занять другой.")
                }
            } footer: {
                Text("Публичный профиль можно найти в поиске, и только у него может быть имя пользователя. Закрытый профиль видят ваши друзья, те, кому вы отправили заявку, и те, с кем у вас есть переписка. Чаты работают как обычно.")
            }

            Section {
                AcademicInfoPrivacyRow(viewModel: viewModel)
            } footer: {
                Text("Группа, курс и факультет из личного кабинета. Выберите, что из них видно в профиле.")
            }

            WallSettingsSection()

            GroupInvitePrivacySection()

            Section {
                TGToggleRow(
                    icon: "list.number",
                    color: .blue,
                    title: "Показывать в лидерборде",
                    isOn: $viewModel.isShowInLeaderboardsEnabled
                )
                .deepLinkHighlightedRow(.privacyLeaderboard)
            } footer: {
                Text("Если выключено, вы не будете отображаться в публичных рейтингах (например, в топе по прогулам).")
            }

            Section {
                TGToggleRow(
                    icon: "dot.radiowaves.left.and.right",
                    color: .green,
                    title: "Показывать статус в сети",
                    isOn: $viewModel.isShowOnlineStatusEnabled
                )
                .deepLinkHighlightedRow(.privacyOnlineStatus)
            } footer: {
                Text("Если выключено, другие не увидят, что вы в сети или когда вы были в сети в последний раз.")
            }
        }
        .winterListBackground()
        .revealsDeepLinkRows()
        .navigationTitle("Приватность")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Не удалось изменить видимость профиля", isPresented: Binding(
            get: { visibilityError != nil },
            set: { if !$0 { visibilityError = nil } }
        )) {
            Button("OK") { visibilityError = nil }
        } message: {
            Text(visibilityError ?? "")
        }
    }

    private func requestPublicProfile(_ isPublic: Bool) {
        if !isPublic, let username = viewModel.username {
            usernameToRelease = username
            return
        }
        setPublicProfile(isPublic)
    }

    private func setPublicProfile(_ isPublic: Bool) {
        Task {
            do {
                try await viewModel.setPublicProfile(isPublic)
            } catch where !error.isCancellation {
                HapticManager.shared.notification(.error)
                visibilityError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            } catch {}
        }
    }
}

struct AppSettingsView: View {
    @ObservedObject var viewModel: ProfileViewModel
    @AppStorage(ScheduleFreeDaySkipping.storageKey) private var skipsFreeDays = false
    @AppStorage(SnowSettings.storageKey) private var isSnowEnabled = true
    
    var body: some View {
        Form {
            Section {
                TGToggleRow(
                    icon: "iphone.gen3",
                    color: .indigo,
                    title: "Вибрация",
                    isOn: $viewModel.isHapticsEnabled
                )
                .deepLinkHighlightedRow(.appHaptics)
                
                TGToggleRow(
                    icon: "sparkles",
                    color: .purple,
                    title: "Анимации",
                    isOn: $viewModel.isAnimationsEnabled
                )
                .deepLinkHighlightedRow(.appAnimations)

                if SnowSettings.isAvailable {
                    TGToggleRow(
                        icon: "snowflake",
                        color: .cyan,
                        title: "Снег",
                        isOn: $isSnowEnabled
                    )
                }

                NavigationLink(destination: AppIconSelectionView(viewModel: viewModel)) {
                    HStack {
                        TGIconBox(icon: "square.dashed.inset.filled", color: .pink)
                        Text("Иконка приложения")
                        Spacer()
                        if let uiImage = UIImage(named: viewModel.currentAppIcon.previewImageName) {
                            Image(uiImage: uiImage)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 26, height: 26)
                                .cornerRadius(6)
                        }
                    }
                }
                .deepLinkHighlightedRow(.appIcon)
            }

            if viewModel.isUniversityAccountLinked && !viewModel.isDemoMode {
                LKDirectAccessSection()
            }

            Section {
                TGToggleRow(
                    icon: "forward.fill",
                    color: .orange,
                    title: "Пропускать выходные",
                    isOn: $skipsFreeDays
                )
                .deepLinkHighlightedRow(.appSkipWeekends)
            } header: {
                Text("Расписание")
            } footer: {
                Text("Листая расписание по дням, пропускать дни без пар — в том числе те, где все пары скрыты. Открыть такой день можно кнопкой в ленте дней.")
            }
            
            Section {
                NavigationLink(destination: TermsOfUseView()) {
                    TGRow(icon: "doc.text.fill", color: .blue, title: "Условия использования")
                }
                .deepLinkHighlightedRow(.appTerms)

                NavigationLink(destination: AboutAppView()) {
                    TGRow(icon: "info.circle", color: .accentColor, title: "О приложении")
                }
                .deepLinkHighlightedRow(.appAbout)
            }
        }
        .winterListBackground()
        .revealsDeepLinkRows()
        .navigationTitle("Приложение")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AppIconSelectionView: View {
    @ObservedObject var viewModel: ProfileViewModel
    private let columns = [GridItem(.adaptive(minimum: 80, maximum: 120), spacing: 20)]
    
    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 24) {
                ForEach(AppIcon.allCases) { icon in
                    VStack(spacing: 8) {
                        ZStack(alignment: .bottomTrailing) {
                            Image(uiImage: UIImage(named: icon.previewImageName) ?? UIImage())
                                .resizable()
                                .scaledToFit()
                                .frame(width: 80, height: 80)
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .shadow(color: .black.opacity(0.1), radius: 4, x: 0, y: 2)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .stroke(viewModel.currentAppIcon == icon ? Color.blue : Color.clear, lineWidth: 3)
                                )
                            
                            if viewModel.currentAppIcon == icon {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.white, .blue)
                                    .font(.system(size: 22))
                                    .offset(x: 6, y: 6)
                            }
                        }
                        .onTapGesture {
                            viewModel.updateAppIcon(icon)
                        }
                        
                        Text(icon == .primary ? "Default" : icon.rawValue)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding()
        }
        .navigationTitle("Выберите иконку")
        .winterBackground()
    }
}

struct DestructiveSection: View {
    @ObservedObject var viewModel: ProfileViewModel
    
    var body: some View {
        Section {
            Button(action: viewModel.logOut) {
                Text("Выйти")
                .foregroundStyle(.red)
            }
            .deepLinkHighlightedRow(.accountSignOut)
            
            Button(role: .destructive) {
                viewModel.showDeleteConfirmation = true
            } label: {
                HStack {
                    if viewModel.isDeleting {
                        ProgressView().padding(.trailing, 5)
                    }
                    Text("Удалить аккаунт")
                }
            }
            .disabled(viewModel.isDeleting)
            .deepLinkHighlightedRow(.accountDelete)
        } header: {
            Text("Настройки аккаунта")
        } footer: {
            Text("Это действие необратимо удалит все ваши данные с сервера.")
        }
    }
}
