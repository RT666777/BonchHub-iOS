import Combine
import SwiftUI
import UIKit

final class GroupFilesViewController: UIViewController {
    private let viewModel = GroupFilesViewModel()
    private let previewStore = GroupFilePreviewStore()
    private var cancellables = Set<AnyCancellable>()

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let searchController = UISearchController(searchResultsController: nil)
    private let refreshControl = UIRefreshControl()
    private lazy var dataSource = makeDataSource()

    private let staleNoticeView = GroupFilesNoticeView(style: .header)
    private let summaryNoticeView = GroupFilesNoticeView(style: .footer)

    private lazy var filterItem: UIBarButtonItem = {
        let item = UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"), menu: nil)
        item.accessibilityLabel = "Сортировка и фильтры"
        return item
    }()

    private static let teachersSectionID = "teachers"

    private enum Layout {
        static let estimatedRowHeight: CGFloat = 96
        static let noticeAnimationDuration: TimeInterval = 0.3
        static let minimumRefreshDuration: TimeInterval = 0.4
    }

    private var itemsByID: [String: GroupFileItem] = [:]
    private var continuationIDs: Set<String> = []
    private var expandedEntryIDs: Set<String> = []
    private let messageTransition = GroupFileMessageTransition()
    private var messageOffsetPlan: (from: CGFloat, to: CGFloat)?
    private var selectingItemID: String?
    private var pendingSelectionItemID: String?
    private var isContextMenuVisible = false
    private var afterContextMenu: (() -> Void)?
    private lazy var selectionDismissTap: UITapGestureRecognizer = {
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleSelectionDismissTap))
        recognizer.delegate = self
        return recognizer
    }()
    private var renderedGrouping: GroupFilesGrouping?
    private var renderedSearchText = ""
    private var renderedEmptyState: EmptyState = .none
    private var renderedFilterState: FilterState?
    private var suggestionsByID: [String: GroupFileSenderSuggestion] = [:]
    private var noticeState = NoticeState()
    private var noticeLayoutWidth: CGFloat = 0
    private var rowHeightCache: [String: CGFloat] = [:]
    private var previewLoadingItemID: String?
    private var hasRenderedContentOnce = false
    private var isOnScreen = false

    private var needsStateUpdate = false
    private var needsPreviewUpdate = false
    private var isUIUpdateScheduled = false
    private var refreshTask: Task<Void, Never>?
    private weak var presentedPreview: UIViewController?

    init(senderFilter: GroupFileSenderFilter? = nil) {
        super.init(nibName: nil, bundle: nil)
        viewModel.senderFilter = senderFilter
        hidesBottomBarWhenPushed = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        title = "Файлы группы"
        navigationItem.largeTitleDisplayMode = .always
        navigationItem.rightBarButtonItem = filterItem

        configureTableView()
        configureMessageTransition()
        setContentScrollView(tableView, for: .top)
        configureSearch()
        observeTraitChanges()
        bind()

        applyState()

        Task { await viewModel.loadInitialData() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        viewModel.loadTeacherDirectoryIfNeeded()
        isOnScreen = true
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isOnScreen = false
        messageTransition.finish()
        guard isMovingFromParent else { return }
        previewStore.cancel()
        refreshTask?.cancel()
        refreshTask = nil
        refreshControl.endRefreshing()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard tableView.bounds.width != noticeLayoutWidth else { return }
        rowHeightCache.removeAll()
        layoutNotices(animated: false)
    }

    private func observeTraitChanges() {
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: GroupFilesViewController, _) in
            controller.rowHeightCache.removeAll()
            controller.layoutNotices(animated: false)
        }
    }

    private func configureTableView() {
        tableView.dataSource = dataSource
        tableView.delegate = self
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = Layout.estimatedRowHeight
        tableView.keyboardDismissMode = .onDrag
        tableView.register(GroupFileCell.self, forCellReuseIdentifier: GroupFileCell.reuseID)
        tableView.register(GroupFileSenderCell.self, forCellReuseIdentifier: GroupFileSenderCell.reuseID)
        tableView.addGestureRecognizer(selectionDismissTap)

        view.addSubview(tableView)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        refreshControl.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)
        tableView.refreshControl = refreshControl
    }

    private func configureSearch() {
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        searchController.hidesNavigationBarDuringPresentation = false
        searchController.searchBar.placeholder = "Поиск по файлам"
        if let senderFilter = viewModel.senderFilter {
            searchController.searchBar.searchTextField.tokens = [Self.token(for: senderFilter)]
        }
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
    }

    private final class DataSource: UITableViewDiffableDataSource<String, String> {
        var titleBySectionID: [String: String] = [:]

        override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
            guard let id = sectionIdentifier(for: section) else { return nil }
            return titleBySectionID[id]
        }
    }

    private func makeDataSource() -> DataSource {
        let source = DataSource(tableView: tableView) { [weak self] tableView, indexPath, itemID in
            if let suggestion = self?.suggestionsByID[itemID] {
                let cell = tableView.dequeueReusableCell(withIdentifier: GroupFileSenderCell.reuseID, for: indexPath)
                (cell as? GroupFileSenderCell)?.configure(with: suggestion)
                return cell
            }
            let cell = tableView.dequeueReusableCell(withIdentifier: GroupFileCell.reuseID, for: indexPath)
            guard let self, let cell = cell as? GroupFileCell, let item = itemsByID[itemID] else { return cell }
            cell.configure(
                with: item,
                isLoading: previewStore.loadingItemID == itemID,
                grouping: viewModel.grouping,
                presentation: presentation(for: item)
            )
            cell.onToggleMessage = { [weak self] in self?.toggleMessage(of: itemID) }
            cell.onOpenLink = { [weak self] url in self?.openLink(url, from: itemID) }
            return cell
        }
        source.defaultRowAnimation = .fade
        return source
    }

    private func bind() {
        viewModel.objectWillChange
            .sink { [weak self] in self?.setNeedsStateUpdate() }
            .store(in: &cancellables)

        previewStore.objectWillChange
            .sink { [weak self] in self?.setNeedsPreviewUpdate() }
            .store(in: &cancellables)
    }

    private func setNeedsStateUpdate() {
        needsStateUpdate = true
        scheduleUIUpdate()
    }

    private func setNeedsPreviewUpdate() {
        needsPreviewUpdate = true
        scheduleUIUpdate()
    }

    private func scheduleUIUpdate() {
        guard !isUIUpdateScheduled else { return }
        isUIUpdateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            isUIUpdateScheduled = false
            applyPendingStateUpdate()
            applyPendingPreviewUpdate()
        }
    }

    private func applyPendingStateUpdate() {
        guard needsStateUpdate else { return }
        needsStateUpdate = false
        applyState()
    }

    private func applyPendingPreviewUpdate() {
        guard needsPreviewUpdate else { return }
        needsPreviewUpdate = false
        reconfigureLoadingRows()
        syncPreviewPresentation()
        presentErrorIfNeeded()
    }

    private func applyState() {
        applySnapshot()
        updateFilterItem()
        updateNotices()
        updateEmptyState()
    }

    private func applySnapshot() {
        var snapshot = NSDiffableDataSourceSnapshot<String, String>()
        var titles: [String: String] = [:]
        var items: [String: GroupFileItem] = [:]
        var suggestions: [String: GroupFileSenderSuggestion] = [:]
        var continuations = Set<String>()

        if !viewModel.senderSuggestions.isEmpty {
            snapshot.appendSections([Self.teachersSectionID])
            snapshot.appendItems(viewModel.senderSuggestions.map(\.id), toSection: Self.teachersSectionID)
            titles[Self.teachersSectionID] = "Преподаватели"
            for suggestion in viewModel.senderSuggestions { suggestions[suggestion.id] = suggestion }
        }

        for section in viewModel.sections {
            snapshot.appendSections([section.id])
            snapshot.appendItems(section.items.map(\.id), toSection: section.id)
            if let title = section.title { titles[section.id] = title }
            for item in section.items { items[item.id] = item }
            continuations.formUnion(GroupFilesOrganizer.continuationIDs(in: section))
        }

        let previous = dataSource.snapshot()
        let structureChanged = previous.sectionIdentifiers != snapshot.sectionIdentifiers
            || previous.sectionIdentifiers.contains { previous.itemIdentifiers(inSection: $0) != snapshot.itemIdentifiers(inSection: $0) }

        let groupingChanged = renderedGrouping != viewModel.grouping
        let changedIDs = groupingChanged
            ? snapshot.itemIdentifiers
            : snapshot.itemIdentifiers.filter {
                itemsByID[$0] != items[$0]
                    || suggestionsByID[$0] != suggestions[$0]
                    || continuationIDs.contains($0) != continuations.contains($0)
            }
        let reconfiguredIDs = changedIDs.filter { previous.indexOfItem($0) != nil }

        let searchChanged = renderedSearchText != viewModel.searchText

        itemsByID = items
        suggestionsByID = suggestions
        continuationIDs = continuations
        renderedGrouping = viewModel.grouping
        renderedSearchText = viewModel.searchText
        dataSource.titleBySectionID = titles

        for id in changedIDs { rowHeightCache[id] = nil }

        guard structureChanged || !reconfiguredIDs.isEmpty else { return }

        if !reconfiguredIDs.isEmpty {
            snapshot.reconfigureItems(reconfiguredIDs)
        }

        let animated = structureChanged && hasRenderedContentOnce && isOnScreen && !searchChanged
        hasRenderedContentOnce = true

        if structureChanged {
            rowHeightCache = rowHeightCache.filter { items[$0.key] != nil || suggestions[$0.key] != nil }
        }
        dataSource.apply(snapshot, animatingDifferences: animated)
    }

    private struct FilterState: Equatable {
        let sort: GroupFilesSort
        let grouping: GroupFilesGrouping
        let kind: FileKind?
        let availableKinds: [FileKind]
        let isEmpty: Bool
    }

    private func updateFilterItem() {
        let state = FilterState(
            sort: viewModel.sort,
            grouping: viewModel.grouping,
            kind: viewModel.kindFilter,
            availableKinds: viewModel.availableKinds,
            isEmpty: viewModel.isEmpty
        )
        guard state != renderedFilterState else { return }
        renderedFilterState = state

        filterItem.image = UIImage(systemName: viewModel.isFiltering
            ? "line.3.horizontal.decrease.circle.fill"
            : "ellipsis.circle")
        filterItem.isEnabled = !state.isEmpty
        filterItem.menu = makeFilterMenu()
    }

    private func makeFilterMenu() -> UIMenu {
        var children: [UIMenuElement] = [makeSortMenu(), makeGroupingMenu()]
        if viewModel.availableKinds.count > 1 {
            children.append(makeKindMenu())
        }
        return UIMenu(children: children)
    }

    private func makeSortMenu() -> UIMenu {
        let actions = GroupFilesSort.allCases.map { option in
            menuAction(option.title, option.symbolName, isOn: viewModel.sort == option) {
                [weak self] in self?.viewModel.sort = option
            }
        }
        return UIMenu(title: "Сортировка", image: UIImage(systemName: "arrow.up.arrow.down"), children: actions)
    }

    private func makeGroupingMenu() -> UIMenu {
        let actions = GroupFilesGrouping.allCases.map { option in
            menuAction(option.title, option.symbolName, isOn: viewModel.grouping == option) {
                [weak self] in self?.viewModel.grouping = option
            }
        }
        return UIMenu(title: "Группировка", image: UIImage(systemName: "rectangle.3.group"), children: actions)
    }

    private func makeKindMenu() -> UIMenu {
        var actions = [menuAction("Все типы", nil, isOn: viewModel.kindFilter == nil) {
            [weak self] in self?.viewModel.kindFilter = nil
        }]
        actions += viewModel.availableKinds.map { kind in
            menuAction(kind.title, kind.symbolName, isOn: viewModel.kindFilter == kind) {
                [weak self] in self?.viewModel.kindFilter = kind
            }
        }
        return UIMenu(title: "Тип файла", image: UIImage(systemName: "line.3.horizontal.decrease.circle"), children: actions)
    }

    private func menuAction(_ title: String, _ symbol: String?, isOn: Bool, handler: @escaping () -> Void) -> UIAction {
        let image = symbol.flatMap { UIImage(systemName: $0) }
        let action = UIAction(title: title, image: image, state: isOn ? .on : .off) { _ in handler() }
        action.keepingVisibleImage()
        return action
    }

    private struct NoticeState: Equatable {
        var header: String?
        var footer: String?
    }

    private func updateNotices() {
        let next = NoticeState(
            header: viewModel.isEmpty ? nil : viewModel.staleMessage,
            footer: viewModel.sections.isEmpty ? nil : viewModel.summaryText
        )
        guard next != noticeState else { return }
        noticeState = next
        layoutNotices(animated: isOnScreen)
    }

    private func layoutNotices(animated: Bool) {
        let width = tableView.bounds.width
        guard width > 0 else { return }
        noticeLayoutWidth = width

        syncFooterNotice(width: width)
        syncHeaderNotice(width: width, animated: animated)
    }

    private func syncFooterNotice(width: CGFloat) {
        guard let text = noticeState.footer else {
            if tableView.tableFooterView != nil { tableView.tableFooterView = nil }
            return
        }

        summaryNoticeView.update(text: text, systemImage: nil)
        let size = CGSize(width: width, height: summaryNoticeView.fittingHeight(width: width))
        guard tableView.tableFooterView !== summaryNoticeView || summaryNoticeView.frame.size != size else { return }
        summaryNoticeView.frame = CGRect(origin: .zero, size: size)
        tableView.tableFooterView = summaryNoticeView
    }

    private func syncHeaderNotice(width: CGFloat, animated: Bool) {
        guard let text = noticeState.header else {
            guard tableView.tableHeaderView === staleNoticeView else { return }
            setHeaderNoticeHeight(0, width: width, animated: animated) { [weak self] in
                guard let self, noticeState.header == nil else { return }
                tableView.tableHeaderView = nil
            }
            return
        }

        staleNoticeView.update(text: text, systemImage: "wifi.exclamationmark")
        let height = staleNoticeView.fittingHeight(width: width)

        if tableView.tableHeaderView !== staleNoticeView {
            staleNoticeView.frame = CGRect(x: 0, y: 0, width: width, height: animated ? 0 : height)
            tableView.tableHeaderView = staleNoticeView
        }

        guard staleNoticeView.frame.size != CGSize(width: width, height: height) else { return }
        setHeaderNoticeHeight(height, width: width, animated: animated, completion: nil)
    }

    private func setHeaderNoticeHeight(
        _ height: CGFloat,
        width: CGFloat,
        animated: Bool,
        completion: (() -> Void)?
    ) {
        let apply = { [staleNoticeView, tableView] in
            staleNoticeView.frame.size = CGSize(width: width, height: height)
            tableView.tableHeaderView = staleNoticeView
            tableView.layoutIfNeeded()
        }

        guard animated else {
            apply()
            completion?()
            return
        }

        UIView.animate(
            withDuration: Layout.noticeAnimationDuration,
            delay: 0,
            options: [.curveEaseInOut, .beginFromCurrentState],
            animations: apply,
            completion: { _ in completion?() }
        )
    }

    private enum EmptyState: Equatable {
        case none
        case loading
        case failed(String)
        case empty
        case searchMissed(String)
        case filterMissed
        case senderMissed(String)
    }

    private func updateEmptyState() {
        let state = currentEmptyState()
        guard state != renderedEmptyState else { return }
        renderedEmptyState = state
        setNeedsUpdateContentUnavailableConfiguration()
    }

    private func currentEmptyState() -> EmptyState {
        if viewModel.isEmpty {
            if viewModel.isLoading { return .loading }
            if let errorMessage = viewModel.errorMessage { return .failed(errorMessage) }
            return .empty
        }

        guard viewModel.isNarrowedToNothing else { return .none }
        if viewModel.isSearching { return .searchMissed(viewModel.searchText) }
        if viewModel.isFiltering { return .filterMissed }
        if let senderFilter = viewModel.senderFilter { return .senderMissed(senderFilter.title) }
        return .none
    }

    override func updateContentUnavailableConfiguration(using state: UIContentUnavailableConfigurationState) {
        contentUnavailableConfiguration = makeContentUnavailableConfiguration(for: renderedEmptyState)
    }

    private func makeContentUnavailableConfiguration(for state: EmptyState) -> UIContentUnavailableConfiguration? {
        switch state {
        case .none:
            return nil

        case .loading:
            return .loading()

        case .failed(let message):
            var config = UIContentUnavailableConfiguration.empty()
            config.image = UIImage(systemName: "folder.badge.questionmark")
            config.text = "Файлы недоступны"
            config.secondaryText = message
            var button = UIButton.Configuration.borderedProminent()
            button.title = "Повторить"
            config.button = button
            config.buttonProperties.primaryAction = UIAction { [weak self] _ in
                Task { await self?.viewModel.load(trigger: .initial) }
            }
            return config

        case .empty:
            var config = UIContentUnavailableConfiguration.empty()
            config.image = UIImage(systemName: "folder")
            config.text = "Файлов пока нет"
            config.secondaryText = "Здесь появятся материалы, которые преподаватели присылают вашей группе."
            return config

        case .searchMissed(let query):
            var config = UIContentUnavailableConfiguration.search()
            config.text = "Ничего не найдено"
            config.secondaryText = "Файлов по запросу «\(query)» нет."
            return config

        case .filterMissed:
            var config = UIContentUnavailableConfiguration.empty()
            config.image = UIImage(systemName: "line.3.horizontal.decrease.circle")
            config.text = "Ничего не подошло"
            config.secondaryText = "Файлов выбранного типа в списке нет."
            var button = UIButton.Configuration.bordered()
            button.title = "Показать все"
            config.button = button
            config.buttonProperties.primaryAction = UIAction { [weak self] _ in
                self?.viewModel.resetFilters()
            }
            return config

        case .senderMissed(let name):
            var config = UIContentUnavailableConfiguration.empty()
            config.image = UIImage(systemName: "person.crop.circle.badge.questionmark")
            config.text = name
            config.secondaryText = "Этот преподаватель ещё не присылал файлы вашей группе."
            var button = UIButton.Configuration.bordered()
            button.title = "Все файлы группы"
            config.button = button
            config.buttonProperties.primaryAction = UIAction { [weak self] _ in
                self?.clearSenderFilter()
            }
            return config
        }
    }

    @objc
    private func handleRefresh() {
        guard refreshTask == nil else { return }

        refreshTask = Task { [weak self] in
            guard let self else { return }
            let startedAt = Date()
            await viewModel.load(trigger: .pullToRefresh)
            await Self.keepSpinnerVisible(since: startedAt)
            finishRefresh()
        }
    }

    private static func keepSpinnerVisible(since start: Date) async {
        let elapsed = Date().timeIntervalSince(start)
        guard elapsed < Layout.minimumRefreshDuration else { return }
        try? await Task.sleep(for: .seconds(Layout.minimumRefreshDuration - elapsed))
    }

    private func finishRefresh() {
        refreshTask = nil
        applyPendingStateUpdate()
        guard refreshControl.isRefreshing else { return }
        refreshControl.endRefreshing()
    }

    private func reconfigureLoadingRows() {
        let current = previewStore.loadingItemID
        guard current != previewLoadingItemID else { return }

        let changedIDs = [previewLoadingItemID, current].compactMap { $0 }
        previewLoadingItemID = current

        var snapshot = dataSource.snapshot()
        let present = changedIDs.filter { snapshot.indexOfItem($0) != nil }
        guard !present.isEmpty else { return }
        snapshot.reconfigureItems(present)
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private func syncPreviewPresentation() {
        if let file = previewStore.previewedFile {
            guard presentedPreview == nil else { return }
            let host = UIHostingController(rootView: QuickLookPreview(file: file) { [weak self] in
                self?.previewStore.previewedFile = nil
            })
            host.modalPresentationStyle = .fullScreen
            presentedPreview = host
            present(host, animated: true)
        } else if let presentedPreview {
            presentedPreview.dismiss(animated: true)
            self.presentedPreview = nil
        }
    }

    private func presentErrorIfNeeded() {
        guard let message = previewStore.errorMessage, presentedViewController == nil else { return }
        let alert = UIAlertController(title: "Не удалось открыть файл", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Понятно", style: .cancel) { [weak self] _ in
            self?.previewStore.errorMessage = nil
        })
        present(alert, animated: true)
    }
}

extension GroupFilesViewController: UITableViewDelegate {
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if let id = dataSource.itemIdentifier(for: indexPath), let suggestion = suggestionsByID[id] {
            applySenderFilter(suggestion.filter)
            return
        }
        guard let item = item(at: indexPath), item.isAvailable else { return }

        guard item.isLinks else {
            previewStore.open(item)
            return
        }
        if let url = item.url {
            openLink(url, from: item.id)
        } else if (tableView.cellForRow(at: indexPath) as? GroupFileCell)?.canToggleMessage == true {
            toggleMessage(of: item.id)
        }
    }

    func tableView(
        _ tableView: UITableView,
        willDisplayContextMenu configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        endTextSelection()
        isContextMenuVisible = true
    }

    func tableView(
        _ tableView: UITableView,
        willEndContextMenuInteraction configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        let finish = { [weak self] in
            guard let self else { return }
            isContextMenuVisible = false
            let action = afterContextMenu
            afterContextMenu = nil
            action?()
        }
        if let animator {
            animator.addCompletion(finish)
        } else {
            finish()
        }
    }

    func tableView(_ tableView: UITableView, estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
        guard let id = dataSource.itemIdentifier(for: indexPath) else { return Layout.estimatedRowHeight }
        return rowHeightCache[id] ?? Layout.estimatedRowHeight
    }

    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        guard let id = dataSource.itemIdentifier(for: indexPath) else { return }
        rowHeightCache[id] = cell.frame.height
    }

    func tableView(
        _ tableView: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard let url = item(at: indexPath)?.url else { return nil }
        let share = UIContextualAction(style: .normal, title: "Поделиться") { [weak self] _, _, done in
            self?.presentShare(for: url, sourceIndexPath: indexPath)
            done(true)
        }
        share.image = UIImage(systemName: "square.and.arrow.up")
        share.backgroundColor = .tintColor
        return UISwipeActionsConfiguration(actions: [share])
    }

    func tableView(
        _ tableView: UITableView,
        contextMenuConfigurationForRowAt indexPath: IndexPath,
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let item = item(at: indexPath) else { return nil }
        let actions = item.isLinks ? linkRowActions(item) : fileRowActions(item, indexPath: indexPath)
        let textActions = messageTextActions(item)
        guard !actions.isEmpty || !textActions.isEmpty else { return nil }

        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
            var children = actions
            if !textActions.isEmpty {
                children.append(UIMenu(options: .displayInline, children: textActions))
            }
            return UIMenu(children: children)
        }
    }

    private func fileRowActions(_ item: GroupFileItem, indexPath: IndexPath) -> [UIMenuElement] {
        guard let url = item.url else { return [] }
        let open = UIAction(title: "Открыть", image: UIImage(systemName: "arrow.up.forward.app")) { [weak self] _ in
            self?.previewStore.open(item)
        }
        let share = UIAction(title: "Поделиться", image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in
            self?.presentShare(for: url, sourceIndexPath: indexPath)
        }
        let copy = copyLinkAction(url)
        let safari = UIAction(title: "Открыть в Safari", image: UIImage(systemName: "safari")) { _ in
            UIApplication.shared.open(url)
        }
        return [open, share, copy, UIMenu(options: .displayInline, children: [safari])]
    }

    private func linkRowActions(_ item: GroupFileItem) -> [UIMenuElement] {
        let links = item.message.links
        let opens = links.map { link in
            UIAction(title: link.title, subtitle: link.url.host(percentEncoded: false), image: UIImage(systemName: "link")) { [weak self] _ in
                self?.openLink(link.url, from: item.id)
            }
        }
        guard links.count == 1, let url = links.first?.url else {
            return [UIMenu(title: "Ссылки", options: .displayInline, children: opens)]
        }
        let share = UIAction(title: "Поделиться", image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in
            self?.presentShare(for: url, sourceItemID: item.id)
        }
        return [UIMenu(options: .displayInline, children: opens), share, copyLinkAction(url)]
    }

    private func copyLinkAction(_ url: URL) -> UIAction {
        UIAction(title: "Скопировать ссылку", image: UIImage(systemName: "link")) { _ in
            UIPasteboard.general.url = url
            HapticManager.shared.notification(.success)
        }
    }

    private func messageTextActions(_ item: GroupFileItem) -> [UIAction] {
        let message = item.message
        guard !message.isEmpty else { return [] }
        let copy = UIAction(title: "Скопировать текст сообщения", image: UIImage(systemName: "doc.on.doc")) { _ in
            UIPasteboard.general.string = message.plainText
            HapticManager.shared.notification(.success)
        }
        guard !continuationIDs.contains(item.id) else { return [copy] }
        let itemID = item.id
        let select = UIAction(title: "Выделить текст", image: UIImage(systemName: "character.cursor.ibeam")) { [weak self] _ in
            self?.performAfterContextMenu { self?.beginTextSelection(itemID: itemID) }
        }
        return [copy, select]
    }

    private func beginTextSelection(itemID: String) {
        endTextSelection()
        guard let indexPath = dataSource.indexPath(for: itemID),
              let cell = tableView.cellForRow(at: indexPath) as? GroupFileCell else { return }
        if cell.messageNeedsExpansionForTextSelection {
            pendingSelectionItemID = itemID
            toggleMessage(of: itemID)
        } else if cell.beginMessageTextSelection() {
            selectingItemID = itemID
        }
    }

    private func endTextSelection() {
        pendingSelectionItemID = nil
        guard let itemID = selectingItemID else { return }
        selectingItemID = nil
        guard let indexPath = dataSource.indexPath(for: itemID) else { return }
        (tableView.cellForRow(at: indexPath) as? GroupFileCell)?.endMessageTextSelection()
    }

    @objc
    private func handleSelectionDismissTap() {
        endTextSelection()
    }

    private func performAfterContextMenu(_ action: @escaping () -> Void) {
        if isContextMenuVisible {
            afterContextMenu = action
        } else {
            action()
        }
    }

    private func item(at indexPath: IndexPath) -> GroupFileItem? {
        dataSource.itemIdentifier(for: indexPath).flatMap { itemsByID[$0] }
    }

    private func presentShare(for url: URL, sourceIndexPath: IndexPath) {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = tableView.cellForRow(at: sourceIndexPath)
        present(controller, animated: true)
    }

    private func presentShare(for url: URL, sourceItemID: String) {
        guard let indexPath = dataSource.indexPath(for: sourceItemID) else { return }
        presentShare(for: url, sourceIndexPath: indexPath)
    }

    private func presentation(for item: GroupFileItem) -> GroupFileCell.Presentation {
        GroupFileCell.Presentation(
            isContinuation: continuationIDs.contains(item.id),
            isMessageExpanded: expandedEntryIDs.contains(item.entryID)
        )
    }

    fileprivate func toggleMessage(of itemID: String) {
        guard let item = itemsByID[itemID] else { return }
        messageTransition.finish()

        let expand = !expandedEntryIDs.contains(item.entryID)
        if expand {
            expandedEntryIDs.insert(item.entryID)
        } else {
            expandedEntryIDs.remove(item.entryID)
        }

        var tracks: [GroupFileMessageTransition.Track] = []
        for indexPath in tableView.indexPathsForVisibleRows ?? [] {
            guard let id = dataSource.itemIdentifier(for: indexPath),
                  itemsByID[id]?.entryID == item.entryID,
                  let cell = tableView.cellForRow(at: indexPath) as? GroupFileCell,
                  let heights = cell.beginMessageTransition(expanding: expand) else { continue }
            tracks.append(.init(itemID: id, from: heights.from, to: heights.to))
        }
        guard !tracks.isEmpty else { return }

        messageOffsetPlan = collapseOffsetPlan(for: itemID, expanding: expand)
        HapticManager.shared.selection()
        messageTransition.start(tracks)
    }

    private func collapseOffsetPlan(for itemID: String, expanding: Bool) -> (from: CGFloat, to: CGFloat)? {
        guard !expanding, let indexPath = dataSource.indexPath(for: itemID) else { return nil }
        let top = tableView.contentOffset.y + tableView.adjustedContentInset.top
        let rowTop = tableView.rectForRow(at: indexPath).minY
        guard rowTop < top else { return nil }
        return (tableView.contentOffset.y, rowTop - tableView.adjustedContentInset.top)
    }

    private func configureMessageTransition() {
        messageTransition.cellForItem = { [weak self] id in
            guard let self, let indexPath = dataSource.indexPath(for: id) else { return nil }
            return tableView.cellForRow(at: indexPath) as? GroupFileCell
        }
        messageTransition.relayout = { [weak self] in
            guard let self else { return }
            UIView.performWithoutAnimation {
                self.tableView.performBatchUpdates(nil)
                self.tableView.layoutIfNeeded()
            }
        }
        messageTransition.onProgress = { [weak self] progress in
            guard let self, let plan = messageOffsetPlan, !tableView.isTracking else { return }
            let inset = tableView.adjustedContentInset
            let maxOffset = max(-inset.top, tableView.contentSize.height + inset.bottom - tableView.bounds.height)
            let offset = min(plan.from + (plan.to - plan.from) * progress, maxOffset)
            tableView.contentOffset.y = offset
        }
        messageTransition.onFinish = { [weak self] ids in
            guard let self else { return }
            messageOffsetPlan = nil
            for id in ids { rowHeightCache[id] = nil }
            if let pending = pendingSelectionItemID, ids.contains(pending) {
                beginTextSelection(itemID: pending)
            }
        }
    }

    fileprivate func openLink(_ url: URL, from itemID: String) {
        if RemoteFileLink.isCabinetFile(url) {
            previewStore.open(url, fileName: url.lastPathComponent, rowID: itemID)
            return
        }
        InAppLinkOpener.open(url, from: self)
    }
}

extension GroupFilesViewController: UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === selectionDismissTap else { return true }
        return selectingItemID != nil
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === selectionDismissTap else { return true }
        return selectingItemID != nil && tableView.activeInPlaceSelection(containing: touch) == nil
    }
}

extension GroupFilesViewController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        let field = searchController.searchBar.searchTextField
        viewModel.senderFilter = field.tokens.lazy.compactMap { $0.representedObject as? GroupFileSenderFilter }.first

        let text = field.text ?? ""
        if text != viewModel.searchText {
            viewModel.searchText = text
        }
    }

    fileprivate func applySenderFilter(_ filter: GroupFileSenderFilter) {
        let field = searchController.searchBar.searchTextField
        field.replaceTextualPortion(of: field.textualRange, with: Self.token(for: filter), at: field.tokens.count)
        field.selectedTextRange = field.textRange(from: field.endOfDocument, to: field.endOfDocument)
        HapticManager.shared.selection()
        updateSearchResults(for: searchController)
    }

    fileprivate func clearSenderFilter() {
        searchController.searchBar.searchTextField.tokens = []
        viewModel.senderFilter = nil
    }

    fileprivate static func token(for filter: GroupFileSenderFilter) -> UISearchToken {
        let token = UISearchToken(icon: UIImage(systemName: "person.crop.circle"), text: filter.title)
        token.representedObject = filter
        return token
    }
}
