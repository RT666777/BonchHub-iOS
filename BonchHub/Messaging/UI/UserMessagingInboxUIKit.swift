import UIKit

@MainActor
protocol UserMessagingInboxListDelegate: AnyObject {
    func inboxList(
        _ list: UserMessagingInboxListViewController,
        didSelect item: UserMessagingListItem,
        sourceHighlight: ChatOverlaySourceHighlight?
    )
    func inboxListDidRequestRefresh(_ list: UserMessagingInboxListViewController) async
    func inboxList(_ list: UserMessagingInboxListViewController, previewFor item: UserMessagingListItem) -> UIViewController?
    func inboxList(_ list: UserMessagingInboxListViewController, menuFor item: UserMessagingListItem) -> UIMenu?
}

final class UserMessagingInboxListViewController: UIViewController {
    nonisolated private enum Section: Hashable, Sendable {
        case chats
    }

    private let tableView = UITableView(frame: .zero, style: .plain)
    private let refreshControl = UIRefreshControl()
    private let placeholderView = ChatListPlaceholderView()
    private lazy var dataSource = makeDataSource()

    private var items: [UserMessagingListItem] = []
    private var itemsById: [Int: UserMessagingListItem] = [:]
    private var isLoading = false
    private var errorMessage: String?

    weak var delegate: UserMessagingInboxListDelegate?

    var tabRootScrollView: UIScrollView? { tableView }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .clear

        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.showsVerticalScrollIndicator = false
        tableView.alwaysBounceVertical = true
        tableView.contentInsetAdjustmentBehavior = .always
        tableView.delaysContentTouches = false
        tableView.register(UserMessagingChatListCell.self, forCellReuseIdentifier: UserMessagingChatListCell.reuseIdentifier)
        tableView.delegate = self
        tableView.refreshControl = refreshControl
        refreshControl.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)

        dataSource.defaultRowAnimation = .fade

        view.addSubview(tableView)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        applyItems(animated: false)
        updatePlaceholder()
    }

    func update(
        items: [UserMessagingListItem],
        isLoading: Bool,
        errorMessage: String?
    ) {
        let uniqueItems = Self.uniqueByChat(items)
        let itemsChanged = self.items != uniqueItems
        let loadingChanged = self.isLoading != isLoading
        let errorChanged = self.errorMessage != errorMessage

        let previousItemsById = itemsById
        self.items = uniqueItems
        self.itemsById = Dictionary(uniqueKeysWithValues: uniqueItems.map { ($0.chatId, $0) })
        self.isLoading = isLoading
        self.errorMessage = errorMessage

        if refreshControl.isRefreshing && !isLoading {
            refreshControl.endRefreshing()
        }

        if itemsChanged, isViewLoaded {
            let animated = view.window != nil && !previousItemsById.isEmpty
            applyItems(animated: animated, previousItemsById: previousItemsById)
        }

        if itemsChanged || loadingChanged || errorChanged {
            updatePlaceholder()
        }
    }

    private func applyItems(animated: Bool, previousItemsById: [Int: UserMessagingListItem] = [:]) {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Int>()
        snapshot.appendSections([.chats])
        snapshot.appendItems(items.map(\.chatId), toSection: .chats)

        let changedIds = items.compactMap { item -> Int? in
            guard let previous = previousItemsById[item.chatId], previous != item else { return nil }
            return item.chatId
        }
        if !changedIds.isEmpty {
            snapshot.reconfigureItems(changedIds)
        }

        guard tableView.window != nil else {
            dataSource.applySnapshotUsingReloadData(snapshot)
            return
        }
        dataSource.apply(snapshot, animatingDifferences: animated)
    }

    private static func uniqueByChat(_ items: [UserMessagingListItem]) -> [UserMessagingListItem] {
        var seen = Set<Int>()
        return items.filter { seen.insert($0.chatId).inserted }
    }

    private func makeDataSource() -> UITableViewDiffableDataSource<Section, Int> {
        UITableViewDiffableDataSource(tableView: tableView) { [weak self] tableView, indexPath, chatId in
            let cell = tableView.dequeueReusableCell(
                withIdentifier: UserMessagingChatListCell.reuseIdentifier,
                for: indexPath
            )
            if let cell = cell as? UserMessagingChatListCell, let item = self?.itemsById[chatId] {
                cell.configure(with: item)
            }
            return cell
        }
    }

    private func updatePlaceholder() {
        guard isViewLoaded else { return }

        if isLoading && items.isEmpty {
            let loadingView = UIActivityIndicatorView(style: .large)
            loadingView.color = .systemGray2
            loadingView.startAnimating()
            tableView.backgroundView = loadingView
            return
        }

        if items.isEmpty {
            let message = errorMessage ?? "Нет диалогов"
            let buttonTitle = errorMessage == nil ? nil : "Обновить"
            placeholderView.configure(
                iconName: "bubble.left.and.bubble.right.fill",
                title: message,
                subtitle: errorMessage == nil ? "Откройте публичный профиль пользователя и нажмите «Написать»." : nil,
                actionTitle: buttonTitle
            ) { [weak self] in
                guard let self else { return }
                Task { await self.delegate?.inboxListDidRequestRefresh(self) }
            }
            tableView.backgroundView = placeholderView
            return
        }

        tableView.backgroundView = nil
    }

    @objc
    private func handleRefresh() {
        Task { [weak self] in
            guard let self else { return }
            await delegate?.inboxListDidRequestRefresh(self)
            refreshControl.endRefreshing()
        }
    }

    private func openChat(_ chatId: Int) {
        guard let item = itemsById[chatId] else { return }
        delegate?.inboxList(self, didSelect: item, sourceHighlight: sourceHighlight(forChat: chatId))
    }

    private func sourceHighlight(forChat chatId: Int) -> ChatOverlaySourceHighlight? {
        guard let indexPath = dataSource.indexPath(for: chatId),
              let cell = tableView.cellForRow(at: indexPath) as? UserMessagingChatListCell,
              let snapshots = cell.transitionSnapshots() else {
            return nil
        }
        return ChatOverlaySourceHighlight(
            normalView: snapshots.normal,
            highlightedView: snapshots.highlighted,
            frameInWindow: cell.convert(cell.bounds, to: nil)
        )
    }

    private func chatCell(for configuration: UIContextMenuConfiguration) -> UserMessagingChatListCell? {
        guard let chatId = (configuration.identifier as? NSNumber)?.intValue,
              let indexPath = dataSource.indexPath(for: chatId) else {
            return nil
        }
        return tableView.cellForRow(at: indexPath) as? UserMessagingChatListCell
    }

    private func targetedPreview(for cell: UserMessagingChatListCell) -> UITargetedPreview {
        let parameters = UIPreviewParameters()
        parameters.backgroundColor = ChatPalette.chatBackground
        parameters.visiblePath = UIBezierPath(roundedRect: cell.bounds, cornerRadius: 16)
        return UITargetedPreview(view: cell, parameters: parameters)
    }
}

extension UserMessagingInboxListViewController: UITableViewDelegate {
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        guard let chatId = dataSource.itemIdentifier(for: indexPath) else { return }
        openChat(chatId)
    }

    func tableView(
        _ tableView: UITableView,
        contextMenuConfigurationForRowAt indexPath: IndexPath,
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let chatId = dataSource.itemIdentifier(for: indexPath) else { return nil }

        return UIContextMenuConfiguration(
            identifier: NSNumber(value: chatId),
            previewProvider: { [weak self] in
                guard let self, let item = self.itemsById[chatId] else { return nil }
                return self.delegate?.inboxList(self, previewFor: item)
            },
            actionProvider: { [weak self] _ in
                guard let self, let item = self.itemsById[chatId] else { return nil }
                return self.delegate?.inboxList(self, menuFor: item)
            }
        )
    }

    func tableView(
        _ tableView: UITableView,
        previewForHighlightingContextMenuWithConfiguration configuration: UIContextMenuConfiguration
    ) -> UITargetedPreview? {
        guard let cell = chatCell(for: configuration) else { return nil }
        cell.cancelTouchHighlight()
        return targetedPreview(for: cell)
    }

    func tableView(
        _ tableView: UITableView,
        previewForDismissingContextMenuWithConfiguration configuration: UIContextMenuConfiguration
    ) -> UITargetedPreview? {
        chatCell(for: configuration).map(targetedPreview(for:))
    }

    func tableView(
        _ tableView: UITableView,
        willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration,
        animator: UIContextMenuInteractionCommitAnimating
    ) {
        guard let chatId = (configuration.identifier as? NSNumber)?.intValue else { return }
        animator.preferredCommitStyle = .dismiss
        animator.addCompletion { [weak self] in
            self?.openChat(chatId)
        }
    }
}
