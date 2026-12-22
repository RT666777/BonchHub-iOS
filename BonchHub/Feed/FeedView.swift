import SwiftUI
import UIKit

struct FeedView: View {
    enum Placement {
        case screen
        case page
    }

    var placement: Placement = .screen

    @State private var store = FeedStore.shared
    @State private var section: FeedSection = .forYou
    @State private var isComposing = false
    @State private var editing: FeedPost?
    @State private var isShowingMuted = false
    @State private var report: ReportContext?
    @State private var isFilterBarRevealed = true
    @State private var commentsPresentation = CommentThreadPresentationBridge.Handle()
    @ObservedObject private var wallStore = WallPostStore.shared
    @EnvironmentObject private var messaging: UserMessagingStore

    @Environment(\.openFeedRoute) private var open
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.setFeedInTabBar) private var setFeedInTabBar
    @Environment(MenuHomePagerModel.self) private var pager: MenuHomePagerModel?

    @State private var visibleRows = FeedVisibleRows()
    @State private var fingerOnList = FeedFingerOnList()

    private var isOnScreen: Bool {
        isScreen || pager?.restingPage == .feed
    }

    var body: some View {
        List {
            Group {
                if let scope = section.postScope {
                    postRows(scope)
                } else {
                    wallRows()
                }
            }
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .winterListBackground(.backdrop, base: .systemBackground)
        .background(
            CommentThreadPresentationBridge(handle: commentsPresentation)
                .frame(width: 0, height: 0)
        )
        .revealsOnScrollUp($isFilterBarRevealed)
        .onScrollPhaseChange { _, phase in
            fingerOnList.isDown = phase == .tracking || phase == .interacting
        }
        .animation(.smooth, value: rowIDs)
        .overlay {
            sectionPlaceholder
        }
        .feedScreenTitle(isScreen: isScreen)
        .feedTopEdge(isCoveredByBar: isFilterBarRevealed)
        .preference(key: FeedTopEdgeCoveredKey.self, value: isFilterBarRevealed)
        .collapsibleTopFilterBar(isPresented: isFilterBarRevealed) {
            Picker("Раздел ленты", selection: $section.animation(.smooth)) {
                ForEach(FeedSection.allCases) { section in
                    Text(section.title).tag(section)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, FeedMetrics.rowInset)
            .padding(.vertical, 8)
        }
        .feedScreenToolbar(isScreen: isScreen) { actionsToolbar }
        .onAppear {
            pager?.feedActions = FeedPageActions(
                showMutedAuthors: { isShowingMuted = true },
                compose: { isComposing = true },
                addToTabBar: { setFeedInTabBar(true) }
            )
            if isOnScreen {
                for (postID, position) in visibleRows.positions {
                    store.impressions.rowAppeared(postID: postID, position: position)
                }
            }
        }
        .task(id: section) {
            await refresh(mode: .soft)
        }
        .task {
            await store.refreshMe()
        }
        .refreshable {
            await pullToRefresh()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                Task { await refresh(mode: .soft) }
            case .background:
                store.impressions.endSession()
            default:
                break
            }
        }
        .onDisappear {
            fingerOnList.isDown = false
            store.impressions.endSession()
        }
        .background {
            if let pager {
                FeedPageVisibility(pager: pager) { isOnScreen in
                    if isOnScreen {
                        for (postID, position) in visibleRows.positions {
                            store.impressions.rowAppeared(postID: postID, position: position)
                        }
                    } else {
                        store.impressions.endSession()
                    }
                }
            }
        }
        .sheet(isPresented: $isComposing) {
            FeedComposerView(store: store)
        }
        .sheet(item: $editing) { post in
            FeedComposerView(store: store, editing: post)
        }
        .sheet(isPresented: $isShowingMuted) {
            NavigationStack {
                FeedMutedAuthorsView(store: store)
            }
        }
        .sheet(item: $report) { context in
            ReportSheet(context: context) { _ in }
        }
    }

    private var rowIDs: [Int] {
        if let scope = section.postScope {
            store.posts(in: scope).map(\.id)
        } else {
            visibleWallPosts().map(\.id)
        }
    }

    @ViewBuilder
    private func postRows(_ scope: FeedScope) -> some View {
        let posts = store.posts(in: scope)
        let state = store.state(scope)
        ForEach(Array(posts.enumerated()), id: \.element.id) { position, post in
            if post.id == state.seenBoundaryPostID {
                FeedSeenBoundary()
                    .listRowSeparator(.hidden)
            }
            FeedPostRow(
                post: post,
                store: store,
                onOpen: { open(.feedPost(id: post.id, replying: false)) },
                onReply: { open(.feedPost(id: post.id, replying: post.acceptsReplies)) },
                onShowReplies: { open(.feedPost(id: post.id, replying: false)) },
                onEdit: { editing = post },
                onReport: { report = $0 }
            )
            .onScrollVisibilityChange(threshold: 0.5) { isVisible in
                if isVisible {
                    visibleRows.positions[post.id] = position
                    if isOnScreen {
                        store.impressions.rowAppeared(postID: post.id, position: position)
                    }
                } else {
                    visibleRows.positions[post.id] = nil
                    store.impressions.rowDisappeared(postID: post.id)
                }
            }
            .task {
                await store.loadMoreIfNeeded(scope, after: post.id)
            }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(post.id == posts.first?.id ? .hidden : .automatic, edges: .top)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            .alignmentGuide(.listRowSeparatorTrailing) { $0.width }
        }
        if state.isLoadingMore {
            loadingMoreRow
        }
    }

    @ViewBuilder
    private func wallRows() -> some View {
        let posts = visibleWallPosts()
        ForEach(posts) { post in
            wallRow(post)
                .listRowSeparator(post.id == posts.first?.id ? .hidden : .automatic, edges: .top)
                .task {
                    await store.loadMoreWallsIfNeeded(after: post.id)
                }
        }
        if store.walls.isLoadingMore {
            loadingMoreRow
        }
    }

    private var loadingMoreRow: some View {
        ProgressView()
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .listRowSeparator(.hidden)
    }

    @ViewBuilder
    private var sectionPlaceholder: some View {
        if let scope = section.postScope {
            let state = store.state(scope)
            if store.posts(in: scope).isEmpty {
                if !state.didLoad && state.errorMessage == nil {
                    ProgressView()
                } else {
                    emptyState(scope, state)
                }
            }
        } else if visibleWallPosts().isEmpty {
            let walls = store.walls
            if let message = walls.errorMessage {
                loadFailed(message)
            } else if !walls.didLoad {
                ProgressView()
            } else {
                ContentUnavailableView(
                    "Записей со стен пока нет",
                    systemImage: "rectangle.stack.person.crop",
                    description: Text("Здесь появятся записи, которые оставляют друг другу на стенах профилей.")
                )
            }
        }
    }

    private func pullToRefresh() async {
        let earliestEnd = ContinuousClock.now + Self.minimumRefreshDuration
        let whenReady = {
            try? await Task.sleep(until: earliestEnd)
            await fingerOnList.lifted()
        }
        let didChangeOrder = if let scope = section.postScope {
            await store.pullRefresh(scope, whenReady: whenReady)
        } else {
            await store.pullRefreshWalls(whenReady: whenReady)
        }
        if didChangeOrder {
            try? await Task.sleep(for: Self.listSettleDuration)
        }
    }

    private static let minimumRefreshDuration: Duration = .milliseconds(550)
    private static let listSettleDuration: Duration = .milliseconds(500)

    private func refresh(mode: FeedRefresh) async {
        if let scope = section.postScope {
            await store.refresh(scope, mode: mode)
        } else {
            await store.refreshWalls(mode: mode)
        }
    }

    private var isScreen: Bool {
        if case .screen = placement { return true }
        return false
    }

    @ToolbarContentBuilder
    private var actionsToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                FeedTabBarMenuItem()
                Button {
                    isShowingMuted = true
                } label: {
                    Label("Скрытые авторы", systemImage: "person.crop.circle.badge.minus")
                }
            } label: {
                Image(systemName: "ellipsis")
            }
            .accessibilityLabel("Ещё")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                isComposing = true
            } label: {
                Image(systemName: "square.and.pencil")
            }
            .accessibilityLabel("Новая запись")
        }
    }

    private func visibleWallPosts() -> [WallPost] {
        let blocked = messaging.blockedUserIds
        return store.walls.postIDs.compactMap { id in
            guard let post = wallStore.post(id: id) else { return nil }
            if blocked.contains(post.author.userID) || blocked.contains(post.ownerUserID) { return nil }
            return post
        }
    }

    private func wallRow(_ post: WallPost) -> some View {
        let item = store.wallItem(post.id)
        let viewerID = APIClient.shared.authenticatedUserId
        let isOwn = post.isAuthored(by: viewerID)
        let owner = item.flatMap { $0.owner.userID == post.author.userID ? nil : $0.owner }
        let blocked = messaging.blockedUserIds
        return WallPostCard(
            post: post,
            canReact: item?.capabilities.canReact ?? false,
            canComment: item?.capabilities.canComment ?? false,
            actions: WallPostCardActions(
                onOpenAuthor: {
                    open(.publicProfile(PublicProfileRoute(userId: post.author.userID)))
                },
                onOpenComments: {
                    commentsPresentation.present(source: WallPostThreadSource(postID: post.id), blockedUserIDs: blocked)
                },
                onReport: !isOwn && viewerID != nil ? { report = WallReport.postContext(post) } : nil,
                onMuteAuthor: !isOwn && viewerID != nil ? { store.mute(authorID: post.author.userID) } : nil,
                onOpenWallOwner: owner.map { owner in
                    { open(.publicProfile(PublicProfileRoute(userId: owner.userID))) }
                }
            ),
            wallOwner: owner,
            menuBackground: .systemBackground,
            namesOpenProfile: false
        )
        .padding(.horizontal, FeedMetrics.rowInset)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .alignmentGuide(.listRowSeparatorTrailing) { $0.width }
    }

    @ViewBuilder
    private func emptyState(_ scope: FeedScope, _ state: FeedStore.ScopeState) -> some View {
        if let message = state.errorMessage {
            loadFailed(message)
        } else {
            switch scope {
            case .following:
                ContentUnavailableView(
                    "Нет записей",
                    systemImage: "person.2",
                    description: Text("Подпишитесь на однокурсников и сообщества — их записи появятся здесь.")
                )
            case .forYou:
                ContentUnavailableView(
                    "Здесь пока пусто",
                    systemImage: "text.bubble",
                    description: Text("Напишите первым — кнопка справа вверху.")
                )
            }
        }
    }

    private func loadFailed(_ message: String) -> some View {
        ContentUnavailableView {
            Label("Лента не загрузилась", systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Повторить") {
                Task { await refresh(mode: .hard) }
            }
        }
    }
}

private struct FeedSeenBoundary: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Вы посмотрели всё новое")
                .font(.subheadline.weight(.semibold))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, FeedMetrics.rowInset)
        .padding(.vertical, 12)
        .listRowInsets(EdgeInsets())
        .accessibilityElement(children: .combine)
    }
}

private struct FeedPageVisibility: View {
    let pager: MenuHomePagerModel
    let onChange: (Bool) -> Void

    var body: some View {
        Color.clear
            .onChange(of: pager.restingPage == .feed) { _, isOnScreen in
                onChange(isOnScreen)
            }
    }
}

@MainActor
private final class FeedFingerOnList {
    private var waiters: [CheckedContinuation<Void, Never>] = []

    var isDown = false {
        didSet {
            guard !isDown else { return }
            let waiting = waiters
            waiters.removeAll()
            waiting.forEach { $0.resume() }
        }
    }

    func lifted() async {
        guard isDown else { return }
        await withCheckedContinuation { waiters.append($0) }
    }
}

struct FeedTopEdgeCoveredKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

@MainActor
private final class FeedVisibleRows {
    var positions: [Int: Int] = [:]
}

private extension View {
    @ViewBuilder
    func feedScreenTitle(isScreen: Bool) -> some View {
        if isScreen {
            navigationTitle("Лента")
                .navigationBarTitleDisplayMode(.inline)
        } else {
            self
        }
    }

    @ViewBuilder
    func feedScreenToolbar(isScreen: Bool, @ToolbarContentBuilder _ content: () -> some ToolbarContent) -> some View {
        if isScreen {
            toolbar(content: content)
        } else {
            self
        }
    }

    @ViewBuilder
    func feedTopEdge(isCoveredByBar: Bool) -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.hard, for: .top)
                .scrollEdgeEffectHidden(isCoveredByBar, for: .top)
        } else {
            self
        }
    }
}
