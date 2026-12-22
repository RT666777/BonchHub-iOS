import SwiftUI
import Combine
import UserNotifications

@MainActor
class AppCoordinator: ObservableObject {
    @Published var selectedTab: AppTab = .schedule

    let scheduleCoordinator: ScheduleCoordinator
    let tabReselectPolicy = TabReselectPolicy()
    let deepLinkHighlighter = DeepLinkHighlighter()
    let deepLinkRouter: DeepLinkRouter

    @Published var reviewCommentsRequest: ReviewCommentsLinkRequest?
    @Published var wallPostRequest: WallPostLinkRequest?

    @Published var identityLinkPrompt: IdentityLinkPrompt?

    private let pushRouteInbox: PushRouteInbox
    private var pushRouteSubscription: AnyCancellable?
    private var pushRouteDeliveryTask: Task<Void, Never>?
    private var preferencesSubscription: AnyCancellable?

    private static let pushRouteDelay: Duration = .milliseconds(250)

    init(pushRouteInbox: PushRouteInbox? = nil) {
        self.scheduleCoordinator = ScheduleCoordinator()
        self.deepLinkRouter = DeepLinkRouter(highlighter: deepLinkHighlighter)
        self.pushRouteInbox = pushRouteInbox ?? .shared

        tabReselectPolicy.register(
            TabRootActions(atRoot: { [weak self] in
                self?.scheduleCoordinator.scrollToCurrentDay()
            }),
            for: .schedule
        )

        pushRouteSubscription = self.pushRouteInbox.$pendingLink
            .compactMap { $0 }
            .sink { [weak self] _ in
                self?.scheduleDeliveryOfPendingPushRoute()
            }

        preferencesSubscription = NotificationCenter.default
            .publisher(for: .accountPreferencesApplied)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.feedTabSettingDidSync() }
            }
    }

    private func scheduleDeliveryOfPendingPushRoute() {
        pushRouteDeliveryTask?.cancel()
        pushRouteDeliveryTask = Task { [weak self] in
            try? await Task.sleep(for: Self.pushRouteDelay)
            guard !Task.isCancelled, let self, let link = self.pushRouteInbox.drain() else { return }
            self.open(link)
        }
    }

    func handleTabSelection(_ newTab: AppTab) {
        guard newTab != selectedTab else {
            tabReselectPolicy.handleReselect(of: newTab)
            return
        }

        selectedTab = newTab
    }

    func handleTabReselect() {
        tabReselectPolicy.handleReselect(of: selectedTab)
    }

    func setFeedInTabBar(_ isInTabBar: Bool) {
        UserDefaults.standard.set(isInTabBar, forKey: FeedTabBarSetting.storageKey)
        if isInTabBar {
            selectedTab = .feed
        } else if selectedTab == .feed {
            deepLinkRouter.handOff(DeepLink(destination: .menu(.feed)))
            selectedTab = .menu
        }
    }

    private func feedTabSettingDidSync() {
        guard selectedTab == .feed, !AppTab.feed.isAvailable, AppTab.messages.isAvailable else { return }
        deepLinkRouter.handOff(DeepLink(destination: .menu(.feed)))
        selectedTab = .menu
    }

    func open(_ link: DeepLink) {
        prepareData(for: link.destination)

        if case let .reviewComments(reviewID, teacherID) = link.destination {
            reviewCommentsRequest = ReviewCommentsLinkRequest(reviewID: reviewID, teacherID: teacherID)
            return
        }

        if case let .wallPost(postID) = link.destination {
            wallPostRequest = WallPostLinkRequest(postID: postID)
            return
        }

        if case let .identityLink(code) = link.destination {
            identityLinkPrompt = IdentityLinkPrompt(id: code)
            return
        }

        if case let .user(username) = link.destination {
            UserProfilePresenter.shared.open(username: username)
            return
        }

        navigate(link)
    }

    func buildBackStack(under request: ReviewCommentsLinkRequest) {
        navigate(DeepLink(destination: .reviewComments(reviewID: request.reviewID, teacherID: request.teacherID)))
    }

    private func navigate(_ link: DeepLink) {
        let tab = link.destination.tab

        guard tab.isAvailable else { return }

        guard !link.destination.isPresentedOverCurrentScreen else {
            openOverCurrentScreen(link, tab: tab)
            return
        }

        routeToDestination(link)

        guard tab != selectedTab else { return }

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(16))
            armDeepLinkTabTransition()
            selectedTab = tab
        }
    }

    private func prepareData(for destination: DeepLinkDestination) {
        switch destination {
        case .profile(.mySuggestions):
            Task { await MySuggestionsStore.shared.reload() }
        default:
            break
        }
    }

    private func openOverCurrentScreen(_ link: DeepLink, tab: AppTab) {
        if case .chat = link.destination {
            routeToDestination(link)
            moveUnderOverlay { [weak self] in
                self?.selectedTab = tab
            }
            return
        }

        moveUnderOverlay { [weak self] in
            guard let self else { return }
            self.routeToDestination(link)
            self.selectedTab = tab
        }
    }

    private func moveUnderOverlay(_ change: @escaping () -> Void) {
        ChatOverlayPresenter.shared.whenFullyPresented {
            withoutNavigationAnimation(change)
            ChatOverlayPresenter.shared.refreshBackdrop()
        }
    }

    private func armDeepLinkTabTransition() {
        let delegate = tabReselectPolicy.tabBarController?.delegate as? TabBarReselectDelegate
        delegate?.armDeepLinkTransition()
    }

    private func routeToDestination(_ link: DeepLink) {
        deepLinkRouter.handOff(link)

        switch link.destination {
        case .tabRoot:
            deepLinkRouter.claim { destination in
                if case .tabRoot = destination { return true }
                return false
            }
        case .scheduleChanges:
            presentScheduleChangesAfterTabSwitch()
        case .menu, .messages, .chat, .profile, .suggestion, .reviewComments, .wallPost, .user, .identityLink, .task, .feedPost,
             .groupPost:
            break
        }
    }

    func showScheduleGroupPicker() {
        let isSwitchingTab = selectedTab != .schedule
        open(DeepLink(destination: .tabRoot(.schedule)))
        Task { @MainActor in
            try? await Task.sleep(for: isSwitchingTab ? .milliseconds(350) : .milliseconds(16))
            scheduleCoordinator.viewModel.isGroupSelectionPresented = true
        }
    }

    private func presentScheduleChangesAfterTabSwitch() {
        let isSwitchingTab = selectedTab != .schedule
        Task { @MainActor in
            try? await Task.sleep(for: isSwitchingTab ? .milliseconds(300) : .milliseconds(16))
            scheduleCoordinator.showScheduleChanges()
            deepLinkRouter.claim { $0 == .scheduleChanges }
        }
    }
}

@MainActor
final class AppLifecycleCoordinator: ObservableObject {
    private var appEntryTask: Task<Void, Never>?
    private var deviceTokenSyncTask: Task<Void, Never>?
    private var scheduleRefreshTask: Task<Void, Never>?
    private var sessionExpiryObserver: NSObjectProtocol?

    init() {
        sessionExpiryObserver = NotificationCenter.default.addObserver(
            forName: .apiClientSessionExpired,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                AppLifecycleCoordinator.handleSessionExpired()
            }
        }
    }

    deinit {
        if let sessionExpiryObserver {
            NotificationCenter.default.removeObserver(sessionExpiryObserver)
        }
    }

    private static func handleSessionExpired() {
        UserDefaults.standard.removeObject(forKey: "cachedDeviceToken")
    }

    func handleScenePhase(_ phase: ScenePhase, appCoordinator: AppCoordinator) {
        switch phase {
        case .active:
            handleDidBecomeActive(appCoordinator: appCoordinator)
        case .background:
            AppPresenceService.shared.applicationDidEnterBackground()
        default:
            break
        }
    }

    private func handleDidBecomeActive(appCoordinator: AppCoordinator) {
        clearDeliveredNotifications()
        refreshSessionIfNeeded()
        trackAppEntryIfNeeded()
        AppPresenceService.shared.applicationDidBecomeActive()
        refreshScheduleIfNeeded(appCoordinator.scheduleCoordinator.viewModel)
        syncDeviceTokenIfNeeded()
        LessonReminderScheduler.shared.scheduleUpdate()
        CalendarSyncService.shared.scheduleUpdate()
        CampusMapProvider.shared.preload()
    }

    private func refreshSessionIfNeeded() {
        guard APIClient.shared.hasAuthenticatedSession else { return }
        Task { await APIClient.shared.ensureFreshAccessToken() }
    }

    private func clearDeliveredNotifications() {
        UNUserNotificationCenter.current().setBadgeCount(0) { _ in }
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    private func trackAppEntryIfNeeded() {
        guard appEntryTask == nil else { return }

        let userId = APIClient.shared.authenticatedUserId
        appEntryTask = Task {
            await AppEntryService.shared.trackAppEntry(userId: userId)
            await MainActor.run {
                self.appEntryTask = nil
            }
        }
    }

    private func refreshScheduleIfNeeded(_ viewModel: ScheduleViewModel) {
        guard scheduleRefreshTask == nil else { return }

        scheduleRefreshTask = Task { [weak viewModel] in
            await Task.yield()
            guard !Task.isCancelled else { return }
            viewModel?.loadSchedule()
            await MainActor.run {
                self.scheduleRefreshTask = nil
            }
        }
    }

    private func syncDeviceTokenIfNeeded() {
        guard deviceTokenSyncTask == nil else { return }

        let defaults = UserDefaults.standard
        guard let currentToken = defaults.string(forKey: "deviceToken"),
              let userId = APIClient.shared.authenticatedUserId ?? defaults.string(forKey: "lastUserId"),
              !userId.isEmpty else {
            return
        }

        let cachedToken = defaults.string(forKey: "cachedDeviceToken")
        guard currentToken != cachedToken else { return }

        deviceTokenSyncTask = Task {
            do {
                try await UserService().saveDeviceToken(userId: userId, token: currentToken)
                defaults.set(currentToken, forKey: "cachedDeviceToken")
            } catch {
                print(error)
            }

            await MainActor.run {
                self.deviceTokenSyncTask = nil
            }
        }
    }
}
