import SwiftUI
import UIKit

enum MenuDestination: Hashable, CaseIterable {
    case notifications
    case tasks
    case group
    case diary
    case attestation
    case zachetka
    case studyPlan
    case semesterProgress
    case wifi
    case autoAttendance
    case statistics
    case teachers
    case publicUsers
    case navigator
    case feed
    case dating

    var requiresUniversityAccount: Bool {
        switch self {
        case .diary, .attestation, .zachetka, .studyPlan, .wifi, .autoAttendance:
            return true
        case .group:
            return true
        case .notifications, .tasks, .semesterProgress, .statistics, .teachers, .publicUsers, .navigator, .feed, .dating:
            return false
        }
    }
}

enum MenuRoute: Hashable {
    case section(MenuDestination)
    case teacher(id: Int)
    case publicProfile(PublicProfileRoute)
    case feedPost(id: Int, replying: Bool)
    case searchSection(SearchSectionRoute)
}

struct MenuItem: Identifiable {
    var id: MenuDestination { destination }
    let title: String
    let icon: String
    let color: Color
    let destination: MenuDestination

    var requiresLK: Bool { destination.requiresUniversityAccount }
}

struct MenuSection: Identifiable {
    let title: String
    let items: [MenuItem]
    var lockedFooter: String? = nil

    var id: String { title }
    var hasLockedItems: Bool { items.contains(where: \.requiresLK) }

    static let all: [MenuSection] = [
        MenuSection(
            title: "Учёба",
            items: [
                MenuItem(title: "Задачи", icon: "list.bullet.clipboard.fill", color: .red, destination: .tasks),
                MenuItem(title: "Группа", icon: "megaphone.fill", color: .indigo, destination: .group),
                MenuItem(title: "Дневник", icon: "book.fill", color: .green, destination: .diary),
                MenuItem(title: "Аттестация", icon: "checklist", color: .indigo, destination: .attestation),
                MenuItem(title: "Зачётка", icon: "list.bullet.rectangle.portrait.fill", color: .purple, destination: .zachetka),
                MenuItem(title: "Учебный план", icon: "graduationcap.fill", color: .pink, destination: .studyPlan),
                MenuItem(title: "Ход семестра", icon: "list.number", color: .mint, destination: .semesterProgress)
            ],
            lockedFooter: "Разделы с замком работают на данных личного кабинета. Привяжите его в профиле, чтобы открыть их."
        ),
        MenuSection(
            title: "Университет",
            items: [
                MenuItem(title: "Навигатор", icon: "map.fill", color: .teal, destination: .navigator),
                MenuItem(title: "Wi-Fi", icon: "wifi", color: .blue, destination: .wifi),
                MenuItem(title: "Автопосещение", icon: "checkmark.circle.badge.questionmark.fill", color: .green, destination: .autoAttendance),
                MenuItem(title: "Преподаватели", icon: "person.text.rectangle.fill", color: .orange, destination: .teachers)
            ]
        ),
        MenuSection(
            title: "Сообщество",
            items: [
                MenuItem(title: "Лента", icon: "text.bubble.fill", color: .indigo, destination: .feed),
                MenuItem(title: "Знакомства", icon: "heart.fill", color: .pink, destination: .dating),
                MenuItem(title: "Пользователи", icon: "person.2.fill", color: .cyan, destination: .publicUsers),
                MenuItem(title: "Статистика", icon: "chart.bar.xaxis", color: .gray, destination: .statistics)
            ]
        )
    ]
}

struct MenuView: View {
    @ObservedObject var profileViewModel: ProfileViewModel
    @State private var navigationPath: [MenuRoute] = []
    @State private var pendingNavigation: PendingNavigation?
    @State private var isNavigationHostReady = false
    @State private var showLinkAlert = false
    @State private var pagerModel = MenuHomePagerModel()
    @State private var searchModel = GlobalSearchModel()
    @State private var isUsernameQRCodePresented = false
    @State private var isSearchExpanded = false
    @State private var isSearchFieldLifted = false
    @State private var searchPath: [MenuRoute] = []
    @State private var menuSearchFieldFrame: CGRect?
    @State private var isEditProfilePresented = false
    @AppStorage("lastUserId") private var userId = ""
    @AppStorage("isUniversityAccountLinked") private var isUniversityAccountLinked = false
    @AppStorage("isDemoModeEnabled") private var isDemoMode = false
    @AppStorage(FeedTabBarSetting.storageKey) private var isFeedInTabBar = false

    @Environment(\.openDeepLink) private var openDeepLink
    @Environment(\.showScheduleGroupPicker) private var showScheduleGroupPicker

    private let sections = MenuSection.all

    private var isLKAvailable: Bool {
        isUniversityAccountLinked || isDemoMode
    }

    private var showsFeedPage: Bool {
        AppTab.isMessagesAvailable(isDemoMode: isDemoMode, userId: userId) && !isFeedInTabBar
    }

    var body: some View {
        NavigationStack(path: navigationPathBinding) {
            rootWithSearch
                .alert("Нужен личный кабинет", isPresented: $showLinkAlert) {
                    Button("Привязать") {
                        openDeepLink(DeepLink(destination: .tabRoot(.profile), highlight: .universityAccount))
                    }
                    Button("Не сейчас", role: .cancel) { }
                } message: {
                    Text("Этот раздел работает на данных личного кабинета университета. Привяжите его в профиле.")
                }
                .navigationDestination(for: MenuRoute.self, destination: routeView)
                .background(
                    MenuNavigationReadinessReporter {
                        markNavigationHostReady()
                    }
                )
        }
        .overlay { searchLayer }
        .environment(\.openFeedRoute, FeedOpenAction { route in
            navigationPath.append(route)
        })
        .tabRoot(.menu, tabRootActions)
        .sheet(isPresented: $isUsernameQRCodePresented) {
            if let username = profileViewModel.username {
                UsernameQRCodeSheet(
                    username: username,
                    displayName: profileViewModel.formattedName,
                    avatarURL: profileViewModel.avatarUrl
                )
            }
        }
        .sheet(isPresented: $isEditProfilePresented) {
            EditProfileView(viewModel: profileViewModel)
        }
        .onChange(of: userId) { _, _ in
            closeSearch(animated: false)
        }
        .onAppear {
            searchModel.contextProvider = {
                let defaults = UserDefaults.standard
                let userId = defaults.string(forKey: "lastUserId") ?? ""
                let isDemo = defaults.bool(forKey: "isDemoModeEnabled")
                return GlobalSearchModel.Context(
                    userId: userId,
                    isSignedIn: !userId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        && APIClient.shared.hasAuthenticatedSession,
                    isDemoMode: isDemo,
                    hasUniversityAccount: defaults.bool(forKey: "isUniversityAccountLinked") || isDemo
                )
            }
        }
        .task(id: userId) {
            guard AppTab.isMessagesAvailable(isDemoMode: isDemoMode, userId: userId) else { return }
            await DatingStore.shared.start(
                userID: isDemoMode && userId.isEmpty ? DemoModeStore.reviewUserId : userId,
                viewer: .current(firstName: profileViewModel.firstName, isLinked: isLKAvailable)
            )
        }
        .onDeepLink { destination in
            guard destination.tab != .feed else { return false }

            if case let .reviewComments(_, teacherID) = destination {
                open([.section(.teachers), .teacher(id: teacherID)], replacingStack: true)
                return true
            }

            if case let .task(reference) = destination {
                TasksStore.shared.requestFocus(reference: reference)
                open([.section(.tasks)], replacingStack: true)
                return true
            }

            if case let .groupPost(postID) = destination {
                guard isLKAvailable else {
                    showLinkAlert = true
                    return true
                }
                GroupBoardStore.shared.requestFocus(postID: postID)
                open([.section(.group)], replacingStack: true)
                return true
            }

            if case let .feedPost(postID) = destination {
                if showsFeedPage {
                    closeSearch(animated: false)
                    pagerModel.show(.feed)
                    open([.feedPost(id: postID, replying: false)], replacingStack: true)
                } else {
                    open([.section(.feed), .feedPost(id: postID, replying: false)], replacingStack: true)
                }
                return true
            }

            if case .menu(.feed) = destination, showsFeedPage {
                closeSearch(animated: false)
                open([], replacingStack: true)
                pagerModel.show(.feed)
                return true
            }

            guard case let .menu(target) = destination else { return false }

            guard !target.requiresUniversityAccount || isLKAvailable else {
                showLinkAlert = true
                return true
            }

            openDestination(target, replacingStack: true)
            return true
        }
        .onChange(of: showsFeedPage) { _, isAvailable in
            if !isAvailable { pagerModel = MenuHomePagerModel() }
        }
        .onChange(of: isFeedInTabBar) { _, isInTabBar in
            if isInTabBar { navigationPath.removeAll { $0 == .section(.feed) } }
        }
    }

    private var rootWithSearch: some View {
        root
            .ignoresSafeArea(.keyboard)
            .accessibilityHidden(searchModel.isActive)
            .background {
                Button("Поиск") {
                    menuSearchFieldFrame = nil
                    activateSearch()
                }
                    .keyboardShortcut("f", modifiers: .command)
                    .frame(width: 0, height: 0)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
    }

    @ViewBuilder
    private func routeView(_ route: MenuRoute) -> some View {
        switch route {
        case let .section(destination):
            destinationView(for: destination)
        case let .teacher(id):
            LinkedTeacherDetailView(teacherID: id)
        case let .publicProfile(route):
            PublicProfileView(userId: route.userId, initialProfile: route.initialProfile)
        case let .feedPost(id, replying):
            FeedPostDetailView(postID: id, startsReplying: replying)
        case let .searchSection(route):
            SearchSectionResultsView(route: route, onOpen: openSearchResult)
        }
    }

    @ViewBuilder
    private var searchLayer: some View {
        if searchModel.isActive {
            NavigationStack(path: $searchPath) {
                GlobalSearchView(
                    model: searchModel,
                    isExpanded: isSearchExpanded,
                    menuFieldFrame: menuSearchFieldFrame,
                    onReadyToExpand: {
                        withAnimation(Self.searchAnimation) {
                            isSearchFieldLifted = true
                            isSearchExpanded = true
                        }
                    },
                    onOpen: openSearchResult,
                    onShowAll: showAllSearchResults,
                    onSuggest: { openDeepLink(DeepLink(destination: .suggestion)) },
                    onClose: { closeSearch(animated: true) }
                )
                .toolbar(.hidden, for: .navigationBar)
                .containerBackground(.clear, for: .navigation)
                .navigationDestination(for: MenuRoute.self, destination: routeView)
            }
            .environment(\.openFeedRoute, FeedOpenAction { route in
                searchPath.append(route)
            })
            .transition(.identity)
        }
    }

    @ViewBuilder
    private var root: some View {
        if showsFeedPage {
            MenuHomePager(model: pagerModel) {
                menuList(withSearchRow: true)
                    .onScrollGeometryChange(for: Bool.self) { geometry in
                        geometry.contentOffset.y + geometry.contentInsets.top > 0.5
                    } action: { _, isScrolled in
                        pagerModel.isMenuScrolled = isScrolled
                    }
            } feed: {
                FeedView(placement: .page)
            }
            .toolbar(.visible, for: .navigationBar)
            .background {
                MenuHomeNavigationBar(model: pagerModel) {
                    open([.section(.notifications)])
                }
            }
        } else {
            menuList(withSearchRow: false)
                .navigationTitle("Меню")
                .background {
                    MenuSystemSearchBar { frame in
                        menuSearchFieldFrame = frame
                        activateSearch()
                    }
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        notificationsButton
                    }
                }
        }
    }

    private func menuList(withSearchRow: Bool) -> some View {
        List {
            if withSearchRow {
            Section {
                MenuSearchFieldRow(action: activateSearch)
                    .opacity(isSearchFieldLifted ? 0 : 1)
                    .animation(nil, value: isSearchFieldLifted)
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .global)
                    } action: { frame in
                        if !searchModel.isActive {
                            menuSearchFieldFrame = frame
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            .listSectionSpacing(.compact)
            }

            ForEach(sections) { section in
                Section {
                    ForEach(section.items) { item in
                        row(for: item)
                    }
                } header: {
                    Text(section.title)
                } footer: {
                    if !isLKAvailable, section.hasLockedItems, let footer = section.lockedFooter {
                        Text(footer)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .winterListBackground(.backdrop)
    }

    private var notificationsButton: some View {
        NotificationsToolbarButton {
            open([.section(.notifications)])
        }
    }

    @ViewBuilder
    private func row(for item: MenuItem) -> some View {
        if item.requiresLK && !isLKAvailable {
            Button {
                showLinkAlert = true
            } label: {
                MenuItemRow(item: item, accessory: .locked)
            }
            .accessibilityHint("Требуется привязка личного кабинета")
        } else if isNavigationHostReady {
            NavigationLink(value: MenuRoute.section(item.destination)) {
                MenuItemRow(item: item, accessory: .none, count: count(for: item))
            }
        } else {
            Button {
                openDestination(item.destination)
            } label: {
                MenuItemRow(item: item, accessory: .disclosure, count: count(for: item))
            }
        }
    }

    private func count(for item: MenuItem) -> MenuItemRow.Count? {
        switch item.destination {
        case .tasks:
            let badge = TasksStore.shared.menuBadge
            guard badge.total > 0 else { return nil }
            return MenuItemRow.Count(value: badge.total, isProminent: badge.overdue > 0)
        case .group:
            let board = GroupBoardStore.shared
            let count = board.menuCount
            guard count > 0 else { return nil }
            return MenuItemRow.Count(value: count, isProminent: board.isStaff && !board.proposals.isEmpty)
        case .dating:
            let count = DatingStore.shared.unseenLikesCount
            guard count > 0 else { return nil }
            return MenuItemRow.Count(value: count, isProminent: true)
        default:
            return nil
        }
    }

    private struct PendingNavigation {
        let routes: [MenuRoute]
        let replacesStack: Bool
    }

    private func openDestination(_ destination: MenuDestination, replacingStack: Bool = false) {
        open([.section(destination)], replacingStack: replacingStack)
    }

    private func open(_ routes: [MenuRoute], replacingStack: Bool = false) {
        guard isNavigationHostReady else {
            pendingNavigation = PendingNavigation(routes: routes, replacesStack: replacingStack)
            return
        }

        if searchModel.isActive {
            if replacingStack, !isShowingSearchSection {
                searchPath = routes
            } else {
                searchPath.append(contentsOf: routes)
            }
        } else if replacingStack {
            navigationPath = routes
        } else {
            navigationPath.append(contentsOf: routes)
        }
    }

    private var isShowingSearchSection: Bool {
        if case .searchSection = searchPath.last { return true }
        return false
    }

    private func activateSearch() {
        if !navigationPath.isEmpty {
            navigationPath.removeAll()
        }
        if searchModel.isActive {
            searchPath.removeAll()
            if !isSearchExpanded {
                withAnimation(Self.searchAnimation) {
                    isSearchExpanded = true
                }
            }
            return
        }
        HapticManager.shared.selection()
        searchModel.activate()
    }

    private func closeSearch(animated: Bool) {
        guard searchModel.isActive else { return }
        guard animated else {
            isSearchExpanded = false
            finishClosingSearch()
            return
        }
        searchModel.text = ""
        withAnimation(Self.searchAnimation) {
            isSearchExpanded = false
        } completion: {
            guard !isSearchExpanded else { return }
            finishClosingSearch()
        }
    }

    private func finishClosingSearch() {
        isSearchFieldLifted = false
        searchPath.removeAll()
        searchModel.deactivate()
    }

    private static let searchAnimation = Animation.smooth(duration: 0.35)

    private var openSearchResult: (SearchItem) -> Void {
        let opener = SearchResultOpener(
            openDeepLink: openDeepLink,
            pushMenuRoutes: { routes in open(routes) },
            showUniversityAccountRequired: { showLinkAlert = true },
            showScheduleGroupPicker: showScheduleGroupPicker,
            presentUsernameQRCode: {
                guard profileViewModel.username != nil else { return false }
                isUsernameQRCodePresented = true
                return true
            },
            presentEditProfile: { isEditProfilePresented = true },
            closeSearch: { closeSearch(animated: true) }
        )
        let model = searchModel
        return { item in
            if !item.isLocked, item.kind != .link {
                model.record(item)
            }
            opener(item)
        }
    }

    private func showAllSearchResults(_ section: SearchSection) {
        let context = searchModel.context
        open([
            .searchSection(
                SearchSectionRoute(
                    query: searchModel.shownQuery,
                    section: section.id,
                    title: section.title,
                    usesServer: context.usesServer && searchModel.notice == nil,
                    viewer: SearchSectionRoute.Viewer(
                        hasUniversityAccount: context.hasUniversityAccount
                    )
                )
            )
        ])
    }

    private var tabRootActions: TabRootActions {
        let path = $navigationPath
        let searchPath = $searchPath
        let model = searchModel
        return TabRootActions(
            scrollView: {
                model.isActive && searchPath.wrappedValue.isEmpty ? model.resultsScrollView : nil
            },
            popToRoot: {
                if model.isActive {
                    guard !searchPath.wrappedValue.isEmpty else { return false }
                    searchPath.wrappedValue.removeAll()
                    return true
                }
                guard !path.wrappedValue.isEmpty else { return false }
                path.wrappedValue.removeAll()
                return true
            },
            atRoot: {
                guard model.isActive else { return }
                if !model.text.isEmpty {
                    model.text = ""
                } else {
                    closeSearch(animated: true)
                }
            }
        )
    }

    private func openPublicProfile(_ user: PublicUserResponse) {
        let profile = MenuRoute.publicProfile(PublicProfileRoute(user: user))
        if searchModel.isActive, let catalog = searchPath.lastIndex(of: .section(.publicUsers)) {
            searchPath = Array(searchPath[...catalog]) + [profile]
        } else if let catalog = navigationPath.lastIndex(of: .section(.publicUsers)) {
            navigationPath = Array(navigationPath[...catalog]) + [profile]
        }
    }

    private var navigationPathBinding: Binding<[MenuRoute]> {
        Binding(
            get: { navigationPath },
            set: { navigationPath = $0 }
        )
    }

    private func flushPendingDestinationIfNeeded() {
        guard let pendingNavigation else { return }

        Task { @MainActor in
            await nextRunLoopTurn()
            if pendingNavigation.replacesStack {
                withoutNavigationAnimation {
                    navigationPath = pendingNavigation.routes
                }
            } else {
                navigationPath.append(contentsOf: pendingNavigation.routes)
            }
            await nextRunLoopTurn()
            self.pendingNavigation = nil
        }
    }

    private func markNavigationHostReady() {
        Task { @MainActor in
            await nextRunLoopTurn()
            guard !isNavigationHostReady else { return }
            isNavigationHostReady = true
            await nextRunLoopTurn()
            flushPendingDestinationIfNeeded()
        }
    }

    private func nextRunLoopTurn() async {
        try? await Task.sleep(for: .milliseconds(16))
    }

    @ViewBuilder
    private func destinationView(for destination: MenuDestination) -> some View {
        switch destination {
        case .diary:
            DiaryView()
        case .attestation:
            AttestationView(userId: userId)
        case .zachetka:
            ZachetkaView(userId: userId)
        case .studyPlan:
            UIKitNavigationScreen {
                StudyPlanViewController(userId: userId)
            }
            .ignoresSafeArea()
        case .semesterProgress:
            SemesterProgressView()
        case .wifi:
            WifiAccessView(userId: userId)
        case .autoAttendance:
            AutoAttendanceView(viewModel: profileViewModel)
        case .publicUsers:
            PublicUsersDirectoryView(onOpenProfile: openPublicProfile)
        case .statistics:
            StatisticsView()
        case .teachers:
            TeachersListView()
        case .navigator:
            NavigatorView()
        case .notifications:
            NotificationsView()
        case .feed:
            FeedView()
        case .tasks:
            TasksScreen()
        case .group:
            GroupBoardView()
        case .dating:
            DatingEntryView(firstName: profileViewModel.firstName)
        }
    }
}

struct MenuItemRow: View {
    enum Accessory {
        case none
        case disclosure
        case locked
    }

    struct Count: Equatable {
        let value: Int
        let isProminent: Bool
    }

    let item: MenuItem
    let accessory: Accessory
    var count: Count? = nil

    @ScaledMetric(relativeTo: .subheadline) private var countSize: CGFloat = 22

    private var isLocked: Bool { accessory == .locked }

    var body: some View {
        HStack(spacing: 12) {
            TGIconBox(icon: item.icon, color: item.color)
                .opacity(isLocked ? 0.5 : 1)
                .accessibilityHidden(true)

            Text(item.title)
                .foregroundStyle(isLocked ? .secondary : .primary)

            Spacer(minLength: 8)

            if let count {
                if count.isProminent {
                    Text("\(count.value)")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .frame(minWidth: countSize, minHeight: countSize)
                        .background(Capsule().fill(Color.red))
                } else {
                    Text("\(count.value)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            switch accessory {
            case .none:
                EmptyView()
            case .disclosure:
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            case .locked:
                Image(systemName: "lock.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(Color.primary)
        .contentShape(Rectangle())
    }
}

private struct MenuNavigationReadinessReporter: UIViewControllerRepresentable {
    let onReady: () -> Void

    func makeUIViewController(context: Context) -> ReporterViewController {
        let controller = ReporterViewController()
        controller.onReady = onReady
        return controller
    }

    func updateUIViewController(_ uiViewController: ReporterViewController, context: Context) {
        uiViewController.onReady = onReady
    }

    final class ReporterViewController: UIViewController {
        var onReady: () -> Void = {}
        private var didReportReady = false

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            reportReadyIfNeeded()
        }

        private func reportReadyIfNeeded() {
            guard !didReportReady else { return }
            didReportReady = true
            onReady()
        }
    }
}

struct MenuView_Previews: PreviewProvider {
    private static let highlighter = DeepLinkHighlighter()

    static var previews: some View {
        MenuView(profileViewModel: ProfileViewModel())
            .environmentObject(DeepLinkRouter(highlighter: highlighter))
            .environmentObject(highlighter)
    }
}

