import SwiftUI
import UIKit
import Combine

final class UserMessagingFlowViewController: UIViewController {
    private let listController = UserMessagingInboxListViewController()

    private weak var store: UserMessagingStore?
    private var presentedRoute: UserMessagingRoute?
    private weak var presentedChatController: UserMessagingChatHostingController?
    private weak var presentedChatNavigationController: TelegramLikeChatNavigationController?
    private var storeSubscriptions: Set<AnyCancellable> = []

    var tabRootScrollView: UIScrollView? { listController.tabRootScrollView }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .clear

        listController.delegate = self
        addChild(listController)
        view.addSubview(listController.view)
        listController.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            listController.view.topAnchor.constraint(equalTo: view.topAnchor),
            listController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            listController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            listController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        listController.didMove(toParent: self)
    }

    func update(store: UserMessagingStore) {
        let didChangeStore = self.store !== store
        self.store = store
        if didChangeStore {
            bindStore(store)
        }

        refreshList(with: store)

        syncPresentedChatIfNeeded()
    }

    private func listItems(for store: UserMessagingStore) -> [UserMessagingListItem] {
        store.chats.map { chat in
            guard chat.isGroup else {
                return UserMessagingListItem(
                    chat: chat,
                    peer: store.resolvedPeer(for: chat),
                    currentUserId: APIClient.shared.authenticatedUserId,
                    isMuted: chat.isMuted || store.isUserMuted(chat.peer.userId)
                )
            }
            return UserMessagingListItem(
                chat: chat,
                peer: chat.peer,
                currentUserId: APIClient.shared.authenticatedUserId,
                isMuted: chat.isMuted,
                senderName: { userId in
                    store.memberDisplayName(userId, in: chat).map(Self.shortName)
                },
                serviceText: chat.lastMessage.flatMap { store.serviceText(for: $0, in: chat) }
            )
        }
    }

    nonisolated private static func shortName(_ displayName: String) -> String {
        displayName.split(separator: " ").first.map(String.init) ?? displayName
    }

    @discardableResult
    func openChat(chatID: Int, peerUserID: String?, messageID: Int? = nil) -> Bool {
        guard let store else { return false }

        if let presentedRoute, presentedRoute.chatId == chatID {
            if let messageID {
                presentedChatController?.focusMessage(serverMessageId: messageID)
            }
            return true
        }

        if peerUserID == nil {
            if let chat = store.chat(for: chatID) {
                present(focusing: messageID,
                    chat.isGroup
                        ? UserMessagingRoute(chat: chat)
                        : UserMessagingRoute(chatId: chatID, peerUserId: store.resolvedPeer(for: chat).userId)
                )
                return true
            }
            present(focusing: messageID, .group(chatId: chatID, title: ""))
            Task { [weak self, weak store] in
                guard let store else { return }
                do {
                    try await store.refreshChat(chatId: chatID)
                } catch APIClientError.httpStatus(let status, _) where status == 403 || status == 404 {
                    guard let self, self.presentedRoute?.chatId == chatID, store.chat(for: chatID) == nil else { return }
                    ChatOverlayPresenter.shared.dismissCurrent(animated: true)
                } catch {
                }
            }
            return true
        }

        let peerUserId = peerUserID
            ?? store.chat(for: chatID).map { store.resolvedPeer(for: $0).userId }
        guard let peerUserId, !peerUserId.isEmpty else { return false }

        present(focusing: messageID, UserMessagingRoute(chatId: chatID, peerUserId: peerUserId))
        return true
    }

    private func present(focusing messageID: Int? = nil, _ route: UserMessagingRoute) {
        ChatOverlayPresenter.shared.dismissCurrent(animated: false)

        presentChat(route: route)
        if let messageID {
            presentedChatController?.focusMessage(serverMessageId: messageID)
        }
    }

    private func presentChat(route: UserMessagingRoute, sourceHighlight: ChatOverlaySourceHighlight? = nil) {
        guard presentedChatNavigationController == nil, let store else { return }

        let controller = UserMessagingChatHostingController(store: store, route: route)
        let navigationController = TelegramLikeChatNavigationController(rootViewController: controller)
        navigationController.onDismiss = { [weak self] in
            self?.presentedRoute = nil
            self?.presentedChatController = nil
            self?.presentedChatNavigationController = nil
        }

        presentedRoute = route
        presentedChatController = controller
        presentedChatNavigationController = navigationController

        ChatOverlayPresenter.shared.present(
            navigationController,
            from: self,
            sourceHighlight: sourceHighlight
        ) { [weak self] in
            self?.presentedRoute = nil
            self?.presentedChatController = nil
            self?.presentedChatNavigationController = nil
        }
    }

    private func syncPresentedChatIfNeeded() {
        guard let presentedRoute, let store else { return }
        presentedChatController?.update(store: store, route: presentedRoute)
    }

    private func bindStore(_ store: UserMessagingStore) {
        storeSubscriptions.removeAll()

        store.$chats
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak store] _ in
                guard let self, let store else { return }
                self.refreshList(with: store)
                self.syncPresentedChatIfNeeded()
            }
            .store(in: &storeSubscriptions)

        store.$isLoadingChatList
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak store] _ in
                guard let self, let store else { return }
                self.refreshList(with: store)
            }
            .store(in: &storeSubscriptions)

        store.$errorMessage
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak store] _ in
                guard let self, let store else { return }
                self.refreshList(with: store)
            }
            .store(in: &storeSubscriptions)

        store.$publicProfilesByUserId
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak store] _ in
                guard let self, let store else { return }
                self.refreshList(with: store)
                self.syncPresentedChatIfNeeded()
            }
            .store(in: &storeSubscriptions)

        store.$mutedUserIds
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak store] _ in
                guard let self, let store else { return }
                self.refreshList(with: store)
            }
            .store(in: &storeSubscriptions)
    }

    private func refreshList(with store: UserMessagingStore) {
        listController.update(
            items: listItems(for: store),
            isLoading: store.isLoadingChatList,
            errorMessage: store.errorMessage
        )
    }

    private func performChatAction(_ action: @escaping (UserMessagingStore) async throws -> Void) {
        guard let store else { return }
        Task { [weak self] in
            do {
                try await action(store)
            } catch where !error.isCancellation {
                self?.presentActionFailure()
            } catch {}
        }
    }

    private func presentActionFailure() {
        let alert = UIAlertController(
            title: "Не получилось",
            message: "Проверьте подключение к интернету и попробуйте ещё раз.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .cancel))
        present(alert, animated: true)
    }
}

extension UserMessagingFlowViewController: UserMessagingInboxListDelegate {
    func inboxList(
        _ list: UserMessagingInboxListViewController,
        didSelect item: UserMessagingListItem,
        sourceHighlight: ChatOverlaySourceHighlight?
    ) {
        presentChat(
            route: UserMessagingRoute(chatId: item.chatId, peerUserId: item.peerUserId),
            sourceHighlight: sourceHighlight
        )
    }

    func inboxListDidRequestRefresh(_ list: UserMessagingInboxListViewController) async {
        await store?.reloadChats(forceRefresh: true)
    }

    func inboxList(_ list: UserMessagingInboxListViewController, previewFor item: UserMessagingListItem) -> UIViewController? {
        guard let store else { return nil }
        let preview = UserMessagingChatPreviewController(
            store: store,
            route: UserMessagingRoute(chatId: item.chatId, peerUserId: item.peerUserId)
        )
        let bounds = view.window?.bounds ?? view.bounds
        preview.preferredContentSize = CGSize(width: bounds.width, height: floor(bounds.height * 0.62))
        return preview
    }

    func inboxList(_ list: UserMessagingInboxListViewController, menuFor item: UserMessagingListItem) -> UIMenu? {
        let chatId = item.chatId
        let peerUserId = item.peerUserId

        let readAction: UIAction
        if item.hasUnreadIndicator {
            readAction = UIAction(
                title: "Пометить прочитанным",
                image: UIImage(systemName: "checkmark.message")
            ) { [weak self] _ in
                self?.performChatAction { try await $0.markChatRead(chatId: chatId) }
            }
        } else {
            readAction = UIAction(
                title: "Пометить непрочитанным",
                image: UIImage(systemName: "message.badge")
            ) { [weak self] _ in
                self?.performChatAction { try await $0.markChatUnread(chatId: chatId) }
            }
        }

        if item.isGroup {
            return groupMenu(for: item, readAction: readAction)
        }

        let muteAction: UIAction
        if item.isMuted {
            muteAction = UIAction(
                title: "Включить уведомления",
                image: UIImage(systemName: "speaker.wave.2")
            ) { [weak self] _ in
                self?.performChatAction { try await $0.unmuteUser(peerUserId) }
            }
        } else {
            muteAction = UIAction(
                title: "Выключить уведомления",
                image: UIImage(systemName: "speaker.slash")
            ) { [weak self] _ in
                self?.performChatAction { try await $0.muteUser(peerUserId) }
            }
        }

        return UIMenu(children: [readAction, muteAction])
    }

    private func groupMenu(for item: UserMessagingListItem, readAction: UIAction) -> UIMenu {
        let chatId = item.chatId
        let isMuted = item.isMuted
        let muteAction = UIAction(
            title: isMuted ? "Включить уведомления" : "Выключить уведомления",
            image: UIImage(systemName: isMuted ? "speaker.wave.2" : "speaker.slash")
        ) { [weak self] _ in
            self?.performChatAction { try await $0.setChatMuted(!isMuted, chatId: chatId) }
        }
        let leaveAction = UIAction(
            title: "Выйти из группы",
            image: UIImage(systemName: "rectangle.portrait.and.arrow.right"),
            attributes: .destructive
        ) { [weak self] _ in
            self?.confirmLeaveGroup(chatId: chatId, title: item.title)
        }
        return UIMenu(children: [readAction, muteAction, UIMenu(options: .displayInline, children: [leaveAction])])
    }

    private func confirmLeaveGroup(chatId: Int, title: String) {
        let sheet = UIAlertController(
            title: nil,
            message: "Выйти из группы «\(title)»? Переписка исчезнет из списка.",
            preferredStyle: .actionSheet
        )
        sheet.addAction(UIAlertAction(title: "Выйти из группы", style: .destructive) { [weak self] _ in
            self?.performChatAction { try await $0.leaveGroupChat(chatId: chatId) }
        })
        sheet.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        present(sheet, animated: true)
    }
}

final class UserMessagingChatPreviewController: UIViewController {
    private let chatController = UserMessagingChatViewController(presentation: .preview)
    private weak var store: UserMessagingStore?
    private let route: UserMessagingRoute
    private var storeSubscriptions: Set<AnyCancellable> = []
    private var isRefreshScheduled = false

    init(store: UserMessagingStore, route: UserMessagingRoute) {
        self.store = store
        self.route = route
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = ChatPalette.chatBackground

        addChild(chatController)
        view.addSubview(chatController.view)
        chatController.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            chatController.view.topAnchor.constraint(equalTo: view.topAnchor),
            chatController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            chatController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            chatController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        chatController.didMove(toParent: self)

        guard let store else { return }
        chatController.setup(store: store, route: route)

        Publishers.Merge(
            store.$messagesByChat.map { _ in () },
            store.$pendingOperations.map { _ in () }
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] in self?.scheduleRefresh() }
        .store(in: &storeSubscriptions)

        let route = route
        Task { [weak store] in
            await store?.loadMessagesIfNeeded(route: route)
        }
    }

    private func scheduleRefresh() {
        guard !isRefreshScheduled else { return }
        isRefreshScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self, let store = self.store else { return }
            self.isRefreshScheduled = false
            self.chatController.setup(store: store, route: self.route)
        }
    }
}

final class UserMessagingChatHostingController: UIViewController {
    private struct NavigationHeaderContent: Equatable {
        let title: String
        let subtitle: String?
        let emojiId: String?
        let name: String
        let avatarURL: String?
        var avatarPlaceholder: Data? = nil
        let colorSeed: String
        let peerUserId: String?
    }

    private weak var store: UserMessagingStore?
    private var route: UserMessagingRoute
    private let chatController = UserMessagingChatViewController()
    private var storeSubscriptions: Set<AnyCancellable> = []
    private let headerChrome = ChatHeaderChrome()
    private var headerView: UserMessagingTelegramChatHeaderView { headerChrome.headerView }
    private var isOpeningPeerProfile = false
    private var isChatRefreshScheduled = false
    private var shouldMarkReadAfterScheduledRefresh = false
    private var prefetchedPeerProfile: PublicUserResponse?
    private var currentNavigationHeaderContent: NavigationHeaderContent?
    private var hasSeenPersistedChat = false

    init(store: UserMessagingStore, route: UserMessagingRoute) {
        self.store = store
        self.route = route
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = ChatPalette.chatBackground

        embedChatScreen(chatController)
        headerChrome.install(in: self, over: chatController)

        if let store = store {
            bindStore(store)
            chatController.setup(store: store, route: route)
        }

        chatController.onOpenMemberProfile = { [weak self] userId in
            self?.openMemberProfile(userId: userId)
        }
        headerView.backButtonView.addTarget(self, action: #selector(handleClose), for: .touchUpInside)
        headerView.titleView.addTarget(self, action: #selector(handleOpenPeerProfile), for: .touchUpInside)
        headerView.avatarButtonView.addTarget(self, action: #selector(handleOpenPeerProfile), for: .touchUpInside)
        updateNavigationBarContent(force: true)
    }

    func focusMessage(serverMessageId: Int) {
        chatController.focusMessage(serverMessageId: serverMessageId)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
        
        if let store = store {
            Task {
                await prefetchPeerProfileIfNeeded(store: store)
            }
            Task {
                await store.loadMessagesIfNeeded(route: route)
                await store.markChatReadIfNeeded(route: route)
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        headerChrome.layout()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if let destination = transitionCoordinator?.viewController(forKey: .to),
           destination is UserMessagingPublicProfileHostingController || destination is UserMessagingChatHostingController {
            return
        }
        navigationController?.setNavigationBarHidden(false, animated: false)
    }

    func update(store: UserMessagingStore, route: UserMessagingRoute) {
        let didChangeStore = self.store !== store
        let didChangeRoute = self.route != route
        let didChangeChat = self.route.chatId != route.chatId
        self.store = store
        self.route = route
        if didChangeRoute {
            prefetchedPeerProfile = nil
            currentNavigationHeaderContent = nil
        }
        if didChangeChat {
            hasSeenPersistedChat = false
        }
        if didChangeStore {
            bindStore(store)
        }
        updateNavigationBarContent(force: didChangeRoute)
        Task {
            await prefetchPeerProfileIfNeeded(store: store)
        }
        scheduleChatRefresh(markRead: true)
    }

    private func scheduleChatRefresh(markRead: Bool = false) {
        guard let store else { return }

        shouldMarkReadAfterScheduledRefresh = shouldMarkReadAfterScheduledRefresh || markRead
        guard !isChatRefreshScheduled else { return }

        isChatRefreshScheduled = true
        DispatchQueue.main.async { [weak self, weak store] in
            guard let self, let store else { return }
            self.isChatRefreshScheduled = false
            let shouldMarkRead = self.shouldMarkReadAfterScheduledRefresh
            self.shouldMarkReadAfterScheduledRefresh = false

            self.chatController.setup(store: store, route: self.route)

            guard shouldMarkRead else { return }
            Task {
                await store.markChatReadIfNeeded(route: self.route)
            }
        }
    }

    private func updateNavigationBarContent(force: Bool = false) {
        applyNavigationHeaderContent(navigationHeaderContent(), force: force)
    }

    private func applyNavigationHeaderContent(_ content: NavigationHeaderContent, force: Bool = false) {
        guard force || currentNavigationHeaderContent != content else { return }
        currentNavigationHeaderContent = content

        headerView.configure(
            title: content.title,
            subtitle: content.subtitle,
            emojiId: content.emojiId,
            name: content.name,
            avatarURL: content.avatarURL,
            avatarPlaceholder: content.avatarPlaceholder,
            colorSeed: content.colorSeed,
            peerUserId: content.peerUserId
        )
    }

    private var isGroupRoute: Bool {
        if let chat = store?.chat(for: route) { return chat.isGroup }
        return UserChatPeer(
            userId: route.peerUserId, firstName: nil, lastName: nil,
            avatarURL: nil, status: nil, emojiId: nil, isPublic: false
        ).isGroupPlaceholder
    }

    private func groupHeaderContent() -> NavigationHeaderContent {
        let chat = store?.chat(for: route)
        let title = sanitizedHeaderTitle(chat?.group?.title)
            ?? sanitizedHeaderTitle(route.initialPeer?.displayName)
            ?? "Группа"
        return NavigationHeaderContent(
            title: title,
            subtitle: chat?.group.map { GroupPlural.participantsCount($0.memberCount) },
            emojiId: nil,
            name: title,
            avatarURL: chat?.group?.avatar?.thumbnailURL.absoluteString,
            avatarPlaceholder: chat?.group?.avatar?.placeholder,
            colorSeed: title,
            peerUserId: nil
        )
    }

    private func navigationHeaderContent() -> NavigationHeaderContent {
        if isGroupRoute {
            return groupHeaderContent()
        }
        guard let peer = headerPeer() else {
            return NavigationHeaderContent(
                title: "Чат",
                subtitle: nil,
                emojiId: nil,
                name: "Чат",
                avatarURL: nil,
                colorSeed: "Чат",
                peerUserId: nil
            )
        }

        let displayName = sanitizedHeaderTitle(peer.displayName)
            ?? sanitizedHeaderTitle(route.initialPeer?.displayName)
            ?? sanitizedHeaderTitle(route.peerUserId)
            ?? "Чат"

        let resolvedPeerUserId = peer.userId.trimmingCharacters(in: .whitespacesAndNewlines)

        return NavigationHeaderContent(
            title: displayName,
            subtitle: peer.status,
            emojiId: peer.emojiId,
            name: displayName,
            avatarURL: peer.avatarURL,
            colorSeed: displayName,
            peerUserId: resolvedPeerUserId.isEmpty ? nil : resolvedPeerUserId
        )
    }

    private func headerPeer() -> UserChatPeer? {
        if let storePeer = store?.peer(for: route), storePeer.hasUsableHeaderIdentity {
            return storePeer
        }

        if let initialPeer = route.initialPeer, initialPeer.hasUsableHeaderIdentity {
            return initialPeer
        }

        if let prefetchedPeerProfile {
            return UserChatPeer(
                userId: prefetchedPeerProfile.userId.trimmingCharacters(in: .whitespacesAndNewlines),
                firstName: prefetchedPeerProfile.firstName.trimmingCharacters(in: .whitespacesAndNewlines),
                lastName: prefetchedPeerProfile.lastName.trimmingCharacters(in: .whitespacesAndNewlines),
                avatarURL: prefetchedPeerProfile.avatar_url?.trimmingCharacters(in: .whitespacesAndNewlines),
                status: prefetchedPeerProfile.status?.trimmingCharacters(in: .whitespacesAndNewlines),
                emojiId: prefetchedPeerProfile.emoji_id?.trimmingCharacters(in: .whitespacesAndNewlines),
                isPublic: true
            )
        }

        let routePeerUserId = route.peerUserId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !routePeerUserId.isEmpty else { return nil }
        return UserChatPeer(
            userId: routePeerUserId,
            firstName: nil,
            lastName: nil,
            avatarURL: nil,
            status: nil,
            emojiId: nil,
            isPublic: true
        )
    }

    private func sanitizedHeaderTitle(_ title: String?) -> String? {
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private func prefetchPeerProfileIfNeeded(store: UserMessagingStore) async {
        guard !isGroupRoute else { return }
        let userId = (store.peer(for: route)?.userId ?? route.initialPeer?.userId ?? route.peerUserId)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !userId.isEmpty else { return }

        if let cachedProfile = await PublicProfileCache.shared.get(userId) {
            prefetchedPeerProfile = cachedProfile
            updateNavigationBarContent()
            warmProfileCardPhoto(cachedProfile)
            return
        }

        guard let loadedProfile = try? await PublicProfileCache.shared.load(
            userId,
            accessContext: .existingDirectChat
        ) else {
            return
        }

        guard userId == (store.peer(for: route)?.userId ?? route.initialPeer?.userId ?? route.peerUserId)
            .trimmingCharacters(in: .whitespacesAndNewlines) else {
            return
        }

        prefetchedPeerProfile = loadedProfile
        updateNavigationBarContent()
        warmProfileCardPhoto(loadedProfile)
    }

    private func bindStore(_ store: UserMessagingStore) {
        storeSubscriptions.removeAll()

        store.$messagesByChat
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak store] _ in
                guard let self, let store else { return }
                self.store = store
                self.scheduleChatRefresh(markRead: true)
            }
            .store(in: &storeSubscriptions)

        store.$pendingOperations
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak store] _ in
                guard let self, let store else { return }
                self.store = store
                self.scheduleChatRefresh()
            }
            .store(in: &storeSubscriptions)

        store.$blockedUserIds
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak store] _ in
                guard let self, let store else { return }
                self.store = store
                self.scheduleChatRefresh()
            }
            .store(in: &storeSubscriptions)

        store.$chats
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak store] _ in
                guard let self, let store else { return }
                if self.isCurrentPersistedChatDeleted(in: store) {
                    self.handleClose()
                    return
                }
                if store.chat(for: self.route)?.unseenReaction != nil {
                    self.scheduleChatRefresh(markRead: true)
                } else if let chat = store.chat(for: self.route), chat.isGroup {
                    self.scheduleChatRefresh(markRead: chat.unreadCount > 0)
                }
            }
            .store(in: &storeSubscriptions)

        store.$publicProfilesByUserId
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak store] _ in
                guard let self, let store, store.chat(for: self.route)?.isGroup == true else { return }
                self.scheduleChatRefresh()
            }
            .store(in: &storeSubscriptions)

        Publishers.Merge3(
            store.$chats.map { _ in () }.eraseToAnyPublisher(),
            store.$draftChatsByPeerUserId.map { _ in () }.eraseToAnyPublisher(),
            store.$publicProfilesByUserId.map { _ in () }.eraseToAnyPublisher()
        )
            .receive(on: DispatchQueue.main)
            .compactMap { [weak self] _ in
                self?.navigationHeaderContent()
            }
            .removeDuplicates()
            .sink { [weak self] content in
                self?.applyNavigationHeaderContent(content)
            }
            .store(in: &storeSubscriptions)
    }

    private func warmProfileCardPhoto(_ profile: PublicUserResponse) {
        guard let avatarURL = profile.avatar_url?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: avatarURL)
        else {
            return
        }
        let pixelSize = UniversityCardView.photoPixelSize(displayScale: traitCollection.displayScale)
        Task.detached(priority: .utility) {
            _ = await ImageCacheService.shared.image(for: url, filling: pixelSize)
        }
    }

    @objc
    private func handleOpenPeerProfile() {
        if isGroupRoute {
            if let chatId = route.chatId { openGroupInfo(chatId: chatId) }
            return
        }
        guard let store, let peer = store.peer(for: route) else { return }
        let userId = peer.userId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !userId.isEmpty, !isOpeningPeerProfile else { return }

        isOpeningPeerProfile = true
        Task { [weak self] in
            let initialProfile = await PublicProfileCache.shared.get(userId) ?? peer.publicProfileSnapshot
            await MainActor.run {
                guard let self else { return }
                self.isOpeningPeerProfile = false
                self.openPeerProfile(userId: userId, initialProfile: initialProfile)
            }
        }
    }

    func openGroupInfo(chatId: Int) {
        guard let store else { return }
        presentGroupInfo(chatId: chatId, store: store)
    }

    private func openMemberProfile(userId: String) {
        guard !isOpeningPeerProfile, userId != APIClient.shared.authenticatedUserId else { return }
        let peer = store?.chat(for: route)?.member(withId: userId)
        isOpeningPeerProfile = true
        Task { [weak self] in
            let initialProfile = await PublicProfileCache.shared.get(userId) ?? peer?.publicProfileSnapshot
            guard let self else { return }
            self.isOpeningPeerProfile = false
            self.openPeerProfile(userId: userId, initialProfile: initialProfile, expandsFromHeader: false)
        }
    }

    private func openPeerProfile(userId: String, initialProfile: PublicUserResponse?, expandsFromHeader: Bool = true) {
        guard let store else { return }
        let controller = UserMessagingPublicProfileHostingController(
            store: store,
            userId: userId,
            initialProfile: initialProfile,
            onOpenChat: { [weak self] targetRoute in
                guard let self, let store = self.store else { return }
                if targetRoute == self.route {
                    self.navigationController?.popViewController(animated: true)
                    return
                }

                let controller = UserMessagingChatHostingController(store: store, route: targetRoute)
                controller.hidesBottomBarWhenPushed = true
                self.navigationController?.pushViewController(controller, animated: true)
            }
        )
        controller.hidesBottomBarWhenPushed = true
        controller.expandsFromChatHeader = expandsFromHeader

        if let nav = navigationController {
            nav.pushViewController(controller, animated: true)
        } else {
            present(controller, animated: true)
        }
    }

    private func isCurrentPersistedChatDeleted(in store: UserMessagingStore) -> Bool {
        guard route.chatId != nil else { return false }
        if store.chat(for: route) != nil {
            hasSeenPersistedChat = true
            return false
        }
        return hasSeenPersistedChat
    }

    @objc
    private func handleClose() {
        chatController.prepareForDismissal()
        UIView.performWithoutAnimation {
            view.endEditing(true)
        }
        if let navigationController = navigationController as? TelegramLikeChatNavigationController {
            ChatOverlayPresenter.shared.dismiss(navigationController, animated: true)
        } else if let nav = navigationController, nav.viewControllers.count > 1 {
            nav.popViewController(animated: true)
        } else {
            dismiss(animated: true)
        }
    }
}

extension UserMessagingChatHostingController: ProfileExpansionSource {
    func lendProfileExpansionSource(in screen: UIView) -> ProfileExpansionSourceLoan? {
        let titleView = headerView.titleView
        let avatarView = headerView.avatarButtonView
        guard titleView.window != nil, !titleView.isHidden, titleView.bounds.width > 0 else { return nil }

        var labels: [(view: UIView, frame: CGRect)] = []
        for item in titleView.expansionLabels {
            let frame = item.label.convert(item.label.bounds, to: screen)
            let container = UIView(frame: CGRect(origin: .zero, size: frame.size))
            container.isUserInteractionEnabled = false
            let copy = Self.expansionCopy(of: item.label)
            copy.frame = container.bounds
            container.addSubview(copy)
            if let emoji = item.emoji, let emojiCopy = emoji.expansionCopy() {
                emojiCopy.frame = emoji.convert(emoji.bounds, to: screen)
                    .offsetBy(dx: -frame.minX, dy: -frame.minY)
                container.addSubview(emojiCopy)
            }
            labels.append((container, frame))
        }

        let hasAvatar = avatarView.window != nil && !avatarView.isHidden
        let loan = ProfileExpansionSourceLoan(
            origin: titleView.convert(titleView.bounds, to: screen),
            companion: hasAvatar ? avatarView.convert(avatarView.bounds, to: screen) : nil,
            companionImage: hasAvatar ? avatarView.expansionAvatarImage : nil,
            labels: labels,
            isDark: UserMessagingTelegramNavigationStyle.pinnedInterfaceStyle(for: titleView.traitCollection) == .dark,
            restore: { [weak titleView, weak avatarView] in
                titleView?.isLent = false
                avatarView?.isLent = false
            }
        )
        titleView.isLent = true
        avatarView.isLent = hasAvatar
        return loan
    }

    private static func expansionCopy(of label: UILabel) -> UILabel {
        let copy = UILabel()
        copy.attributedText = label.attributedText
        copy.textAlignment = label.textAlignment
        copy.lineBreakMode = label.lineBreakMode
        copy.numberOfLines = 1
        return copy
    }
}

private extension UserChatPeer {
    var hasUsableHeaderIdentity: Bool {
        let firstName = firstName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let lastName = lastName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let userId = userId.trimmingCharacters(in: .whitespacesAndNewlines)
        return !firstName.isEmpty || !lastName.isEmpty || !userId.isEmpty
    }

    var publicProfileSnapshot: PublicUserResponse {
        PublicUserResponse(
            userId: userId.trimmingCharacters(in: .whitespacesAndNewlines),
            firstName: firstName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            lastName: lastName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            description: nil,
            status: status?.trimmingCharacters(in: .whitespacesAndNewlines),
            email: nil,
            avatar_url: avatarURL?.trimmingCharacters(in: .whitespacesAndNewlines),
            emoji_id: emojiId?.trimmingCharacters(in: .whitespacesAndNewlines),
            roles: nil
        )
    }
}

final class UserMessagingPublicProfileHostingController: UIViewController {
    let userID: String
    var expandsFromChatHeader = false
    private let avatarURL: String?
    private var hasAppeared = false
    private let profileController: UIHostingController<AnyView>
    private let contentNavigationController: UINavigationController

    init(
        store: UserMessagingStore,
        userId: String,
        initialProfile: PublicUserResponse?,
        onOpenChat: @escaping (UserMessagingRoute) -> Void
    ) {
        self.userID = userId
        avatarURL = initialProfile?.avatar_url?.trimmingCharacters(in: .whitespacesAndNewlines)
        let closeHandler = UserMessagingPublicProfileCloseHandler()
        profileController = UIHostingController(
            rootView: AnyView(
                PublicProfileView(
                    userId: userId,
                    initialProfile: initialProfile,
                    accessContext: .existingDirectChat,
                    onOpenChat: onOpenChat,
                    onOpenUserProfile: { userID in
                        UserProfilePresenter.shared.open(userID: userID)
                    },
                    onUnavailableProfile: {
                        closeHandler.controller?.closeUnavailableProfile()
                    }
                )
                .environmentObject(store)
            )
        )
        contentNavigationController = UINavigationController(rootViewController: profileController)
        super.init(nibName: nil, bundle: nil)
        closeHandler.controller = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var childForStatusBarStyle: UIViewController? {
        contentNavigationController
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        let backItem = UIBarButtonItem(
            image: UIImage(systemName: "chevron.backward"),
            primaryAction: UIAction { [weak self] _ in self?.closeUnavailableProfile() }
        )
        backItem.accessibilityLabel = "Назад"
        profileController.navigationItem.leftBarButtonItem = backItem

        contentNavigationController.additionalSafeAreaInsets.top = UserMessagingTelegramChatHeaderView.buttonRowInset
        addChild(contentNavigationController)
        view.addSubview(contentNavigationController.view)
        contentNavigationController.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            contentNavigationController.view.topAnchor.constraint(equalTo: view.topAnchor),
            contentNavigationController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            contentNavigationController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            contentNavigationController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        contentNavigationController.didMove(toParent: self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
    }

    fileprivate func closeUnavailableProfile() {
        if let navigationController, navigationController.viewControllers.count > 1 {
            navigationController.popViewController(animated: true)
        } else if let navigationController = navigationController as? TelegramLikeChatNavigationController {
            ChatOverlayPresenter.shared.dismiss(navigationController, animated: true)
        } else {
            dismiss(animated: true)
        }
    }
}

extension UserMessagingPublicProfileHostingController: ProfileExpansionDestination {
    func lendProfileExpansionDestination(in screen: UIView) -> ProfileExpansionDestinationLoan? {
        guard let list = profileController.view.firstDescendant(of: UICollectionView.self) else { return nil }
        list.layoutIfNeeded()

        let bar = contentNavigationController.navigationBar
        let barBottom = bar.convert(bar.bounds, to: screen).maxY
        let screenBounds = screen.bounds

        var card: UIView?
        var cardFrame: CGRect?
        var photoFrame: CGRect?
        var targets: [(center: CGPoint, width: CGFloat)] = []
        if let mount = list.subviews.first(where: { $0 is ProfileCardMountView && !$0.isHidden }),
           mount.alpha > 0.99,
           CATransform3DIsIdentity(mount.layer.transform) {
            let frame = mount.convert(mount.bounds, to: screen)
            let anchors = mount.descendants(of: ProfileExpansionAnchorView.self)
            func anchorFrame(_ anchor: ProfileExpansionAnchor) -> CGRect? {
                guard let view = anchors.first(where: { $0.anchor == anchor }),
                      view.bounds.width > 1, view.bounds.height > 1
                else {
                    return nil
                }
                return view.convert(view.bounds, to: screen)
            }
            if frame.minY >= barBottom - 1, frame.maxY <= screenBounds.maxY, let photo = anchorFrame(.photo) {
                card = mount
                cardFrame = frame
                photoFrame = photo
                let status: ProfileExpansionAnchor = anchorFrame(.presence) != nil ? .presence : .role
                for anchor in [ProfileExpansionAnchor.name, status] {
                    if let rect = anchorFrame(anchor) {
                        targets.append((CGPoint(x: rect.midX, y: rect.midY), rect.width))
                    }
                }
            }
        }

        let listViews = list.subviews.filter { view in
            guard view is UICollectionReusableView, !view.isHidden else { return false }
            return view.convert(view.bounds, to: screen).intersects(screenBounds)
        }

        return ProfileExpansionDestinationLoan(
            card: card,
            cardFrame: cardFrame,
            photoFrame: photoFrame,
            photoImage: card.flatMap { cardPhotoImage(card: $0, photoFrame: photoFrame, in: screen) },
            photoPlaceholderColor: UniversityCardView.photoPlaceholderColor,
            photoCornerRadius: UniversityCardView.photoCornerRadius,
            labelTargets: targets,
            listViews: listViews,
            pageEdge: cardFrame?.maxY ?? barBottom
        )
    }

    func returnProfileExpansionDestination() {}

    private func cardPhotoImage(card: UIView, photoFrame: CGRect?, in screen: UIView) -> UIImage? {
        if let avatarURL, let url = URL(string: avatarURL),
           let image = ImageCacheService.shared.memoryImage(
               for: url,
               filling: UniversityCardView.photoPixelSize(displayScale: traitCollection.displayScale)
           ) {
            return image
        }
        guard hasAppeared, let photoFrame else { return nil }
        let rect = card.convert(photoFrame, from: screen)
        let format = UIGraphicsImageRendererFormat()
        format.scale = traitCollection.displayScale
        return UIGraphicsImageRenderer(bounds: rect, format: format).image { _ in
            card.drawHierarchy(in: card.bounds, afterScreenUpdates: false)
        }
    }
}

private extension UIView {
    func firstDescendant<T: UIView>(of type: T.Type) -> T? {
        for subview in subviews {
            if let match = subview as? T { return match }
            if let match = subview.firstDescendant(of: type) { return match }
        }
        return nil
    }

    func descendants<T: UIView>(of type: T.Type) -> [T] {
        subviews.flatMap { subview -> [T] in
            let nested = subview.descendants(of: type)
            if let match = subview as? T { return [match] + nested }
            return nested
        }
    }
}

private final class UserMessagingPublicProfileCloseHandler {
    weak var controller: UserMessagingPublicProfileHostingController?
}

extension UserMessagingChatHostingController: ChatOverlayDismissAware {
    func prepareForOverlayDismissal() {
        chatController.prepareForDismissal()
    }
}

@MainActor
final class UserMessagingChatOverlayCoordinator {
    static let shared = UserMessagingChatOverlayCoordinator()

    private weak var presentedNavigationController: TelegramLikeChatNavigationController?

    private init() {}

    func presentChat(store: UserMessagingStore, route: UserMessagingRoute, from sourceViewController: UIViewController? = nil) {
        if let presentedNavigationController = ChatOverlayPresenter.shared.presentedNavigationController
            ?? presentedNavigationController {
            if let currentChatController = presentedNavigationController.topViewController as? UserMessagingChatHostingController {
                currentChatController.update(store: store, route: route)
            } else {
                let controller = UserMessagingChatHostingController(store: store, route: route)
                presentedNavigationController.pushViewController(controller, animated: true)
            }
            return
        }

        guard let sourceViewController = sourceViewController ?? Self.topViewController() else { return }

        let controller = UserMessagingChatHostingController(store: store, route: route)
        let navigationController = TelegramLikeChatNavigationController(rootViewController: controller)
        navigationController.onDismiss = { [weak self] in
            self?.presentedNavigationController = nil
        }

        presentedNavigationController = navigationController

        ChatOverlayPresenter.shared.present(
            navigationController,
            from: sourceViewController
        ) { [weak self] in
            self?.presentedNavigationController = nil
        }
    }

    private static func topViewController() -> UIViewController? {
        let activeScenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }

        let keyWindow = activeScenes
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)

        return topViewController(from: keyWindow?.rootViewController)
    }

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
}
