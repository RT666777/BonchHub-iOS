import SwiftUI
import UIKit

@MainActor
final class PublicUsersDirectoryViewController: UIViewController {
    nonisolated struct State: Equatable {
        var users: [PublicUserResponse] = []
        var onlineUsers: [PublicUserResponse] = []
        var isLoadingFirstPage = false
        var isLoadingMore = false
        var hasLoadedOnce = false
        var errorMessage: String?
        var searchText = ""
    }

    var onSelectUser: ((PublicUserResponse) -> Void)?
    var onRowAppear: ((PublicUserResponse) -> Void)?
    var onRefresh: (() async -> Void)?

    var statusDetailPresenter: StatusDetailPresenter?

    nonisolated private enum ListSection: Int, Hashable {
        case rail
        case notice
        case directory
    }

    nonisolated private enum ListItem: Hashable {
        case rail
        case notice(String)
        case placeholder(PublicUsersPlaceholderRow.Kind)
        case user(String)
        case loadingMore
    }

    private lazy var collectionView = makeCollectionView()
    private var dataSource: UICollectionViewDiffableDataSource<ListSection, ListItem>!
    private let railBlock = OnlineRailBlockView()
    private let refreshControl = UIRefreshControl()

    private static let minimumRefreshDuration: Duration = .milliseconds(550)

    private var state = State()
    private var incomingState = State()
    private var isOnScreen = false
    private var fingerLiftWaiters: [CheckedContinuation<Void, Never>] = []
    private var renderedSections: [ListSection] = []
    private var renderedUsers: [String: PublicUserResponse] = [:]
    private var renderedSearchText = ""
    private var isRailArriving = false
    private var refreshTask: Task<Void, Never>?

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .systemGroupedBackground
        WinterBackdropView.install(in: view, mood: .quiet, base: .systemGroupedBackground)
        collectionView.frame = view.bounds
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(collectionView)
        dataSource = makeDataSource()

        railBlock.rail.onSelect = { [weak self] user in
            self?.onSelectUser?(user)
        }

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in
            self.collectionView.collectionViewLayout.invalidateLayout()
        }

        refreshControl.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)
        collectionView.refreshControl = refreshControl

        state = incomingState
        if !state.onlineUsers.isEmpty {
            railBlock.rail.apply(state.onlineUsers, animated: false)
        }
        applySnapshot(animated: false)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        deselectRowAlongsideTransition(animated: animated)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isOnScreen = true
        renderIfPossible()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isOnScreen = false
        resumeFingerLiftWaiters()
    }

    func apply(state newState: State) {
        incomingState = newState

        guard isViewLoaded else { return }
        renderIfPossible()
    }

    private var canRender: Bool {
        isOnScreen && refreshTask == nil
    }

    private func renderIfPossible() {
        guard canRender else { return }
        render(animated: true)
    }

    private func render(animated: Bool, completion: (() -> Void)? = nil) {
        let previous = state
        state = incomingState
        guard previous != state else {
            completion?()
            return
        }

        let listChanged = previous.users != state.users
            || previous.isLoadingFirstPage != state.isLoadingFirstPage
            || previous.isLoadingMore != state.isLoadingMore
            || previous.hasLoadedOnce != state.hasLoadedOnce
            || previous.errorMessage != state.errorMessage
            || previous.searchText != state.searchText
        let railInputsChanged = previous.onlineUsers != state.onlineUsers
            || previous.searchText != state.searchText
            || previous.users.isEmpty != state.users.isEmpty

        let wasRailVisible = isRailShown
        let willRailBeVisible = showsRail

        if railInputsChanged, willRailBeVisible {
            railBlock.rail.apply(
                state.onlineUsers,
                animated: animated && wasRailVisible
            )
        }

        let railVisibilityChanged = wasRailVisible != willRailBeVisible
        guard listChanged || railVisibilityChanged else {
            completion?()
            return
        }

        let animatesList = previous.hasLoadedOnce && state.hasLoadedOnce
        applySnapshot(animated: animated && (listChanged ? animatesList : true)) { [weak self] in
            if let self, wasRailVisible, !isRailShown {
                railBlock.rail.apply([], animated: false)
            }
            completion?()
        }
    }

    private var showsRail: Bool {
        let isSearching = !state.searchText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty
        return !state.onlineUsers.isEmpty && !state.users.isEmpty && !isSearching
    }

    private var isRailShown: Bool {
        renderedSections.contains(.rail)
    }

    private func makeCollectionView() -> UICollectionView {
        let layout = UICollectionViewCompositionalLayout { [weak self] index, environment in
            let section = self?.renderedSections.indices.contains(index) == true
                ? self?.renderedSections[index]
                : nil

            if section == .rail, let self {
                let width = environment.container.contentSize.width
                return OnlineRailSection.layoutSection(height: railBlock.height(forWidth: width))
            }

            var configuration = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
            configuration.backgroundColor = .clear
            configuration.headerMode = (section ?? .directory) == .directory ? .supplementary : .none
            return NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
        }
        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.keyboardDismissMode = .onDrag
        return collectionView
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<ListSection, ListItem> {
        let railCell = UICollectionView.CellRegistration<OnlineRailHostCell, ListItem> {
            [weak self] cell, _, _ in
            guard let self else { return }
            cell.host(railBlock)

            if isRailArriving {
                OnlineRailSection.prepareEntrance(
                    railBlock,
                    height: railBlock.height(forWidth: cell.bounds.width)
                )
            } else {
                OnlineRailSection.settle(railBlock)
            }
        }

        let userCell = UICollectionView.CellRegistration<UICollectionViewListCell, String> {
            [weak self] cell, _, userID in
            guard let self, let user = user(withID: userID) else { return }
            let presenter = statusDetailPresenter
            let query = self.state.searchText
            cell.contentConfiguration = UIHostingConfiguration {
                PublicUserRow(user: user, searchQuery: query)
                    .environment(\.statusDetailPresenter, presenter)
            }
            cell.accessories = [.disclosureIndicator()]
        }

        let placeholderCell = UICollectionView.CellRegistration<
            UICollectionViewListCell, PublicUsersPlaceholderRow.Kind
        > { cell, _, kind in
            cell.contentConfiguration = UIHostingConfiguration {
                PublicUsersPlaceholderRow(kind: kind)
            }
            cell.accessories = []
        }

        let noticeCell = UICollectionView.CellRegistration<UICollectionViewListCell, String> {
            cell, _, message in
            var content = UIListContentConfiguration.cell()
            content.text = message
            content.textProperties.font = .preferredFont(forTextStyle: .subheadline)
            content.textProperties.color = .secondaryLabel
            content.textProperties.numberOfLines = 0
            content.image = UIImage(systemName: "wifi.exclamationmark")
            content.imageProperties.tintColor = .secondaryLabel
            cell.contentConfiguration = content
            cell.accessories = []
        }

        let dataSource = UICollectionViewDiffableDataSource<ListSection, ListItem>(
            collectionView: collectionView
        ) { collectionView, indexPath, item in
            switch item {
            case .rail:
                return collectionView.dequeueConfiguredReusableCell(
                    using: railCell, for: indexPath, item: item
                )
            case let .notice(message):
                return collectionView.dequeueConfiguredReusableCell(
                    using: noticeCell, for: indexPath, item: message
                )
            case let .placeholder(kind):
                return collectionView.dequeueConfiguredReusableCell(
                    using: placeholderCell, for: indexPath, item: kind
                )
            case let .user(userID):
                return collectionView.dequeueConfiguredReusableCell(
                    using: userCell, for: indexPath, item: userID
                )
            case .loadingMore:
                return collectionView.dequeueConfiguredReusableCell(
                    using: placeholderCell, for: indexPath, item: .loading
                )
            }
        }

        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { view, _, _ in
            var content = UIListContentConfiguration.header()
            content.text = "Все профили"
            view.contentConfiguration = content
        }

        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }

        return dataSource
    }

    private func applySnapshot(animated: Bool, completion: (() -> Void)? = nil) {
        var snapshot = NSDiffableDataSourceSnapshot<ListSection, ListItem>()

        if showsRail {
            snapshot.appendSections([.rail])
            snapshot.appendItems([.rail], toSection: .rail)
        }

        if let message = state.errorMessage, !state.users.isEmpty {
            snapshot.appendSections([.notice])
            snapshot.appendItems([.notice(message)], toSection: .notice)
        }

        snapshot.appendSections([.directory])
        if let placeholder = placeholderKind {
            snapshot.appendItems([.placeholder(placeholder)], toSection: .directory)
        } else {
            var seen = Set<String>()
            let rows = state.users
                .filter { seen.insert($0.userId).inserted }
                .map { ListItem.user($0.userId) }
            snapshot.appendItems(rows, toSection: .directory)
            if state.isLoadingMore {
                snapshot.appendItems([.loadingMore], toSection: .directory)
            }
        }

        let wasShown = Set(dataSource.snapshot().itemIdentifiers)
        renderedSections = snapshot.sectionIdentifiers

        let previousUsers = renderedUsers
        let searchTextChanged = renderedSearchText != state.searchText
        renderedUsers = Dictionary(
            state.users.map { ($0.userId, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        renderedSearchText = state.searchText
        let reconfigured = snapshot.itemIdentifiers.filter { item in
            guard case let .user(userID) = item, wasShown.contains(item) else { return false }
            return searchTextChanged || previousUsers[userID] != renderedUsers[userID]
        }
        if !reconfigured.isEmpty {
            snapshot.reconfigureItems(reconfigured)
        }

        let isArriving = showsRail && !wasShown.contains(.rail)
        let isLeaving = !showsRail && wasShown.contains(.rail)
        let animated = animated && !PresenceMotion.isMuted

        guard animated else {
            isRailArriving = false
            dataSource.apply(snapshot, animatingDifferences: false) { [weak self] in
                if let self, !showsRail, railBlock.superview != nil {
                    railBlock.removeFromSuperview()
                }
                completion?()
            }
            return
        }

        isRailArriving = isArriving
        PresenceMotion.run({ [self] in
            dataSource.apply(snapshot, animatingDifferences: true)
            if isArriving {
                OnlineRailSection.finishEntrance(railBlock)
            }
            if isLeaving {
                OnlineRailSection.startExit(
                    railBlock,
                    height: railBlock.height(forWidth: collectionView.bounds.width)
                )
            }
        }, completion: { [weak self] in
            self?.reconcileAfterApply()
            completion?()
        })
        isRailArriving = false
    }

    private func reconcileAfterApply() {
        if isRailShown != showsRail {
            applySnapshot(animated: false)
            return
        }
        if !showsRail, railBlock.superview != nil {
            railBlock.removeFromSuperview()
        }
    }

    private var placeholderKind: PublicUsersPlaceholderRow.Kind? {
        guard state.users.isEmpty else { return nil }

        if state.isLoadingFirstPage, !state.hasLoadedOnce {
            return .loading
        }
        if let message = state.errorMessage {
            return .error(message)
        }
        let query = state.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            return .emptySearch(query)
        }
        return .empty
    }

    private func user(withID userID: String) -> PublicUserResponse? {
        renderedUsers[userID]
    }

    @objc private func handleRefresh() {
        guard refreshTask == nil else { return }
        refreshTask = Task { [weak self] in
            let startedAt = ContinuousClock.now
            await self?.onRefresh?()
            let elapsed = startedAt.duration(to: .now)
            if elapsed < Self.minimumRefreshDuration {
                try? await Task.sleep(for: Self.minimumRefreshDuration - elapsed)
            }
            await self?.waitUntilFingerLifts()
            self?.finishRefresh()
        }
    }

    private func finishRefresh() {
        guard isOnScreen else {
            refreshControl.endRefreshing()
            refreshTask = nil
            return
        }

        render(animated: true) { [weak self] in
            guard let self else { return }
            refreshControl.endRefreshing()
            refreshTask = nil
            renderIfPossible()
        }
    }

    private func waitUntilFingerLifts() async {
        guard collectionView.isDragging else { return }
        await withCheckedContinuation { fingerLiftWaiters.append($0) }
    }

    private func resumeFingerLiftWaiters() {
        let waiters = fingerLiftWaiters
        fingerLiftWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }

    private func deselectRowAlongsideTransition(animated: Bool) {
        guard let selected = collectionView.indexPathsForSelectedItems, !selected.isEmpty else { return }

        guard let coordinator = transitionCoordinator else {
            selected.forEach { collectionView.deselectItem(at: $0, animated: animated) }
            return
        }

        coordinator.animate { [weak self] _ in
            selected.forEach { self?.collectionView.deselectItem(at: $0, animated: true) }
        } completion: { [weak self] context in
            guard context.isCancelled, let self else { return }
            selected.forEach {
                self.collectionView.selectItem(at: $0, animated: false, scrollPosition: [])
            }
        }
    }
}

extension PublicUsersDirectoryViewController: UICollectionViewDelegate {
    func collectionView(
        _ collectionView: UICollectionView,
        shouldSelectItemAt indexPath: IndexPath
    ) -> Bool {
        dataSource.itemIdentifier(for: indexPath) != .rail
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard
            case let .user(userID) = dataSource.itemIdentifier(for: indexPath),
            let user = user(withID: userID)
        else {
            collectionView.deselectItem(at: indexPath, animated: true)
            return
        }
        onSelectUser?(user)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        resumeFingerLiftWaiters()
    }

    func collectionView(
        _ collectionView: UICollectionView,
        willDisplay cell: UICollectionViewCell,
        forItemAt indexPath: IndexPath
    ) {
        if dataSource.itemIdentifier(for: indexPath) == .rail {
            (cell as? OnlineRailHostCell)?.host(railBlock)
            if !isRailArriving {
                OnlineRailSection.settle(railBlock)
            }
            return
        }

        guard
            case let .user(userID) = dataSource.itemIdentifier(for: indexPath),
            let user = user(withID: userID)
        else { return }
        onRowAppear?(user)
    }
}
