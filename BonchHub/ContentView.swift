import Combine
import SwiftUI
import UIKit
import UserNotifications

struct ContentView: View {
    @ObservedObject var appCoordinator: AppCoordinator
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale
    @AppStorage("isUniversityAccountLinked") private var isUniversityAccountLinked = false
    @AppStorage("lastUserId") private var userId = ""
    @AppStorage("isDemoModeEnabled") private var isDemoMode = false
    @State private var tabBarReselectDelegate: TabBarReselectDelegate?
    @AppStorage(TabOrder.storageKey) private var tabOrderStorage = ""
    @AppStorage(FeedTabBarSetting.storageKey) private var isFeedInTabBar = false
    @State private var tabBarReorder = TabBarReorderInteraction()
    @State private var didStartDeferredStartupWork = false
    @StateObject private var teacherChatsStore = TeacherChatsStore()
    @StateObject private var userMessagingStore = UserMessagingStore()
    @StateObject private var profileViewModel = ProfileViewModel()
    @State private var ownProfilePreloader = OwnProfilePreloader()
    @StateObject private var announcementsStore = AnnouncementsStore()
    @ObservedObject private var socialStore = SocialStore.shared
    @State private var reviewCommentsPresentation = CommentThreadPresentationBridge.Handle()

    init(appCoordinator: AppCoordinator) {
        self.appCoordinator = appCoordinator
    }
    
    var body: some View {
        AppTabBarView(
            tabs: visibleTabs,
            selection: appCoordinator.selectedTab,
            badges: [
                .messages: userMessagingStore.unreadBadgeCount + teacherChatsStore.totalUnreadCount,
                .profile: socialStore.unseenRequests
            ],
            onSelect: { tab in
                appCoordinator.handleTabSelection(tab)
            },
            onUpdate: { tabBarController in
                appCoordinator.tabReselectPolicy.tabBarController = tabBarController

                if !(tabBarController.delegate is TabBarReselectDelegate) {
                    let handler = TabBarReselectDelegate(
                        originalDelegate: tabBarController.delegate,
                        onReselect: {
                            appCoordinator.handleTabReselect()
                        }
                    )
                    self.tabBarReselectDelegate = handler
                    tabBarController.delegate = handler
                }

                tabBarReorder.onMove = { from, to in
                    moveTab(from: from, to: to)
                }
                tabBarReorder.attach(to: tabBarController)
            },
            page: { tab in
                tabContent(tab)
                    .modifier(appEnvironment)
            }
        )
        .ignoresSafeArea()
        .task {
            #if targetEnvironment(simulator)
            guard isDemoMode,
                  let route = ProcessInfo.processInfo.environment["BONCH_PREVIEW_ROUTE"],
                  let url = URL(string: "bonchhub-demo://" + route),
                  let link = DeepLink(url: url) else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            appCoordinator.open(link)
            #endif
        }
        .onOpenURL { url in
            guard let link = DeepLink(url: url) else { return }
            appCoordinator.open(link)
        }
        .task {
            UserProfilePresenter.shared.configure(store: userMessagingStore)
        }
        .background(
            CommentThreadPresentationBridge(handle: reviewCommentsPresentation)
                .frame(width: 0, height: 0)
        )
        .sheet(item: $appCoordinator.identityLinkPrompt) { prompt in
            IdentityLinkSheet(code: prompt.id)
        }
        .onChange(of: appCoordinator.wallPostRequest) { _, request in
            guard let request else { return }
            appCoordinator.wallPostRequest = nil
            ChatOverlayPresenter.shared.dismissCurrent(animated: false)
            reviewCommentsPresentation.present(
                source: WallPostThreadSource(postID: request.postID),
                blockedUserIDs: userMessagingStore.blockedUserIds
            )
        }
        .onChange(of: appCoordinator.reviewCommentsRequest) { _, request in
            guard let request else { return }
            appCoordinator.reviewCommentsRequest = nil

            Task {
                await ReviewCommentsDeepLink.present(
                    request,
                    blockedUserIDs: userMessagingStore.blockedUserIds,
                    using: reviewCommentsPresentation
                )
                appCoordinator.buildBackStack(under: request)
            }
        }
        .onAppear {
            if !isDemoMode { OnboardingPresenter.shared.presentIfNeeded(profile: profileViewModel) }
            SpotlightCenter.shared.openLink = { [appCoordinator] link in
                appCoordinator.open(link)
            }
            prewarmMessagesIfNeeded()
            syncAccountObservers()
            startDeferredStartupWorkIfNeeded()
        }
        .task(id: messagesPreloadKey) {
            guard canPreloadMessages else { return }
            await waitForScheduleInitialEntranceIfNeeded()
            try? await Task.sleep(for: .milliseconds(16))
            async let teacherMessages: Void = teacherChatsStore.load(userId: userId, forceRefresh: false)
            async let userMessages: Void = userMessagingStore.start(userId: userId)
            _ = await (teacherMessages, userMessages)
        }
        .onReceive(NotificationCenter.default.publisher(for: .accountPreferencesApplied)) { _ in
            profileViewModel.isHapticsEnabled = UserDefaults.standard.object(forKey: "isHapticsEnabled") as? Bool ?? true
            profileViewModel.isAnimationsEnabled = UserDefaults.standard.object(forKey: "isAnimationsEnabled") as? Bool ?? true
        }
        .onChange(of: isUniversityAccountLinked) { _, _ in
            prewarmMessagesIfNeeded()
            syncAccountObservers()
        }
        .onChange(of: userId) { _, _ in
            prewarmMessagesIfNeeded()
            syncAccountObservers()
            announcementsStore.loadIfNeeded(force: true)
            SpotlightCenter.shared.accountDidChange()
            Task { await NotificationFeedStore.shared.reload() }
        }
        .onChange(of: appCoordinator.selectedTab) { _, tab in
            SpotlightCenter.shared.tabDidOpen(tab)
        }
        .onChange(of: profileViewModel.lastUserId) { _, _ in
            preloadOwnProfile()
        }
        .onChange(of: profileViewModel.isLoggedIn) { _, _ in
            syncAccountObservers()
            preloadOwnProfile()
        }
        .onChange(of: profileViewModel.avatarUrl) { _, _ in
            guard didStartDeferredStartupWork else { return }
            preloadOwnProfile()
        }
        .onChange(of: isDemoMode) { _, _ in
            prewarmMessagesIfNeeded()
            syncAccountObservers()
        }
        .onChange(of: scenePhase) { _, newValue in
            SpotlightCenter.shared.handleScenePhase(newValue)
            guard newValue == .active else { return }
            announcementsStore.loadIfNeeded()
            Task { await NotificationFeedStore.shared.revalidateIfNeeded() }
            syncAccountObservers()
            guard canAccessMessages else { return }
            Task {
                await userMessagingStore.handleAppDidBecomeActive(userId: userId)
            }
        }
        .onReceive(
            NotificationCenter.default
                .publisher(for: .apiClientSessionExpired)
                .receive(on: RunLoop.main)
        ) { _ in
            profileViewModel.logOut()
        }
        .modifier(appEnvironment)
    }

    private var appEnvironment: AppEnvironment {
        AppEnvironment(
            appCoordinator: appCoordinator,
            scenePhase: scenePhase,
            userMessagingStore: userMessagingStore,
            teacherChatsStore: teacherChatsStore,
            announcementsStore: announcementsStore
        )
    }
    
    private func requestNotificationPermissionIfNeeded() async {
        guard !isDemoMode else { return }
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }

        let granted = (try? await center.requestAuthorization(options: [.alert, .badge, .sound])) ?? false
        if granted {
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    private var visibleTabs: [AppTab] {
        TabOrder.decode(tabOrderStorage).filter { tab in
            switch tab {
            case .messages: return canAccessMessages
            case .feed: return canAccessMessages && isFeedInTabBar
            case .menu, .schedule, .profile: return true
            }
        }
    }

    private func moveTab(from: Int, to: Int) {
        let defaults = UserDefaults.standard
        let full = TabOrder.decode(defaults.string(forKey: TabOrder.storageKey) ?? "")
        let visible = full.filter { $0.isAvailable }
        guard visible.indices.contains(from), visible.indices.contains(to) else { return }
        defaults.set(
            TabOrder.encode(TabOrder.order(full, movingVisible: visible, from: from, to: to)),
            forKey: TabOrder.storageKey
        )
    }

    @ViewBuilder
    private func tabContent(_ tab: AppTab) -> some View {
        switch tab {
        case .menu:
            MenuView(profileViewModel: profileViewModel)

        case .messages:
            MessagesView(
                teacherChatsStore: teacherChatsStore,
                userMessagingStore: userMessagingStore
            )

        case .schedule:
            appCoordinator.scheduleCoordinator.start()

        case .profile:
            ProfileView(viewModel: profileViewModel, preloader: ownProfilePreloader)

        case .feed:
            FeedTabView()
        }
    }

    private var canPreloadMessages: Bool {
        canAccessMessages
    }

    private var messagesPreloadKey: String {
        "\(isUniversityAccountLinked)-\(isDemoMode)-\(userId)"
    }

    private var canAccessMessages: Bool {
        AppTab.isMessagesAvailable(isDemoMode: isDemoMode, userId: userId)
    }

    private func prewarmMessagesIfNeeded() {
        guard canPreloadMessages else { return }
        teacherChatsStore.prime(userId: userId)
        userMessagingStore.prime(userId: userId)
    }

    private func syncAccountObservers() {
        AccountPreferencesStore.shared.activate(userID: userId)
        syncLKUpdates()
        syncTasks()
        syncSocial()
    }

    private func syncSocial() {
        guard isDemoMode || !userId.isEmpty else {
            SocialStore.shared.deactivate()
            return
        }
        SocialStore.shared.activate(userID: userId)
    }

    private func syncTasks() {
        guard isDemoMode || !userId.isEmpty else {
            TasksStore.shared.deactivate()
            GroupBoardStore.shared.deactivate()
            return
        }
        TasksStore.shared.activate(userID: userId)
        GroupBoardStore.shared.activate(userID: userId)
    }

    private func syncLKUpdates() {
        guard isUniversityAccountLinked, !isDemoMode, !userId.isEmpty else {
            LKUpdatesStore.shared.deactivate()
            return
        }
        LKUpdatesStore.shared.activate()
    }

    private func preloadOwnProfile() {
        ownProfilePreloader.preload(profileViewModel, displayScale: displayScale)
    }

    private func startDeferredStartupWorkIfNeeded() {
        guard !didStartDeferredStartupWork else { return }
        didStartDeferredStartupWork = true

        Task { @MainActor in
            await waitForScheduleInitialEntranceIfNeeded()
            try? await Task.sleep(for: .milliseconds(16))
            prewarmMessagesIfNeeded()
            announcementsStore.loadIfNeeded()
            preloadOwnProfile()

            if await OnboardingPresenter.shared.waitUntilDismissed() {
                try? await Task.sleep(for: Self.notificationPromptDelayAfterOnboarding)
            }
            await requestNotificationPermissionIfNeeded()
            SpotlightCenter.shared.start()
        }
    }

    private static let notificationPromptDelayAfterOnboarding = Duration.milliseconds(600)

    private func waitForScheduleInitialEntranceIfNeeded() async {
        guard !ScheduleViewModel.hasFinishedInitialEntrance else { return }

        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                for await _ in NotificationCenter.default.notifications(named: .scheduleInitialEntranceAnimationDidFinish) {
                    return
                }
            }
            group.addTask {
                try? await Task.sleep(for: .milliseconds(2200))
            }

            await group.next()
            group.cancelAll()
        }
    }
}

private struct AppEnvironment: ViewModifier {
    let appCoordinator: AppCoordinator
    let scenePhase: ScenePhase
    let userMessagingStore: UserMessagingStore
    let teacherChatsStore: TeacherChatsStore
    let announcementsStore: AnnouncementsStore

    func body(content: Content) -> some View {
        content
            .environment(\.scenePhase, scenePhase)
            .environment(\.tabReselectPolicy, appCoordinator.tabReselectPolicy)
            .environment(\.openDeepLink, OpenDeepLinkAction { link in
                appCoordinator.open(link)
            })
            .environment(\.setFeedInTabBar, SetFeedInTabBarAction { isInTabBar in
                appCoordinator.setFeedInTabBar(isInTabBar)
            })
            .environment(\.showScheduleGroupPicker, ShowScheduleGroupPickerAction {
                appCoordinator.showScheduleGroupPicker()
            })
            .accentColor(.blue)
            .environmentObject(userMessagingStore)
            .environmentObject(teacherChatsStore)
            .environmentObject(announcementsStore)
            .environmentObject(appCoordinator.deepLinkRouter)
            .environmentObject(appCoordinator.deepLinkHighlighter)
    }
}
