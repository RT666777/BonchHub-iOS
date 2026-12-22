import Observation
import SwiftUI
import UIKit

@MainActor
final class TasksViewController: UIViewController {
    typealias Item = String

    private static let settleDelay: Duration = .milliseconds(1400)

    private struct Hold {
        let section: TaskSection
        let index: Int
    }

    private let store = TasksStore.shared
    private let calendar = Calendar.currentRu

    private lazy var collectionView = makeCollectionView()
    private var dataSource: UICollectionViewDiffableDataSource<TaskSection, Item>!
    private let searchController = UISearchController(searchResultsController: nil)
    private let refreshControl = UIRefreshControl()

    private var options = TasksViewController.loadOptions() {
        didSet { Self.saveOptions(options) }
    }
    private var isCompletedExpanded = UserDefaults.standard.bool(forKey: "tasksCompletedExpanded") {
        didSet { UserDefaults.standard.set(isCompletedExpanded, forKey: "tasksCompletedExpanded") }
    }
    private var searchText = ""

    private var holds: [String: Hold] = [:]
    private var settleTask: Task<Void, Never>?

    private var renderedSections: [TaskBuckets.Section] = []
    private var rowModels: [String: TaskRowModel] = [:]
    private var completedTotal = 0
    private var hasRendered = false
    private var pendingRender = false
    private var pendingRenderCheck: Task<Void, Never>?
    private var isContextMenuActive = false
    private var animatesReconfigure = false
    private var keyboardObservers: [NSObjectProtocol] = []
    private var preferencesObserver: NSObjectProtocol?
    deinit { if let preferencesObserver { NotificationCenter.default.removeObserver(preferencesObserver) } }

    private var animationsEnabled: Bool {
        UserDefaults.standard.object(forKey: "isAnimationsEnabled") as? Bool ?? true
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        options = Self.loadOptions()
        isCompletedExpanded = UserDefaults.standard.bool(forKey: "tasksCompletedExpanded")
        render(animated: false, force: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Задачи"
        view.backgroundColor = .systemGroupedBackground
        WinterBackdropView.install(in: view, mood: .quiet, base: .systemGroupedBackground)

        collectionView.frame = view.bounds
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(collectionView)
        dataSource = makeDataSource()

        refreshControl.addAction(UIAction { [weak self] _ in self?.pullToRefresh() }, for: .valueChanged)
        collectionView.refreshControl = refreshControl

        configureNavigation()
        preferencesObserver = NotificationCenter.default.addObserver(forName: Notification.Name("accountPreferencesApplied"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let options = Self.loadOptions()
                let expanded = UserDefaults.standard.bool(forKey: "tasksCompletedExpanded")
                guard options != self.options || expanded != self.isCompletedExpanded else { return }
                self.options = options
                self.isCompletedExpanded = expanded
                self.configureNavigation()
                self.render(animated: false, force: true)
            }
        }
        observeKeyboard()
        observeStore()
        render(animated: false, force: true)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
        handleFocusRequest()
        store.sync()
    }

    override var canBecomeFirstResponder: Bool { true }

    private lazy var addItem: UIBarButtonItem = {
        let item = UIBarButtonItem(systemItem: .add, primaryAction: UIAction { [weak self] _ in
            self?.presentNewTask()
        })
        item.accessibilityLabel = "Новая задача"
        if #available(iOS 26.0, *) {
            item.style = .prominent
        }
        return item
    }()

    private lazy var optionsItem: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "line.3.horizontal.decrease"),
            menu: UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] completion in
                completion(self?.optionsMenuElements() ?? [])
            }])
        )
        item.accessibilityLabel = "Вид списка"
        return item
    }()

    private func configureNavigation() {
        navigationItem.largeTitleDisplayMode = .always
        updateBarItems()

        searchController.obscuresBackgroundDuringPresentation = false
        searchController.searchResultsUpdater = self
        searchController.searchBar.placeholder = "Поиск задач"
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = true
    }

    private func updateBarItems() {
        let items = store.isSignedIn ? [addItem, optionsItem] : []
        guard navigationItem.rightBarButtonItems ?? [] != items else { return }
        navigationItem.rightBarButtonItems = items
        (parent as? NavigationItemForwardingController)?.refreshForwardedNavigationItem()
    }

    private func optionsMenuElements() -> [UIMenuElement] {
        let byDue = UIAction(
            title: "По сроку",
            image: UIImage(systemName: "calendar"),
            state: options.grouping == .byDue ? .on : .off
        ) { [weak self] _ in self?.setGrouping(.byDue) }
        let bySubject = UIAction(
            title: "По предмету",
            image: UIImage(systemName: "books.vertical"),
            state: options.grouping == .bySubject ? .on : .off
        ) { [weak self] _ in self?.setGrouping(.bySubject) }
        let grouping = UIMenu(title: "Группировать", options: .displayInline, children: [byDue, bySubject])

        let showCompleted = UIAction(
            title: "Показывать выполненные",
            image: UIImage(systemName: "checkmark.circle"),
            state: options.showsCompleted ? .on : .off
        ) { [weak self] _ in
            guard let self else { return }
            options.showsCompleted.toggle()
            render(animated: true, force: true)
        }
        let onlyLessons = UIAction(
            title: "Только к парам",
            image: UIImage(systemName: "graduationcap"),
            state: options.onlyLessonTasks ? .on : .off
        ) { [weak self] _ in
            guard let self else { return }
            options.onlyLessonTasks.toggle()
            render(animated: true, force: true)
        }
        var elements: [UIMenuElement] = [
            grouping,
            UIMenu(title: "", options: .displayInline, children: [showCompleted, onlyLessons])
        ]
        let completedCount = store.tasks.values.filter(\.isCompleted).count
        if completedCount > 0 {
            elements.append(UIMenu(title: "", options: .displayInline, children: [
                UIAction(
                    title: "Удалить выполненные",
                    image: UIImage(systemName: "trash"),
                    attributes: .destructive
                ) { [weak self] _ in self?.confirmDeleteCompleted(count: completedCount) }
            ]))
        }
        return elements
    }

    private func setGrouping(_ grouping: TaskListOptions.Grouping) {
        guard options.grouping != grouping else { return }
        options.grouping = grouping
        holds = [:]
        render(animated: false, force: true)
    }

    private func confirmDeleteCompleted(count: Int) {
        let alert = UIAlertController(
            title: "Удалить выполненные задачи?",
            message: "Задач: \(count). Это действие можно отменить встряхиванием.",
            preferredStyle: .actionSheet
        )
        alert.addAction(UIAlertAction(title: "Удалить", style: .destructive) { [weak self] _ in
            guard let self else { return }
            let removed = store.deleteCompleted()
            registerUndoRestore(removed, actionName: "Удаление выполненных")
            render(animated: true, force: true)
        })
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.popoverPresentationController?.barButtonItem = optionsItem
        present(alert, animated: true)
    }

    private func observeStore() {
        withObservationTracking {
            _ = store.tasks
            _ = store.now
            _ = store.isLoaded
            _ = store.focusRequest
            _ = store.newTaskRequest
            _ = store.isSignedIn
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.storeDidChange()
            }
        }
    }

    private func storeDidChange() {
        observeStore()
        render(animated: true)
        updateBarItems()
        handleFocusRequest()
    }

    private var isInteracting: Bool {
        if collectionView.isDragging || collectionView.isDecelerating || isContextMenuActive { return true }
        return collectionView.visibleCells.contains { ($0 as? UICollectionViewListCell)?.configurationState.isSwiped == true }
    }

    private func render(animated: Bool, force: Bool = false) {
        guard isViewLoaded else { return }
        if !force, hasRendered, isInteracting {
            pendingRender = true
            schedulePendingRenderCheck()
            return
        }
        pendingRender = false

        let now = store.now
        let tasks = Array(store.tasks.values)
        var sections = TaskBuckets.sections(tasks, options: options, searchText: searchText, now: now, calendar: calendar)
        sections = applyHolds(to: sections)

        completedTotal = sections.first { $0.section == .completed }?.taskIDs.count ?? 0
        if !isCompletedExpanded, searchText.isEmpty {
            sections = sections.map { section in
                section.section == .completed ? TaskBuckets.Section(section: .completed, taskIDs: []) : section
            }
        }

        var models: [String: TaskRowModel] = [:]
        for section in sections {
            for id in section.taskIDs {
                if let task = store.tasks[id] {
                    let isMineShared = task.shared.flatMap { GroupBoardStore.shared.post($0.postID)?.isMine } ?? false
                    models[id] = .make(task, section: section.section, now: now, calendar: calendar,
                                       isMineShared: isMineShared)
                }
            }
        }

        let structureChanged = sections != renderedSections
        let reconfigured = models.compactMap { id, model in
            rowModels[id] != nil && rowModels[id] != model ? id : nil
        }
        rowModels = models
        renderedSections = sections

        guard !hasRendered || structureChanged || !reconfigured.isEmpty else {
            updateContentUnavailable()
            return
        }

        var snapshot = NSDiffableDataSourceSnapshot<TaskSection, Item>()
        snapshot.appendSections(sections.map(\.section))
        for section in sections {
            snapshot.appendItems(section.taskIDs, toSection: section.section)
        }
        snapshot.reconfigureItems(reconfigured)

        let shouldAnimate = animated && hasRendered && animationsEnabled
        animatesReconfigure = shouldAnimate
        dataSource.apply(snapshot, animatingDifferences: shouldAnimate)
        animatesReconfigure = false
        hasRendered = true

        refreshVisibleHeaders()
        updateContentUnavailable()
    }

    private func applyHolds(to sections: [TaskBuckets.Section]) -> [TaskBuckets.Section] {
        guard !holds.isEmpty else { return sections }
        var result = sections.map { section in
            TaskBuckets.Section(section: section.section, taskIDs: section.taskIDs.filter { holds[$0] == nil })
        }
        for (id, hold) in holds.sorted(by: { $0.value.index < $1.value.index }) where store.tasks[id] != nil {
            if !result.contains(where: { $0.section == hold.section }) {
                result = insertSection(hold.section, into: result)
            }
            guard let index = result.firstIndex(where: { $0.section == hold.section }) else { continue }
            var ids = result[index].taskIDs
            ids.insert(id, at: min(hold.index, ids.count))
            result[index] = TaskBuckets.Section(section: hold.section, taskIDs: ids)
        }
        return result.filter { !$0.taskIDs.isEmpty || $0.section == .completed }
    }

    private func insertSection(_ section: TaskSection, into sections: [TaskBuckets.Section]) -> [TaskBuckets.Section] {
        let order: [TaskSection] = [.overdue, .today, .tomorrow, .thisWeek, .later, .noDate, .completed]
        var result = sections
        let rank = order.firstIndex(of: section) ?? order.count - 1
        let position = result.firstIndex { existing in
            (order.firstIndex(of: existing.section) ?? (order.count - 2)) > rank
        } ?? result.count
        result.insert(TaskBuckets.Section(section: section, taskIDs: []), at: position)
        return result
    }

    private func schedulePendingRenderCheck() {
        guard pendingRenderCheck == nil else { return }
        pendingRenderCheck = Task { [weak self] in
            while let self, self.pendingRender {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { break }
                if !self.isInteracting {
                    self.render(animated: true)
                }
            }
            self?.pendingRenderCheck = nil
        }
    }

    private func updateContentUnavailable() {
        if !store.isSignedIn {
            var configuration = UIContentUnavailableConfiguration.empty()
            configuration.image = UIImage(systemName: "person.crop.circle.badge.questionmark")
            configuration.text = "Войдите в аккаунт"
            configuration.secondaryText = "Задачи хранятся в аккаунте и доступны на всех ваших устройствах."
            contentUnavailableConfiguration = configuration
            return
        }
        let hasRows = renderedSections.contains { !$0.taskIDs.isEmpty } || completedTotal > 0
        if !store.isLoaded && !hasRows {
            contentUnavailableConfiguration = UIContentUnavailableConfiguration.loading()
            return
        }
        guard !hasRows else {
            contentUnavailableConfiguration = nil
            return
        }
        if !searchText.isEmpty {
            var configuration = UIContentUnavailableConfiguration.search()
            configuration.secondaryText = "Нет задач по запросу «\(searchText)»."
            contentUnavailableConfiguration = configuration
            return
        }
        var configuration = UIContentUnavailableConfiguration.empty()
        configuration.image = UIImage(systemName: "checklist")
        configuration.text = options.onlyLessonTasks ? "Задач к парам нет" : "Задач нет"
        configuration.secondaryText = "Запишите, что нужно сделать, — или добавьте задачу к паре прямо из расписания."
        var button = UIButton.Configuration.borderedProminent()
        button.title = "Новая задача"
        configuration.button = button
        configuration.buttonProperties.primaryAction = UIAction { [weak self] _ in self?.presentNewTask() }
        contentUnavailableConfiguration = configuration
    }

    private func toggle(_ clientID: String) {
        guard let task = store.tasks[clientID] else { return }
        let isCompleting = !task.isCompleted
        if holds[clientID] == nil, let position = position(of: clientID) {
            holds[clientID] = Hold(section: position.section, index: position.index)
        }
        if isCompleting {
            HapticManager.shared.notification(.success)
        } else {
            HapticManager.shared.selection()
        }
        store.setCompleted(clientID, isCompleting)
        registerUndoToggle(clientID, wasCompleted: task.isCompleted)
        scheduleSettle()
    }

    private func position(of clientID: String) -> (section: TaskSection, index: Int)? {
        for section in renderedSections {
            if let index = section.taskIDs.firstIndex(of: clientID) {
                return (section.section, index)
            }
        }
        return nil
    }

    private func scheduleSettle() {
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: Self.settleDelay)
            guard !Task.isCancelled, let self else { return }
            holds = [:]
            render(animated: true)
        }
    }

    private func registerUndoToggle(_ clientID: String, wasCompleted: Bool) {
        undoManager?.registerUndo(withTarget: self) { controller in
            controller.store.setCompleted(clientID, wasCompleted)
            controller.render(animated: true, force: true)
        }
        undoManager?.setActionName(wasCompleted ? "Возврат задачи" : "Отметка задачи")
    }

    private func registerUndoRestore(_ tasks: [TaskItem], actionName: String) {
        guard !tasks.isEmpty else { return }
        undoManager?.registerUndo(withTarget: self) { controller in
            for task in tasks { controller.store.restore(task) }
            controller.render(animated: true, force: true)
        }
        undoManager?.setActionName(actionName)
    }

    private func delete(_ clientID: String) {
        guard let removed = store.delete(clientID) else { return }
        holds.removeValue(forKey: clientID)
        registerUndoRestore([removed], actionName: removed.isShared ? "Скрытие задачи" : "Удаление задачи")
        render(animated: true, force: true)
    }

    private func openEditor(for clientID: String) {
        guard store.tasks[clientID] != nil else { return }
        TaskEditorPresenter.present(from: self, mode: .edit(clientID: clientID))
    }

    private func presentNewTask() {
        if searchController.isActive {
            searchController.isActive = false
        }
        TaskEditorPresenter.present(from: self, mode: .create(lesson: nil)) { [weak self] clientID in
            self?.revealCreatedTask(clientID)
        }
    }

    private func revealCreatedTask(_ clientID: String) {
        render(animated: true, force: true)
        guard let indexPath = dataSource.indexPath(for: clientID) else { return }
        collectionView.layoutIfNeeded()
        let visibleRect = collectionView.bounds.inset(by: collectionView.adjustedContentInset)
        let isVisible = collectionView.layoutAttributesForItem(at: indexPath)
            .map { visibleRect.contains($0.frame) } ?? false
        if !isVisible {
            collectionView.scrollToItem(at: indexPath, at: .centeredVertically, animated: true)
        }
        Task { @MainActor [weak self] in
            if !isVisible { try? await Task.sleep(for: .milliseconds(350)) }
            guard let self, let indexPath = dataSource.indexPath(for: clientID) else { return }
            collectionView.selectItem(at: indexPath, animated: false, scrollPosition: [])
            try? await Task.sleep(for: .milliseconds(450))
            collectionView.deselectItem(at: indexPath, animated: true)
        }
    }

    private func handleFocusRequest() {
        guard view.window != nil, presentedViewController == nil else { return }
        if store.newTaskRequest != nil {
            if store.takeNewTaskRequest(), store.isSignedIn {
                presentNewTask()
            }
            return
        }
        guard let clientID = store.takeFocusRequest() else { return }
        if dataSource.indexPath(for: clientID) == nil, store.tasks[clientID]?.isCompleted == true {
            isCompletedExpanded = true
            render(animated: false, force: true)
        }
        guard let indexPath = dataSource.indexPath(for: clientID) else { return }
        collectionView.scrollToItem(at: indexPath, at: .centeredVertically, animated: false)
        openEditor(for: clientID)
    }

    private func pullToRefresh() {
        Task { [weak self] in
            await self?.store.refresh()
            self?.refreshControl.endRefreshing()
        }
    }

    private func observeKeyboard() {
        let center = NotificationCenter.default
        keyboardObservers.append(center.addObserver(
            forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let info = KeyboardChange(notification)
            MainActor.assumeIsolated { self?.keyboardWillChange(info) }
        })
        keyboardObservers.append(center.addObserver(
            forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main
        ) { [weak self] notification in
            var info = KeyboardChange(notification)
            info.endFrame = .zero
            MainActor.assumeIsolated { self?.keyboardWillChange(info) }
        })
    }

    private nonisolated struct KeyboardChange: Sendable {
        var endFrame: CGRect
        let duration: TimeInterval
        let curve: UInt

        init(_ notification: Notification) {
            endFrame = (notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .zero
            duration = (notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? TimeInterval) ?? 0.25
            curve = (notification.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt) ?? 7
        }
    }

    private func keyboardWillChange(_ change: KeyboardChange) {
        guard let window = view.window else { return }
        let keyboard = view.convert(change.endFrame, from: window.screen.coordinateSpace)
        let overlap = change.endFrame == .zero ? 0 : max(0, view.bounds.maxY - keyboard.minY - view.safeAreaInsets.bottom)
        guard abs(collectionView.contentInset.bottom - overlap) > 0.5 else { return }
        UIView.animate(
            withDuration: change.duration,
            delay: 0,
            options: [UIView.AnimationOptions(rawValue: change.curve << 16), .beginFromCurrentState]
        ) {
            self.collectionView.contentInset.bottom = overlap
            self.collectionView.verticalScrollIndicatorInsets.bottom = overlap
        }
    }

    private func makeCollectionView() -> UICollectionView {
        let layout = UICollectionViewCompositionalLayout { [weak self] index, environment in
            var configuration = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
            configuration.backgroundColor = .clear
            configuration.headerMode = .supplementary
            configuration.leadingSwipeActionsConfigurationProvider = { indexPath in
                self?.leadingSwipeActions(at: indexPath)
            }
            configuration.trailingSwipeActionsConfigurationProvider = { indexPath in
                self?.trailingSwipeActions(at: indexPath)
            }
            _ = index
            return NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
        }
        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.keyboardDismissMode = .interactive
        collectionView.alwaysBounceVertical = true
        collectionView.selfSizingInvalidation = .enabledIncludingConstraints
        return collectionView
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<TaskSection, Item> {
        let taskCell = UICollectionView.CellRegistration<TaskCell, Item> { [weak self] cell, _, clientID in
            guard let self, let model = rowModels[clientID] else { return }
            cell.configure(with: model, animated: animatesReconfigure)
            cell.onToggle = { [weak self] in self?.toggle(clientID) }
        }

        let dataSource = UICollectionViewDiffableDataSource<TaskSection, Item>(collectionView: collectionView) {
            collectionView, indexPath, clientID in
            collectionView.dequeueConfiguredReusableCell(using: taskCell, for: indexPath, item: clientID)
        }

        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, indexPath in
            self?.configureHeader(view, at: indexPath)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        return dataSource
    }

    private func configureHeader(_ view: UICollectionViewListCell, at indexPath: IndexPath) {
        guard renderedSections.indices.contains(indexPath.section) else { return }
        let section = renderedSections[indexPath.section].section
        var content = UIListContentConfiguration.header()
        switch section {
        case .noDate where options.grouping == .bySubject:
            content.text = "Без пары"
        case .completed:
            content.text = "\(section.title) · \(completedTotal)"
        default:
            content.text = section.title
        }
        if section == .overdue {
            content.textProperties.color = .systemRed
        }
        view.contentConfiguration = content

        if section == .completed {
            var button = UIButton.Configuration.plain()
            button.title = isCompletedExpanded ? "Скрыть" : "Показать"
            button.contentInsets = .zero
            let toggle = UIButton(configuration: button, primaryAction: UIAction { [weak self] _ in
                guard let self else { return }
                isCompletedExpanded.toggle()
                render(animated: true, force: true)
            })
            view.accessories = [.customView(configuration: .init(
                customView: toggle, placement: .trailing(), maintainsFixedSize: false
            ))]
        } else {
            view.accessories = []
        }
    }

    private func refreshVisibleHeaders() {
        for indexPath in collectionView.indexPathsForVisibleSupplementaryElements(ofKind: UICollectionView.elementKindSectionHeader) {
            if let view = collectionView.supplementaryView(
                forElementKind: UICollectionView.elementKindSectionHeader, at: indexPath
            ) as? UICollectionViewListCell {
                configureHeader(view, at: indexPath)
            }
        }
    }

    private func leadingSwipeActions(at indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let clientID = dataSource.itemIdentifier(for: indexPath),
              let task = store.tasks[clientID] else { return nil }
        let action = UIContextualAction(style: .normal, title: task.isCompleted ? "Вернуть" : "Выполнено") {
            [weak self] _, _, completion in
            self?.toggle(clientID)
            completion(true)
        }
        action.image = UIImage(systemName: task.isCompleted ? "arrow.uturn.backward.circle" : "checkmark.circle")
        action.backgroundColor = task.isCompleted ? .systemGray : .systemGreen
        return UISwipeActionsConfiguration(actions: [action])
    }

    private func trailingSwipeActions(at indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let clientID = dataSource.itemIdentifier(for: indexPath), let task = store.tasks[clientID] else { return nil }
        let delete = UIContextualAction(style: .destructive, title: task.isShared ? "Скрыть" : "Удалить") {
            [weak self] _, _, completion in
            completion(true)
            self?.delete(clientID)
        }
        delete.image = UIImage(systemName: task.isShared ? "eye.slash" : "trash")
        return UISwipeActionsConfiguration(actions: [delete])
    }

    private func contextMenu(for clientID: String) -> UIMenu? {
        guard let task = store.tasks[clientID] else { return nil }
        let toggle = UIAction(
            title: task.isCompleted ? "Отметить невыполненной" : "Выполнено",
            image: UIImage(systemName: task.isCompleted ? "circle" : "checkmark.circle")
        ) { [weak self] _ in self?.toggle(clientID) }

        let edit = UIAction(
            title: task.isShared && task.shared?.canEdit != true ? "Открыть" : "Изменить",
            image: UIImage(systemName: task.isShared && task.shared?.canEdit != true ? "doc.text" : "pencil")
        ) { [weak self] _ in
            self?.openEditor(for: clientID)
        }

        if task.isShared {
            let hide = UIAction(title: "Скрыть у себя", image: UIImage(systemName: "eye.slash"), attributes: .destructive) {
                [weak self] _ in self?.delete(clientID)
            }
            return UIMenu(children: [
                UIMenu(options: .displayInline, children: [toggle, edit]),
                UIMenu(options: .displayInline, children: [hide])
            ])
        }

        var dueActions: [UIMenuElement] = []
        let now = Date()
        if let evening = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: now), evening > now {
            dueActions.append(UIAction(title: "Сегодня вечером", image: UIImage(systemName: "moon")) { [weak self] _ in
                self?.setDue(.moment(evening), for: clientID)
            })
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) {
            dueActions.append(UIAction(title: "Завтра", image: UIImage(systemName: "sunrise")) { [weak self] _ in
                self?.setDue(.day(tomorrow), for: clientID)
            })
        }
        if let lesson = task.lesson, let next = TaskLessonCatalog.nextOccurrence(after: lesson) {
            dueActions.append(UIAction(
                title: "К следующей паре",
                subtitle: TaskLessonCatalog.shortDescription(next),
                image: UIImage(systemName: "arrow.forward.circle")
            ) { [weak self] _ in self?.setDue(.lesson(next), for: clientID) })
        }
        if task.due != .none {
            dueActions.append(UIAction(title: "Без срока", image: UIImage(systemName: "calendar.badge.minus")) { [weak self] _ in
                self?.setDue(.none, for: clientID)
            })
        }
        let due = UIMenu(title: "Срок", image: UIImage(systemName: "calendar"), children: dueActions)

        let delete = UIAction(title: "Удалить", image: UIImage(systemName: "trash"), attributes: .destructive) {
            [weak self] _ in self?.delete(clientID)
        }
        return UIMenu(children: [
            UIMenu(options: .displayInline, children: [toggle, edit]),
            due,
            UIMenu(options: .displayInline, children: [delete])
        ])
    }

    private func setDue(_ due: TaskDue, for clientID: String) {
        store.update(clientID) { task in
            task.due = due
            if task.reminder == .hourBefore, due.isAllDay || due == .none { task.reminder = .none }
        }
        render(animated: true, force: true)
    }
}

extension TasksViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let clientID = dataSource.itemIdentifier(for: indexPath) else { return }
        openEditor(for: clientID)
    }

    func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard indexPaths.count == 1, let indexPath = indexPaths.first,
              let clientID = dataSource.itemIdentifier(for: indexPath),
              store.tasks[clientID] != nil else { return nil }
        return UIContextMenuConfiguration(identifier: clientID as NSString, previewProvider: nil) { [weak self] _ in
            self?.contextMenu(for: clientID)
        }
    }

    func collectionView(
        _ collectionView: UICollectionView,
        willDisplayContextMenu configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        isContextMenuActive = true
    }

    func collectionView(
        _ collectionView: UICollectionView,
        willEndContextMenuInteraction configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        if let animator {
            animator.addCompletion { [weak self] in
                self?.isContextMenuActive = false
                if self?.pendingRender == true { self?.render(animated: true) }
            }
        } else {
            isContextMenuActive = false
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        if pendingRender { render(animated: true) }
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate, pendingRender { render(animated: true) }
    }
}

extension TasksViewController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        let text = searchController.searchBar.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard text != searchText else { return }
        searchText = text
        render(animated: false, force: true)
    }
}

extension TasksViewController {
    private static let optionsKey = "tasksListOptions"

    fileprivate static func loadOptions() -> TaskListOptions {
        guard let data = UserDefaults.standard.data(forKey: optionsKey),
              let options = try? JSONDecoder().decode(TaskListOptions.self, from: data) else {
            return TaskListOptions()
        }
        return options
    }

    fileprivate static func saveOptions(_ options: TaskListOptions) {
        if let data = try? JSONEncoder().encode(options) {
            UserDefaults.standard.set(data, forKey: optionsKey)
        }
    }
}

struct TasksScreen: View {
    var body: some View {
        UIKitNavigationScreen {
            TasksViewController()
        }
        .ignoresSafeArea()
    }
}
