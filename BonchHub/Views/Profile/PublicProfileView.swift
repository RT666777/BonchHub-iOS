import SwiftUI

struct PublicProfileView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var userMessagingStore: UserMessagingStore
    @StateObject private var viewModel: PublicProfileViewModel
    @State private var cardHeader = ProfileCardHeader(animation: .snappy(duration: 0.24))
    @State private var isCreatingChat = false
    @State private var isDeletingChat = false
    @State private var isUpdatingBlockStatus = false
    @State private var isUpdatingMuteStatus = false
    @State private var optimisticBlockStatus: Bool?
    @State private var optimisticMuteStatus: Bool?
    @State private var social: SocialProfileSummary?
    @State private var isUpdatingFollow = false
    @State private var listsRequest: PeopleListsRequest?
    @State private var isConfirmingChatDeletion = false
    @State private var actionErrorMessage: String?
    @State private var didPresentUnavailableAlert = false
    @State private var activeReportContext: ReportContext?
    @State private var reportSuccessMessage = "Спасибо, профиль будет проверен модерацией."
    @State private var showReportSuccess = false
    @State private var appearedAt = Date()
    @AppStorage("lastUserId") private var currentUserId = ""
    private let userId: String
    private let onOpenChat: ((UserMessagingRoute) -> Void)?
    private let onUnavailableProfile: (() -> Void)?
    private let onOpenUserProfile: ((String) -> Void)?
    
    init(
        userId: String,
        initialProfile: PublicUserResponse? = nil,
        accessContext: PublicProfileAccessContext = .publicLookup,
        onOpenChat: ((UserMessagingRoute) -> Void)? = nil,
        onOpenUserProfile: ((String) -> Void)? = nil,
        onUnavailableProfile: (() -> Void)? = nil
    ) {
        _viewModel = StateObject(
            wrappedValue: PublicProfileViewModel(
                userId: userId,
                initialProfile: initialProfile,
                accessContext: accessContext
            )
        )
        self.userId = userId
        self.onOpenChat = onOpenChat
        self.onOpenUserProfile = onOpenUserProfile
        self.onUnavailableProfile = onUnavailableProfile
    }
    
    var body: some View {
        content
            .modifier(PeopleListsSheetPresenter(
                request: $listsRequest,
                userId: userId,
                name: viewModel.state.loadedUser?.displayName ?? "",
                counts: social?.counts
            ))
            .navigationBarTitleDisplayMode(.inline)
            .modifier(ProfileCardBarBackground(header: cardHeader))
            .toolbar { toolbarContent }
            .opensUserProfiles(of: userId, onOpenUserProfile)
            .task {
                await viewModel.loadProfile()
            }
            .task {
                await loadSocial()
            }
            .onReceive(SocialStore.shared.changes) { _ in
                guard userId != currentUserId else { return }
                Task { await loadSocial() }
            }
            .onAppear {
                appearedAt = Date()
            }
            .onReceive(viewModel.$state) { state in
                guard case .unavailable = state else { return }
                closeAndShowUnavailableProfileAlert()
            }
            .alert("Ошибка", isPresented: actionErrorPresented) {
                Button("OK", role: .cancel) {
                    actionErrorMessage = nil
                }
            } message: {
                Text(actionErrorMessage ?? "Попробуйте позже.")
            }
            .sheet(item: $activeReportContext) { context in
                ReportSheet(context: context) { _ in
                    reportSuccessMessage = context.successMessage
                    showReportSuccess = true
                }
            }
            .alert("Жалоба отправлена", isPresented: $showReportSuccess) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(reportSuccessMessage)
            }
    }

    @ViewBuilder
    private var content: some View {
        Group {
            switch viewModel.state {
            case .idle, .loading:
                ProgressView()
                
            case .success(let user):
                profileContent(user)

            case .unavailable:
                ProgressView()
                
            case .error(let message):
                errorView(message)
            }
        }
    }
    
    @ViewBuilder
    private func profileContent(_ user: PublicUserResponse) -> some View {
        PublicProfileContentView(
            user: user,
            mode: .regular,
            actions: actions(for: user),
            friendsBand: friendsBand,
            cardHeader: cardHeader
        )
    }

    private var friendsBand: UniversityCardFriendsBand? {
        guard let counts = social?.counts, counts.friends + counts.followers > 0 else { return nil }
        return UniversityCardFriendsBand(
            friends: counts.friends,
            followers: counts.followers,
            onTap: {
                listsRequest = PeopleListsRequest(kind: counts.friends > 0 ? .friends : .followers)
            }
        )
    }

    private func actions(for user: PublicUserResponse) -> PublicProfileActions? {
        guard isOtherUser(user) else { return nil }

        return PublicProfileActions(
            offersFollow: true,
            follow: social?.relation,
            canFollow: social?.canFollow ?? false,
            isUpdatingFollow: isUpdatingFollow,
            onToggleFollow: {
                Task { await toggleFollow(for: user) }
            },
            isCreatingChat: isCreatingChat,
            onStartDirectChat: {
                Task { await createDirectChat(with: user) }
            },
            isUserMuted: displayedMuteStatus(for: user),
            isUpdatingMuteStatus: isUpdatingMuteStatus,
            onToggleMuteStatus: {
                Task { await toggleMuteStatus(for: user) }
            },
            isUserBlocked: displayedBlockStatus(for: user),
            isUpdatingBlockStatus: isUpdatingBlockStatus,
            onToggleBlockStatus: {
                Task { await toggleBlockStatus(for: user) }
            },
            isDeletingChat: isDeletingChat
        )
    }
    
    @ViewBuilder
    private func errorView(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundStyle(.red)
            Text(message)
                .foregroundStyle(.secondary)
            Button("Повторить") {
                Task { await viewModel.loadProfile() }
            }
            .buttonStyle(.bordered)
        }
    }
    
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if case .success(let user) = viewModel.state {
            ToolbarItem(placement: .principal) {
                ProfileCardBarTitle(title: user.displayName, header: cardHeader)
            }

            if isOtherUser(user) {
                ToolbarItem(placement: .topBarTrailing) {
                    moreMenu(for: user)
                }
            }
        }
    }

    private func moreMenu(for user: PublicUserResponse) -> some View {
        Menu {
            if social?.relation.hasIncomingRequest == true {
                Button {
                    Task { await dismissRequest(for: user) }
                } label: {
                    Label("Оставить в подписчиках", systemImage: "person.crop.circle.badge.clock")
                }
                .disabled(isUpdatingFollow)
            }

            Button {
                activeReportContext = makeProfileReportContext(for: user)
            } label: {
                Label("Пожаловаться", systemImage: "exclamationmark.bubble")
            }

            if userMessagingStore.hasDirectChat(with: user.userId) {
                Button(role: .destructive) {
                    isConfirmingChatDeletion = true
                } label: {
                    Label("Удалить чат", systemImage: "trash")
                }
                .disabled(isCreatingChat || isDeletingChat)
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("Ещё")
        .confirmationDialog(
            "Удалить чат для обоих участников?",
            isPresented: $isConfirmingChatDeletion,
            titleVisibility: .visible
        ) {
            Button("Удалить чат", role: .destructive) {
                Task { await deleteChat(with: user) }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("История исчезнет у вас и у собеседника. Чат снова появится, если кто-то напишет новое сообщение.")
        }
    }

    private func isOtherUser(_ user: PublicUserResponse) -> Bool {
        let profileUserId = user.userId.trimmingCharacters(in: .whitespacesAndNewlines)
        return !profileUserId.isEmpty && profileUserId != currentUserId
    }

    private func makeProfileReportContext(for user: PublicUserResponse) -> ReportContext {
        ReportContext(
            subject: "Жалоба на профиль пользователя",
            locationType: "profile",
            locationId: user.userId,
            metadata: [
                "profile_user_id": .string(user.userId),
                "display_name": .string(user.displayName),
                "first_name": .string(user.firstName),
                "last_name": .string(user.lastName),
                "screen": .string("public_profile")
            ],
            descriptionPlaceholder: "Опишите, что не так с этим профилем...",
            footerText: "Жалоба отправит профиль на проверку модерацией.",
            successMessage: "Спасибо, профиль будет проверен модерацией."
        )
    }

    private func displayedBlockStatus(for user: PublicUserResponse) -> Bool {
        optimisticBlockStatus ?? userMessagingStore.isUserBlocked(user.userId)
    }

    private func displayedMuteStatus(for user: PublicUserResponse) -> Bool {
        optimisticMuteStatus ?? userMessagingStore.isUserMuted(user.userId)
    }

    private func createDirectChat(with user: PublicUserResponse) async {
        isCreatingChat = true
        defer { isCreatingChat = false }

        do {
            await userMessagingStore.start(userId: currentUserId)
            let route = try await userMessagingStore.openOrCreateDirectChat(peer: user)
            if let onOpenChat {
                onOpenChat(route)
            } else {
                UserMessagingChatOverlayCoordinator.shared.presentChat(
                    store: userMessagingStore,
                    route: route
                )
            }
        } catch {
            presentActionError(presentableMessagingError(error))
            print("[PublicProfileView] Failed to create direct chat: \(error)")
        }
    }

    private func loadSocial() async {
        guard userId != currentUserId else { return }
        if social == nil, let cached = SocialService.shared.cachedSummary(userId: userId) {
            social = cached
        }
        do {
            let fresh = try await SocialService.shared.summary(userId: userId)
            guard !isUpdatingFollow else { return }
            withAnimation(.smooth(duration: 0.2)) { social = fresh }
        } catch {
            if !error.isCancellation {
                print("[PublicProfileView] Failed to load social summary: \(error)")
            }
        }
    }

    private func dismissRequest(for user: PublicUserResponse) async {
        guard let previous = social, !isUpdatingFollow else { return }
        isUpdatingFollow = true
        defer { isUpdatingFollow = false }
        do {
            let relation = try await SocialStore.shared.perform(.dismissRequest, userId: user.userId)
            withAnimation(.smooth(duration: 0.2)) { social = previous.applying(relation) }
        } catch {
            guard !error.isCancellation, !error.isShownAsRateLimitAlert else { return }
            presentActionError(presentableSocialError(error, denial: previous.followDenial))
        }
    }

    private func toggleFollow(for user: PublicUserResponse) async {
        guard let previous = social else { return }
        let target = previous.relation.toggledFollowing()

        withAnimation(.smooth(duration: 0.2)) {
            social = previous.applying(target)
            isUpdatingFollow = true
        }
        defer { isUpdatingFollow = false }

        do {
            let relation = try await SocialStore.shared.perform(
                target.following ? .follow : .unfollow,
                userId: user.userId
            )
            withAnimation(.smooth(duration: 0.2)) {
                social = previous.applying(relation)
            }
        } catch {
            withAnimation(.smooth(duration: 0.2)) {
                social = previous
            }
            guard !error.isCancellation, !error.isShownAsRateLimitAlert else { return }
            presentActionError(presentableSocialError(error, denial: previous.followDenial))
        }
    }

    private func presentableSocialError(_ error: Error, denial: SocialProfileSummary.Denial?) -> String {
        if case APIClientError.missingSession = error { return "Войдите, чтобы подписываться." }
        if let apiError = error as? APIClientError, case let .httpStatus(_, body) = apiError,
           let data = body?.data(using: .utf8),
           let refusal = try? JSONDecoder().decode(SocialRefusal.self, from: data) {
            return refusal.detail.message
        }
        return denial?.message ?? error.localizedDescription
    }

    private struct SocialRefusal: Decodable {
        struct Detail: Decodable { let message: String }
        let detail: Detail
    }

    private func toggleBlockStatus(for user: PublicUserResponse) async {
        let previousBlockStatus = displayedBlockStatus(for: user)
        let nextBlockStatus = !previousBlockStatus

        withAnimation(.smooth(duration: 0.2)) {
            optimisticBlockStatus = nextBlockStatus
            isUpdatingBlockStatus = true
        }

        defer {
            withAnimation(.smooth(duration: 0.2)) {
                isUpdatingBlockStatus = false
                optimisticBlockStatus = nil
            }
        }

        do {
            await userMessagingStore.start(userId: currentUserId)
            if nextBlockStatus {
                try await userMessagingStore.blockUser(user.userId)
            } else {
                try await userMessagingStore.unblockUser(user.userId)
            }
            await loadSocial()
        } catch {
            withAnimation(.smooth(duration: 0.2)) {
                optimisticBlockStatus = previousBlockStatus
            }
            presentActionError(presentableMessagingError(error))
        }
    }

    private func toggleMuteStatus(for user: PublicUserResponse) async {
        let previousMuteStatus = displayedMuteStatus(for: user)
        let nextMuteStatus = !previousMuteStatus

        withAnimation(.smooth(duration: 0.2)) {
            optimisticMuteStatus = nextMuteStatus
            isUpdatingMuteStatus = true
        }

        defer {
            withAnimation(.smooth(duration: 0.2)) {
                isUpdatingMuteStatus = false
                optimisticMuteStatus = nil
            }
        }

        do {
            await userMessagingStore.start(userId: currentUserId)
            if nextMuteStatus {
                try await userMessagingStore.muteUser(user.userId)
            } else {
                try await userMessagingStore.unmuteUser(user.userId)
            }
        } catch {
            withAnimation(.smooth(duration: 0.2)) {
                optimisticMuteStatus = previousMuteStatus
            }
            presentActionError(presentableMessagingError(error))
        }
    }

    private func deleteChat(with user: PublicUserResponse) async {
        isDeletingChat = true
        defer { isDeletingChat = false }

        do {
            await userMessagingStore.start(userId: currentUserId)
            try await userMessagingStore.deleteDirectChat(with: user.userId)
            HapticManager.shared.notification(.success)
        } catch {
            presentActionError(presentableMessagingError(error))
            print("[PublicProfileView] Failed to delete chat: \(error)")
        }
    }

    private func presentableMessagingError(_ error: Error) -> String {
        if let apiError = error as? APIClientError {
            switch apiError.statusCode {
            case 403:
                return "Вы заблокировали этого пользователя. Разблокируйте его, чтобы писать сообщения."
            case 404:
                return "Пользователь недоступен для сообщений."
            default:
                break
            }
        }
        return error.localizedDescription
    }

    private func closeAndShowUnavailableProfileAlert() {
        guard !didPresentUnavailableAlert else { return }
        didPresentUnavailableAlert = true

        let elapsedSinceAppear = Date().timeIntervalSince(appearedAt)
        let closeDelay = max(0.0, 0.45 - elapsedSinceAppear)

        DispatchQueue.main.asyncAfter(deadline: .now() + closeDelay) {
            Task { @MainActor in
                if let onUnavailableProfile {
                    onUnavailableProfile()
                } else {
                    dismiss()
                }

                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    Task { @MainActor in
                        let alert = UIAlertController(
                            title: nil,
                            message: "Профиля нет или он приватный",
                            preferredStyle: .alert
                        )
                        alert.view.tintColor = .systemBlue
                        alert.addAction(UIAlertAction(title: "OK", style: .default))
                        Self.topViewController()?.present(alert, animated: true)
                    }
                }
            }
        }
    }

    @MainActor
    private static func topViewController() -> UIViewController? {
        topViewController(
            from: UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }?
            .rootViewController
        )
    }

    @MainActor
    private static func topViewController(from viewController: UIViewController?) -> UIViewController? {
        if let navigationController = viewController as? UINavigationController {
            return topViewController(from: navigationController.visibleViewController)
        }

        if let tabBarController = viewController as? UITabBarController {
            return topViewController(from: tabBarController.selectedViewController)
        }

        if let presentedViewController = viewController?.presentedViewController {
            return topViewController(from: presentedViewController)
        }

        return viewController
    }

    private func presentActionError(_ message: String) {
        HapticManager.shared.notification(.error)
        actionErrorMessage = message
    }

    private var actionErrorPresented: Binding<Bool> {
        Binding(
            get: { actionErrorMessage != nil },
            set: { newValue in
                if !newValue {
                    actionErrorMessage = nil
                }
            }
        )
    }
}

private struct PeopleListsSheetPresenter: ViewModifier {
    @Binding var request: PeopleListsRequest?
    let userId: String
    let name: String
    let counts: SocialProfileSummary.Counts?
    @Environment(\.openUserProfile) private var openUserProfile

    func body(content: Content) -> some View {
        content.sheet(item: $request) { request in
            PeopleListsSheet(
                userId: userId,
                name: name,
                counts: counts,
                initial: request.kind,
                onOpenProfile: { profileUserId in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        openUserProfile?(userID: profileUserId)
                    }
                }
            )
        }
    }
}

private extension PublicProfileState {
    var loadedUser: PublicUserResponse? {
        if case let .success(user) = self { return user }
        return nil
    }
}
