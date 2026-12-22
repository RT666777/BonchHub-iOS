import SwiftUI
import UIKit

enum ProfileDestination: Hashable, CaseIterable {
    case username
    case friends
    case friendRequests
    case notifications
    case calendarSync
    case privacy
    case academicInfo
    case appSettings
    case mySuggestions
    case roadmap
}

struct ProfileView: View {
    @ObservedObject var viewModel: ProfileViewModel
    let preloader: OwnProfilePreloader
    @Environment(\.scenePhase) var scenePhase
    @StateObject private var cardStage = ProfileCardStage()
    @State private var navigationPath: [ProfileDestination] = []
    @State private var pendingDestination: ProfileDestination?
    @State private var isPendingDestinationReplacingStack = false
    @State private var isNavigationHostReady = false
    @State private var toast: ToastMessage?
    @StateObject private var sectionPager = ProfileSectionPager()
    @State private var ownWall: WallScreenModel?
    @State private var isWallPageMounted = false
    @FocusState private var wallFocus: WallField?

    var body: some View {
        NavigationStack(path: navigationPathBinding) {
            mainContent
                .navigationBarTitleDisplayMode(.inline)
                .modifier(ProfileCardBarBackground(header: cardStage.header))
                .toolbar { toolbarContent }
                .navigationDestination(for: ProfileDestination.self) { destination in
                    destinationView(for: destination)
                }
                .background(
                    ProfileNavigationReadinessReporter {
                        markNavigationHostReady()
                        mountWallPage()
                    }
                )
        }
        .tabRoot(.profile, .navigationStack(
            path: $navigationPath,
            onReselect: {}
        ))
        .onDeepLink { destination in
            switch destination {
            case let .profile(target):
                guard viewModel.isLoggedIn else { return false }
                openDestination(target, replacingStack: true)
                return true
            case .suggestion:
                guard viewModel.isLoggedIn else { return false }
                viewModel.isSuggestionSheetPresented = true
                return true
            case .tabRoot, .scheduleChanges, .menu, .messages, .chat, .reviewComments, .wallPost, .user, .identityLink, .task, .feedPost,
                 .groupPost:
                return false
            }
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        Group {
            if viewModel.isLoggedIn {
                authenticatedList
                    .refreshable {
                        async let profile: Void = viewModel.refreshData()
                        if ProfileSection(page: sectionPager.selectedPage) == .wall {
                            await ownWall?.feed.refresh()
                        }
                        await profile
                    }
                    .environment(\.profileNavigationHostReady, isNavigationHostReady)
                    .environment(\.openProfileDestination, OpenProfileDestinationAction { destination in
                        openDestination(destination)
                    })
            } else {
                ProfileLoginView(viewModel: viewModel)
            }
        }
        .modifier(ProfileViewHandlers(viewModel: viewModel, scenePhase: scenePhase))
    }
    
    private var authenticatedList: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(ProfileSection.allCases, id: \.self) { page in
                    ProfileSectionPagerPage(restingPage: sectionPager.restingPage, page: page.page) {
                        sectionPage(page)
                    }
                    .containerRelativeFrame(.horizontal)
                }
            }
        }
        .scrollTargetBehavior(.paging)
        .scrollBounceBehavior(.basedOnSize, axes: .vertical)
        .scrollIndicators(.hidden)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .winterBackground(.backdrop)
        .modifier(ProfileSectionPagerEdge(edge: cardStage.scrollEdge))
        .ownProfileCard(viewModel: viewModel, stage: cardStage)
        .loadsAwards(userId: viewModel.lastUserId)
        .toast($toast)
        .modifier(OwnWallPresentations(model: ownWall))
        .opensUserProfiles(of: viewModel.lastUserId)
        .task(id: viewModel.lastUserId) {
            ownWall = preloader.wall(for: viewModel.lastUserId)
        }
        .onAppear(perform: configureSectionPager)
    }

    @ViewBuilder
    private func sectionPage(_ page: ProfileSection) -> some View {
        switch page {
        case .profile:
            List {
                sectionHeader(page)
                FriendRequestsBannerSection()
                profileSections
            }
            .modifier(ProfileSectionListStyle())
            .revealsDeepLinkRows()
        case .wall:
            if isWallPageMounted {
                ScrollViewReader { proxy in
                    List {
                        sectionHeader(page)
                        if let ownWall {
                            WallSections(model: ownWall, showsHeader: false, focus: $wallFocus)
                        }
                    }
                    .modifier(ProfileSectionListStyle())
                    .wallKeyboardHandling($wallFocus)
                    .keepsWallFieldVisible(proxy, focus: $wallFocus)
                }
            } else {
                Color.clear
            }
        }
    }

    private func sectionHeader(_ page: ProfileSection) -> some View {
        ProfileHeaderSection(stage: cardStage) {
            ProfileSectionPagerPickerSlot(pager: sectionPager, page: page.page)
        }
    }

    private func configureSectionPager() {
        sectionPager.pageCount = ProfileSection.allCases.count
        sectionPager.stage = cardStage
        sectionPager.setSectionTitles(ProfileSection.allCases.map(\.title))
        sectionPager.onPageSelected = { page in
            if ProfileSection(page: page) != .wall {
                wallFocus = nil
            }
        }
        sectionPager.onPageRevealed = { page in
            if ProfileSection(page: page) == .wall {
                ownWall?.feed.start()
            }
        }
    }

    @ViewBuilder
    private var profileSections: some View {
        OwnProfileInfoSection(viewModel: viewModel, toast: $toast)
        AwardsProfileSection(subject: AwardsSubject(userId: viewModel.lastUserId, audience: .owner))
        UniversitySection(viewModel: viewModel)
        SettingsHubSection(viewModel: viewModel)
        SuggestionsSection(viewModel: viewModel)

        DestructiveSection(viewModel: viewModel)

    }

    private func mountWallPage() {
        guard !isWallPageMounted else { return }
        Task { @MainActor in
            isWallPageMounted = true
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            ProfileCardBarTitle(
                title: viewModel.formattedName,
                header: cardStage.header,
                animation: .snappy(duration: 0.24)
            )
        }
        
        if viewModel.isLoggedIn {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    viewModel.isEditProfilePresented = true
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 16, weight: .medium))
                }
            }
        }
    }

    private var navigationPathBinding: Binding<[ProfileDestination]> {
        Binding(
            get: { navigationPath },
            set: { navigationPath = $0 }
        )
    }

    private func openDestination(_ destination: ProfileDestination, replacingStack: Bool = false) {
        guard isNavigationHostReady else {
            pendingDestination = destination
            isPendingDestinationReplacingStack = replacingStack
            return
        }

        if replacingStack {
            navigationPath = [destination]
        } else {
            navigationPath.append(destination)
        }
    }

    private func flushPendingDestinationIfNeeded() {
        guard let pendingDestination else { return }

        let replacesStack = isPendingDestinationReplacingStack
        Task { @MainActor in
            await nextRunLoopTurn()
            if replacesStack {
                withoutNavigationAnimation {
                    navigationPath = [pendingDestination]
                }
            } else {
                navigationPath.append(pendingDestination)
            }
            await nextRunLoopTurn()
            self.pendingDestination = nil
            self.isPendingDestinationReplacingStack = false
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
    private func destinationView(for destination: ProfileDestination) -> some View {
        switch destination {
        case .username:
            UsernameEditorView(viewModel: viewModel)
        case .friends:
            FriendsView(initialSection: .friends)
        case .friendRequests:
            FriendsView(initialSection: .requests)
        case .notifications:
            NotificationSettingsView(viewModel: viewModel)
        case .calendarSync:
            CalendarSyncSettingsView()
        case .privacy:
            PrivacySettingsView(viewModel: viewModel)
        case .academicInfo:
            AcademicInfoSettingsView(viewModel: viewModel)
        case .appSettings:
            AppSettingsView(viewModel: viewModel)
        case .mySuggestions:
            MySuggestionsView()
        case .roadmap:
            RoadmapScreen()
        }
    }
}

private struct ProfileSectionPagerPicker: View {
    let pager: ProfileSectionPager
    @ObservedObject private var selection: ProfileSectionPageState

    init(pager: ProfileSectionPager) {
        self.pager = pager
        self.selection = pager.selection
    }

    var body: some View {
        ProfileSectionPicker(selection: Binding(
            get: { ProfileSection(page: selection.page) },
            set: { pager.showPage($0.page) }
        ))
    }
}

private struct ProfileSectionPagerPickerSlot: View {
    let pager: ProfileSectionPager
    let page: Int

    var body: some View {
        ProfileSectionPicker(selection: .constant(.profile))
            .hidden()
            .accessibilityRepresentation {
                ProfileSectionPagerPicker(pager: pager)
            }
            .background(ProfileSectionPagerAnchor(pager: pager, page: page))
    }
}

private struct ProfileSectionPagerEdge: ViewModifier {
    @ObservedObject var edge: ProfileCardScrollEdge

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectHidden(!edge.isVisible, for: .top)
        } else {
            content
        }
    }
}

private struct ProfileSectionListStyle: ViewModifier {
    @State private var horizontalMargin: CGFloat = Self.margin(forWidth: 0)

    func body(content: Content) -> some View {
        content
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 0, for: .scrollContent)
            .contentMargins(.horizontal, horizontalMargin, for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { Self.margin(forWidth: $0.size.width) } action: {
                horizontalMargin = $0
            }
    }

    private static func margin(forWidth width: CGFloat) -> CGFloat {
        width >= 414 ? 20 : 16
    }
}

private struct OwnWallPresentations: ViewModifier {
    let model: WallScreenModel?

    func body(content: Content) -> some View {
        content.background {
            if let model {
                Color.clear.wallPresentations(model)
            }
        }
    }
}

struct OpenProfileDestinationAction {
    private let action: (ProfileDestination) -> Void

    init(_ action: @escaping (ProfileDestination) -> Void) {
        self.action = action
    }

    func callAsFunction(_ destination: ProfileDestination) {
        action(destination)
    }
}

private struct ProfileNavigationHostReadyKey: EnvironmentKey {
    static let defaultValue = true
}

private struct OpenProfileDestinationKey: EnvironmentKey {
    static let defaultValue = OpenProfileDestinationAction { _ in }
}

extension EnvironmentValues {
    var profileNavigationHostReady: Bool {
        get { self[ProfileNavigationHostReadyKey.self] }
        set { self[ProfileNavigationHostReadyKey.self] = newValue }
    }

    var openProfileDestination: OpenProfileDestinationAction {
        get { self[OpenProfileDestinationKey.self] }
        set { self[OpenProfileDestinationKey.self] = newValue }
    }
}

private struct ProfileNavigationReadinessReporter: UIViewControllerRepresentable {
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
