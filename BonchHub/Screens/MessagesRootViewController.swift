import Combine
import UIKit
import SwiftUI

enum MessagesSection: CaseIterable {
    case teachers
    case users

    var title: String {
        switch self {
        case .teachers:
            return "Преподаватели"
        case .users:
            return "Пользователи"
        }
    }

    static func visible(canShowTeacherMessaging: Bool) -> [MessagesSection] {
        canShowTeacherMessaging ? allCases : [.users]
    }
}

protocol MessagesPageViewController: UIViewController {
    var tabRootScrollView: UIScrollView? { get }
}

extension TeacherChatsFlowViewController: MessagesPageViewController {}
extension UserMessagingFlowViewController: MessagesPageViewController {}

final class MessagesRootViewController: UIViewController {
    struct State {
        let userId: String
        let isUniversityAccountLinked: Bool
        let isDemoMode: Bool
        let isAnimationsEnabled: Bool
        let teacherChatsStore: TeacherChatsStore
        let userMessagingStore: UserMessagingStore

        var canShowTeacherMessaging: Bool {
            isUniversityAccountLinked || isDemoMode
        }
    }

    private let segmentedControl = UISegmentedControl()
    private let segmentedControlContainer = UIView()
    private let pager = MessagesPagerContainerViewController()

    private var state: State?
    private var unreadSubscription: AnyCancellable?
    private var visibleSections = MessagesSection.allCases
    private var selectedSection: MessagesSection = .teachers
    private var installedSegmentedSections: [MessagesSection] = []
    private var hasStartedInitialLoad = false
    private var installedBarActions: BarActions?

    private enum BarActions {
        case none
        case teachers
        case users
    }

    var tabRootScrollView: UIScrollView? { pager.tabRootScrollView }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .systemBackground
        WinterBackdropView.install(in: view, mood: .chat, base: .systemBackground)
        navigationItem.title = "Сообщения"
        navigationItem.largeTitleDisplayMode = .never

        segmentedControl.addTarget(self, action: #selector(handleSectionChange), for: .valueChanged)
        configureSegmentedControl()

        segmentedControlContainer.addSubview(segmentedControl)
        segmentedControl.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            segmentedControl.topAnchor.constraint(equalTo: segmentedControlContainer.topAnchor, constant: 12),
            segmentedControl.leadingAnchor.constraint(equalTo: segmentedControlContainer.leadingAnchor, constant: 16),
            segmentedControl.trailingAnchor.constraint(equalTo: segmentedControlContainer.trailingAnchor, constant: -16),
            segmentedControl.bottomAnchor.constraint(equalTo: segmentedControlContainer.bottomAnchor, constant: -8)
        ])

        let contentStack = UIStackView(arrangedSubviews: [segmentedControlContainer, pager.view])
        contentStack.axis = .vertical

        addChild(pager)
        view.addSubview(contentStack)
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            contentStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            contentStack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            contentStack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            contentStack.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        pager.didMove(toParent: self)

        pager.onSelectedIndexChange = { [weak self] index in
            guard let self, self.visibleSections.indices.contains(index) else { return }
            let section = self.visibleSections[index]
            guard section != self.selectedSection else { return }
            self.selectedSection = section
            self.segmentedControl.selectedSegmentIndex = index
            self.updateNavigationItems(animated: true)
        }
    }

    func apply(state: State) {
        let previous = self.state
        self.state = state

        if previous?.teacherChatsStore !== state.teacherChatsStore
            || previous?.userMessagingStore !== state.userMessagingStore {
            unreadSubscription = state.teacherChatsStore.$totalUnreadCount.map { _ in () }
                .merge(with: state.userMessagingStore.objectWillChange.map { _ in () })
                .receive(on: DispatchQueue.main)
                .sink { [weak self] in self?.configureSegmentedControl() }
        }

        pager.isAnimationEnabled = state.isAnimationsEnabled

        visibleSections = MessagesSection.visible(canShowTeacherMessaging: state.canShowTeacherMessaging)
        if !visibleSections.contains(selectedSection) {
            selectedSection = visibleSections.first ?? .users
        }

        pager.updateContent(
            teacherChatsStore: state.teacherChatsStore,
            userMessagingStore: state.userMessagingStore,
            userId: state.userId
        )
        pager.setSections(visibleSections)
        pager.setSelectedIndex(selectedIndex, animated: false)

        configureSegmentedControl()
        segmentedControlContainer.isHidden = visibleSections.count < 2
        updateNavigationItems()

        primeIfNeeded(state: state)
        reloadIfInputsChanged(previous: previous, current: state)
    }

    private func primeIfNeeded(state: State) {
        guard state.canShowTeacherMessaging else { return }
        state.teacherChatsStore.prime(userId: state.userId)
        state.userMessagingStore.prime(userId: state.userId)
    }

    private func reloadIfInputsChanged(previous: State?, current: State) {
        let inputsChanged = previous.map {
            $0.userId != current.userId
                || $0.isDemoMode != current.isDemoMode
                || $0.isUniversityAccountLinked != current.isUniversityAccountLinked
        } ?? false

        if !current.isUniversityAccountLinked && !current.isDemoMode {
            current.teacherChatsStore.reset()
        }

        if !hasStartedInitialLoad {
            hasStartedInitialLoad = true
            reloadAll(state: current, forceRefresh: false)
        } else if inputsChanged {
            reloadAll(state: current, forceRefresh: true)
        }
    }

    private func reloadAll(state: State, forceRefresh: Bool) {
        Task {
            async let userMessages: Void = state.userMessagingStore.start(userId: state.userId)
            async let teacherMessages: Void = Self.reloadTeachers(state: state, forceRefresh: forceRefresh)
            _ = await (userMessages, teacherMessages)
        }
    }

    private static func reloadTeachers(state: State, forceRefresh: Bool) async {
        guard state.isUniversityAccountLinked || state.isDemoMode else {
            state.teacherChatsStore.reset()
            return
        }
        await state.teacherChatsStore.load(userId: state.userId, forceRefresh: forceRefresh)
    }

    private var selectedIndex: Int {
        visibleSections.firstIndex(of: selectedSection) ?? 0
    }

    @objc
    private func handleSectionChange() {
        let index = segmentedControl.selectedSegmentIndex
        guard visibleSections.indices.contains(index) else { return }

        let section = visibleSections[index]
        guard section != selectedSection else { return }

        selectedSection = section
        pager.setSelectedIndex(index, animated: state?.isAnimationsEnabled ?? true)
        updateNavigationItems(animated: true)
    }

    @discardableResult
    func show(_ destination: MessagesDestination) -> Bool {
        switch destination {
        case .teachers:
            return select(section: .teachers)
        case .users:
            return select(section: .users)
        case .groupFiles:
            guard select(section: .teachers) else { return false }
            showGroupFilesWhenVisible()
            return true
        }
    }

    @discardableResult
    func openChat(chatID: Int, peerUserID: String?, messageID: Int? = nil) -> Bool {
        guard select(section: .users) else { return false }
        return pager.openChat(chatID: chatID, peerUserID: peerUserID, messageID: messageID)
    }

    private func select(section: MessagesSection) -> Bool {
        guard let index = visibleSections.firstIndex(of: section) else { return false }

        if selectedSection != section {
            selectedSection = section
            pager.setSelectedIndex(index, animated: false)
            segmentedControl.selectedSegmentIndex = index
            updateNavigationItems()
        }

        if let navigationController, navigationController.viewControllers.count > 1 {
            navigationController.popToRootViewController(animated: false)
        }
        return true
    }

    private func showGroupFiles(animated: Bool) {
        navigationController?.pushViewController(GroupFilesViewController(), animated: animated)
    }

    private func showGroupFilesWhenVisible() {
        showGroupFiles(animated: viewIfLoaded?.window != nil)
    }

    private func configureSegmentedControl() {
        if installedSegmentedSections != visibleSections {
            installedSegmentedSections = visibleSections
            segmentedControl.removeAllSegments()
            for (index, section) in visibleSections.enumerated() {
                segmentedControl.insertSegment(withTitle: section.title, at: index, animated: false)
            }
        }

        for (index, section) in visibleSections.enumerated() {
            let count = unreadCount(in: section)
            let title = count > 0 ? "\(section.title) \(UserMessagingChatListBadgeView.compactText(for: count))" : section.title
            if segmentedControl.titleForSegment(at: index) != title {
                segmentedControl.setTitle(title, forSegmentAt: index)
            }
        }

        segmentedControl.selectedSegmentIndex = selectedIndex
    }

    private func unreadCount(in section: MessagesSection) -> Int {
        guard let state else { return 0 }
        switch section {
        case .teachers: return state.teacherChatsStore.totalUnreadCount
        case .users: return state.userMessagingStore.unreadBadgeCount
        }
    }

    private func updateNavigationItems(animated: Bool = false) {
        let actions: BarActions
        switch selectedSection {
        case .teachers:
            actions = (state?.canShowTeacherMessaging ?? false) ? .teachers : .none
        case .users:
            actions = (state.map { !$0.isDemoMode && !$0.userId.isEmpty } ?? false) ? .users : .none
        }
        guard actions != installedBarActions else { return }
        installedBarActions = actions
        let items: [UIBarButtonItem]
        switch actions {
        case .none: items = []
        case .teachers: items = makeTeacherBarButtonItems()
        case .users: items = [makeNewGroupBarButtonItem()]
        }
        navigationItem.setRightBarButtonItems(items, animated: animated)
    }

    private func makeNewGroupBarButtonItem() -> UIBarButtonItem {
        let item = UIBarButtonItem(
            image: Self.squareBarSymbol("person.2.badge.plus"),
            primaryAction: UIAction { [weak self] _ in
                self?.presentNewGroup()
            }
        )
        item.accessibilityLabel = "Новая группа"
        return item
    }

    private static func squareBarSymbol(_ name: String) -> UIImage? {
        guard let symbol = UIImage(systemName: name) else { return nil }
        let excess = max(symbol.size.width - symbol.size.height, 0) / 2
        guard excess > 0 else { return symbol }
        var insets = symbol.alignmentRectInsets
        insets.left += excess
        insets.right += excess
        return symbol.withAlignmentRectInsets(insets)
    }

    private func presentNewGroup() {
        guard let store = state?.userMessagingStore else { return }
        GroupCreatePresenter.present(from: self, store: store) { [weak self] route in
            guard let chatId = route.chatId else { return }
            self?.openChat(chatID: chatId, peerUserID: nil)
        }
    }

    private func makeTeacherBarButtonItems() -> [UIBarButtonItem] {
        let filesItem = UIBarButtonItem(
            image: UIImage(systemName: "folder"),
            primaryAction: UIAction { [weak self] _ in
                self?.showGroupFiles(animated: true)
            }
        )
        filesItem.accessibilityLabel = "Файлы группы"

        let composeItem = UIBarButtonItem(
            image: UIImage(systemName: "square.and.pencil"),
            primaryAction: UIAction { [weak self] _ in
                self?.presentComposer()
            }
        )
        composeItem.accessibilityLabel = "Написать преподавателю"

        return [composeItem, filesItem]
    }

    private func presentComposer() {
        guard let state else { return }

        guard state.isUniversityAccountLinked || state.isDemoMode else {
            presentLinkRequiredAlert()
            return
        }

        let userId = state.userId
        let composer = TeacherMessageComposerView(userId: userId) { [weak self] response in
            self?.handleComposerSent(response, userId: userId)
        }

        let hosting = UIHostingController(rootView: composer)
        if let sheet = hosting.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
        }
        present(hosting, animated: true)
    }

    private func handleComposerSent(_ response: SendTeacherMessageResponse, userId: String) {
        let attachmentsSuffix = response.uploaded_files.isEmpty
            ? ""
            : " Вложений: \(response.uploaded_files.count)."
        let message = "Сообщение отправлено преподавателю \(response.recipient_name).\(attachmentsSuffix)"

        presentedViewController?.dismiss(animated: true)
        presentSuccessAlert(message: message)

        Task { [weak self] in
            await self?.state?.teacherChatsStore.refreshAfterCompose(userId: userId)
        }
    }

    private func presentLinkRequiredAlert() {
        let alert = UIAlertController(
            title: "Требуется авторизация",
            message: "Для использования этой функции необходимо привязать личный кабинет университета в настройках профиля.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .cancel))
        present(alert, animated: true)
    }

    private func presentSuccessAlert(message: String) {
        let alert = UIAlertController(title: "Сообщение отправлено", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .cancel))
        present(alert, animated: true)
    }
}

final class MessagesPagerContainerViewController: UIViewController {
    var onSelectedIndexChange: ((Int) -> Void)?
    var isAnimationEnabled = true

    private let scrollView = UIScrollView()
    private let pagesStack = UIStackView()
    private let userController = UserMessagingFlowViewController()
    private let teacherController = TeacherChatsFlowViewController()

    private var sections: [MessagesSection] = []
    private var currentIndex = 0
    private var isProgrammaticScrollInFlight = false

    var tabRootScrollView: UIScrollView? {
        guard sections.indices.contains(currentIndex) else { return nil }
        return controller(for: sections[currentIndex]).tabRootScrollView
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .clear
        scrollView.isPagingEnabled = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceVertical = false
        scrollView.isDirectionalLockEnabled = true
        scrollView.delaysContentTouches = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.delegate = self

        view.addSubview(scrollView)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        pagesStack.axis = .horizontal
        pagesStack.alignment = .fill
        pagesStack.distribution = .fill

        scrollView.addSubview(pagesStack)
        pagesStack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            pagesStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            pagesStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            pagesStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            pagesStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            pagesStack.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor)
        ])

        for section in MessagesSection.allCases {
            attachPage(controller(for: section))
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        guard scrollView.bounds.width > 0,
              !isUserInteractingWithScroll,
              !isProgrammaticScrollInFlight,
              !isApproximatelyShowing(index: currentIndex) else { return }

        setContentOffset(for: currentIndex, animated: false)
    }

    @discardableResult
    func openChat(chatID: Int, peerUserID: String?, messageID: Int? = nil) -> Bool {
        userController.openChat(chatID: chatID, peerUserID: peerUserID, messageID: messageID)
    }

    func updateContent(
        teacherChatsStore: TeacherChatsStore,
        userMessagingStore: UserMessagingStore,
        userId: String
    ) {
        userController.update(store: userMessagingStore)
        teacherController.update(store: teacherChatsStore, userId: userId)
    }

    func setSections(_ newSections: [MessagesSection]) {
        guard newSections != sections else { return }
        sections = newSections

        loadViewIfNeeded()
        for (index, section) in newSections.enumerated() {
            pagesStack.insertArrangedSubview(controller(for: section).view, at: index)
        }
        for section in MessagesSection.allCases {
            controller(for: section).view.isHidden = !newSections.contains(section)
        }

        scrollView.isScrollEnabled = newSections.count > 1
        currentIndex = clampedIndex(currentIndex)
    }

    func setSelectedIndex(_ index: Int, animated: Bool) {
        let targetIndex = clampedIndex(index)

        guard isViewLoaded else {
            currentIndex = targetIndex
            return
        }

        if isProgrammaticScrollInFlight && currentIndex == targetIndex {
            return
        }

        view.layoutIfNeeded()

        if currentIndex == targetIndex {
            if isApproximatelyShowing(index: targetIndex) {
                return
            }
            setContentOffset(for: targetIndex, animated: false)
            return
        }

        currentIndex = targetIndex
        setContentOffset(for: targetIndex, animated: animated && isAnimationEnabled)
    }

    private func controller(for section: MessagesSection) -> MessagesPageViewController {
        switch section {
        case .teachers:
            return teacherController
        case .users:
            return userController
        }
    }

    private func attachPage(_ child: MessagesPageViewController) {
        addChild(child)
        pagesStack.addArrangedSubview(child.view)
        child.view.translatesAutoresizingMaskIntoConstraints = false
        let width = child.view.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor)
        width.priority = .defaultHigh
        width.isActive = true
        child.view.isHidden = true
        child.didMove(toParent: self)
    }

    private func clampedIndex(_ index: Int) -> Int {
        min(max(index, 0), max(sections.count - 1, 0))
    }

    private func setContentOffset(for index: Int, animated: Bool) {
        let offset = CGPoint(x: CGFloat(index) * scrollView.bounds.width, y: 0)

        guard animated else {
            isProgrammaticScrollInFlight = false
            UIView.animate(withDuration: 0, delay: 0, options: [.beginFromCurrentState]) {
                self.scrollView.contentOffset = offset
            }
            return
        }

        isProgrammaticScrollInFlight = true
        UIView.animate(
            withDuration: 0.3,
            delay: 0,
            options: [.beginFromCurrentState, .curveEaseInOut, .allowUserInteraction],
            animations: {
                self.scrollView.contentOffset = offset
            },
            completion: { [weak self] finished in
                guard let self, finished else { return }
                self.isProgrammaticScrollInFlight = false
            }
        )
    }

    private func isApproximatelyShowing(index: Int) -> Bool {
        let expectedOffsetX = CGFloat(index) * scrollView.bounds.width
        return abs(scrollView.contentOffset.x - expectedOffsetX) < 1.0
    }

    private func syncCurrentIndexFromScrollPosition() {
        guard scrollView.bounds.width > 0 else { return }

        let rawIndex = scrollView.contentOffset.x / scrollView.bounds.width
        let newIndex = clampedIndex(Int(round(rawIndex)))
        guard currentIndex != newIndex else { return }

        currentIndex = newIndex
        onSelectedIndexChange?(newIndex)
    }

    private var isUserInteractingWithScroll: Bool {
        scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating
    }
}

extension MessagesPagerContainerViewController: UIScrollViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isProgrammaticScrollInFlight else { return }
        syncCurrentIndexFromScrollPosition()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        syncCurrentIndexFromScrollPosition()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard !decelerate else { return }
        syncCurrentIndexFromScrollPosition()
    }
}
