import UIKit

@MainActor
final class GroupPickerViewController: UIViewController {
    struct State: Equatable {
        var availableGroups: [FacultyGroupsResponse] = []
        var favoriteGroups: [GroupResponse] = []
        var recentGroups: [GroupResponse] = []
        var currentGroupID: String?
        var comparedGroupIDs: [String] = []
        var comparisonLimit = 0
        var isComparing = false

        var canAddComparison: Bool { comparedGroupIDs.count < comparisonLimit }
        var searchText = ""

        var searchQuery: String {
            searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    nonisolated enum Section: Hashable, Sendable {
        case favorites
        case recents
        case catalog
    }

    nonisolated enum Item: Hashable, Sendable {
        case shortcut(groupID: String)
        case faculty(name: String)
        case catalogGroup(groupID: String, faculty: String)
    }

    static let visibleRecentsLimit = 3

    var onSelectGroup: ((GroupResponse) -> Void)?
    var onToggleFavorite: ((GroupResponse) -> Void)?
    var onToggleComparison: ((GroupResponse) -> Void)?
    var animatesChanges = true

    private(set) lazy var collectionView = makeCollectionView()
    private var dataSource: UICollectionViewDiffableDataSource<Section, Item>!

    private var state = State()
    private var incomingState = State()
    private var hasRendered = false
    private var renderedSections: [Section] = []
    private var expandedFaculties: Set<String> = []

    private var favoriteIDs: Set<String> = []
    private var shortcutGroups: [String: GroupResponse] = [:]
    private var catalogGroups: [String: GroupResponse] = [:]

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .systemGroupedBackground
        collectionView.frame = view.bounds
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(collectionView)
        dataSource = makeDataSource()

        render(animated: false)
    }

    func apply(state newState: State) {
        incomingState = newState
        guard isViewLoaded else { return }
        render(animated: animatesChanges)
    }

    private func render(animated: Bool) {
        let previous = state
        state = incomingState
        guard !hasRendered || previous != state else { return }

        let isFirstRender = !hasRendered
        hasRendered = true
        rebuildLookups()

        let queryChanged = previous.searchQuery != state.searchQuery
        let animatesShortcuts = animated && !isFirstRender && !queryChanged

        applyShortcuts(previous: previous, animated: animatesShortcuts)

        if isFirstRender || queryChanged || previous.availableGroups != state.availableGroups {
            applyCatalog()
        }

        updateEmptySearchState()
    }

    private func rebuildLookups() {
        favoriteIDs = Set(state.favoriteGroups.map(\.group_id))

        shortcutGroups = [:]
        for group in state.recentGroups + state.favoriteGroups {
            shortcutGroups[group.group_id] = group
        }

        catalogGroups = [:]
        for faculty in state.availableGroups {
            for group in faculty.groups where catalogGroups[group.group_id] == nil {
                catalogGroups[group.group_id] = group
            }
        }
    }

    private var visibleFavorites: [GroupResponse] {
        guard state.searchQuery.isEmpty else { return [] }
        return Self.uniqued(state.favoriteGroups)
    }

    private var visibleRecents: [GroupResponse] {
        guard state.searchQuery.isEmpty else { return [] }
        return Array(
            Self.uniqued(state.recentGroups)
                .filter { !favoriteIDs.contains($0.group_id) }
                .prefix(Self.visibleRecentsLimit)
        )
    }

    private func applyShortcuts(previous: State, animated: Bool) {
        var snapshot = dataSource.snapshot()
        let shownBefore = Set(snapshot.itemIdentifiers)

        let favorites = visibleFavorites.map { Item.shortcut(groupID: $0.group_id) }
        let recents = visibleRecents.map { Item.shortcut(groupID: $0.group_id) }

        snapshot.deleteItems(snapshot.itemIdentifiers.filter {
            if case .shortcut = $0 { return true }
            return false
        })

        if !snapshot.sectionIdentifiers.contains(.catalog) {
            snapshot.appendSections([.catalog])
        }
        syncSection(.favorites, isShown: !favorites.isEmpty, before: .recents, in: &snapshot)
        syncSection(.recents, isShown: !recents.isEmpty, before: .catalog, in: &snapshot)

        if !favorites.isEmpty {
            snapshot.appendItems(favorites, toSection: .favorites)
        }
        if !recents.isEmpty {
            snapshot.appendItems(recents, toSection: .recents)
        }

        var changedIDs = Set(previous.favoriteGroups.map(\.group_id)).symmetricDifference(favoriteIDs)
        if previous.currentGroupID != state.currentGroupID {
            changedIDs.formUnion([previous.currentGroupID, state.currentGroupID].compactMap { $0 })
        }
        changedIDs.formUnion(Set(previous.comparedGroupIDs).symmetricDifference(state.comparedGroupIDs))
        if state.isComparing, previous.comparedGroupIDs != state.comparedGroupIDs {
            changedIDs.formUnion(previous.comparedGroupIDs + state.comparedGroupIDs)
        }
        let comparisonAvailabilityChanged = previous.canAddComparison != state.canAddComparison
            || (previous.comparisonLimit > 0) != (state.comparisonLimit > 0)
        let reconfigured = snapshot.itemIdentifiers.filter { item in
            guard shownBefore.contains(item), let groupID = Self.groupID(of: item) else { return false }
            return comparisonAvailabilityChanged || changedIDs.contains(groupID)
        }
        if !reconfigured.isEmpty {
            snapshot.reconfigureItems(reconfigured)
        }

        renderedSections = snapshot.sectionIdentifiers
        dataSource.apply(snapshot, animatingDifferences: animated)

        if state.isComparing, previous.comparedGroupIDs != state.comparedGroupIDs,
           let view = collectionView.supplementaryView(
               forElementKind: UICollectionView.elementKindSectionFooter,
               at: IndexPath(item: 0, section: footerSection)
           ) as? UICollectionViewListCell {
            configureFooter(view)
        }
    }

    private var footerSection: Int {
        max(renderedSections.count - 2, 0)
    }

    private func configureFooter(_ view: UICollectionViewListCell) {
        var content = UIListContentConfiguration.footer()
        let count = state.comparedGroupIDs.count
        let limit = state.comparisonLimit
        content.text = count >= limit
            ? "Отмечено \(count) из \(limit) — больше групп в расписании не уместить. Чтобы добавить другую, снимите отметку с одной из этих."
            : "Отмечено \(count) из \(limit). Отмеченные группы видны в вашем расписании рядом с вашими парами."
        view.contentConfiguration = content
    }

    private func syncSection(
        _ section: Section,
        isShown: Bool,
        before next: Section,
        in snapshot: inout NSDiffableDataSourceSnapshot<Section, Item>
    ) {
        let isPresent = snapshot.sectionIdentifiers.contains(section)
        if isShown, !isPresent {
            let anchor = snapshot.sectionIdentifiers.contains(next) ? next : .catalog
            snapshot.insertSections([section], beforeSection: anchor)
        } else if !isShown, isPresent {
            snapshot.deleteSections([section])
        }
    }

    private func applyCatalog() {
        let query = state.searchQuery
        var section = NSDiffableDataSourceSectionSnapshot<Item>()
        var seenFaculties = Set<String>()

        for faculty in state.availableGroups where seenFaculties.insert(faculty.faculty_name).inserted {
            var seenGroups = Set<String>()
            let groups = faculty.groups.filter { group in
                (query.isEmpty || group.group_name.localizedCaseInsensitiveContains(query))
                    && seenGroups.insert(group.group_id).inserted
            }
            guard !groups.isEmpty else { continue }

            let parent = Item.faculty(name: faculty.faculty_name)
            section.append([parent])
            section.append(
                groups.map { Item.catalogGroup(groupID: $0.group_id, faculty: faculty.faculty_name) },
                to: parent
            )
            if !query.isEmpty || expandedFaculties.contains(faculty.faculty_name) {
                section.expand([parent])
            }
        }

        dataSource.apply(section, to: .catalog, animatingDifferences: false)
    }

    private func updateEmptySearchState() {
        let query = state.searchQuery
        guard !query.isEmpty, dataSource.snapshot().numberOfItems(inSection: .catalog) == 0 else {
            contentUnavailableConfiguration = nil
            return
        }

        var configuration = UIContentUnavailableConfiguration.search()
        configuration.text = "Ничего не найдено"
        configuration.secondaryText = "Нет групп по запросу «\(query)»."
        contentUnavailableConfiguration = configuration
    }

    private func makeCollectionView() -> UICollectionView {
        let layout = UICollectionViewCompositionalLayout { [weak self] index, environment in
            var configuration = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
            configuration.backgroundColor = .clear
            configuration.headerMode = self?.showsHeader(atSection: index) == true ? .supplementary : .none
            configuration.footerMode = self?.state.isComparing == true && index == self?.footerSection ? .supplementary : .none
            return NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
        }

        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.keyboardDismissMode = .onDrag
        return collectionView
    }

    private func showsHeader(atSection index: Int) -> Bool {
        guard renderedSections.indices.contains(index) else { return false }
        switch renderedSections[index] {
        case .favorites, .recents:
            return true
        case .catalog:
            return renderedSections.count > 1
        }
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Section, Item> {
        let groupCell = UICollectionView.CellRegistration<GroupPickerGroupCell, Item> {
            [weak self] cell, _, item in
            guard let self, let group = group(for: item) else { return }
            cell.configure(
                group: group,
                isCurrent: group.group_id == state.currentGroupID,
                isFavorite: favoriteIDs.contains(group.group_id),
                animatesSymbol: animatesChanges,
                comparison: comparisonState(for: group).map { isCompared in
                    GroupPickerGroupCell.Comparison(isCompared: isCompared) { [weak self] in
                        self?.onToggleComparison?(group)
                    }
                },
                compareMark: compareMark(for: group)
            ) { [weak self] in
                self?.toggleFavorite(group)
            }
        }

        let facultyCell = UICollectionView.CellRegistration<UICollectionViewListCell, String> {
            cell, _, name in
            var content = cell.defaultContentConfiguration()
            content.text = name
            cell.contentConfiguration = content
            cell.accessories = [.outlineDisclosure(options: .init(style: .header))]
        }

        let dataSource = UICollectionViewDiffableDataSource<Section, Item>(
            collectionView: collectionView
        ) { collectionView, indexPath, item in
            if case let .faculty(name) = item {
                return collectionView.dequeueConfiguredReusableCell(using: facultyCell, for: indexPath, item: name)
            }
            return collectionView.dequeueConfiguredReusableCell(using: groupCell, for: indexPath, item: item)
        }

        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] view, _, _ in
            self?.configureFooter(view)
        }

        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, indexPath in
            var content = UIListContentConfiguration.header()
            switch self?.renderedSections[safe: indexPath.section] {
            case .favorites: content.text = "Избранное"
            case .recents: content.text = "Недавние"
            case .catalog, nil: content.text = "Все группы"
            }
            view.contentConfiguration = content
        }
        dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
            if kind == UICollectionView.elementKindSectionFooter {
                return collectionView.dequeueConfiguredReusableSupplementary(using: footer, for: indexPath)
            }
            return collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }

        dataSource.sectionSnapshotHandlers.willExpandItem = { [weak self] item in
            guard let self, case let .faculty(name) = item, state.searchQuery.isEmpty else { return }
            expandedFaculties.insert(name)
        }
        dataSource.sectionSnapshotHandlers.willCollapseItem = { [weak self] item in
            guard let self, case let .faculty(name) = item, state.searchQuery.isEmpty else { return }
            expandedFaculties.remove(name)
        }

        return dataSource
    }

    private func toggleFavorite(_ group: GroupResponse) {
        HapticManager.shared.selection()
        onToggleFavorite?(group)
    }

    private func comparisonState(for group: GroupResponse) -> Bool? {
        guard let current = state.currentGroupID, current != group.group_id else { return nil }
        let isCompared = state.comparedGroupIDs.contains(group.group_id)
        guard isCompared || state.canAddComparison else { return nil }
        return isCompared
    }

    private func compareMark(for group: GroupResponse) -> GroupPickerGroupCell.CompareMark? {
        guard state.isComparing else { return nil }
        if group.group_id == state.currentGroupID { return .own }
        if let index = state.comparedGroupIDs.firstIndex(of: group.group_id) {
            return .selected(ComparisonPalette.uiColor(index))
        }
        return .unselected(isEnabled: state.canAddComparison)
    }

    private func group(for item: Item) -> GroupResponse? {
        switch item {
        case let .shortcut(groupID):
            return catalogGroups[groupID] ?? shortcutGroups[groupID]
        case let .catalogGroup(groupID, _):
            return catalogGroups[groupID]
        case .faculty:
            return nil
        }
    }

    private nonisolated static func groupID(of item: Item) -> String? {
        switch item {
        case let .shortcut(groupID), let .catalogGroup(groupID, _):
            return groupID
        case .faculty:
            return nil
        }
    }

    private static func uniqued(_ groups: [GroupResponse]) -> [GroupResponse] {
        var seen = Set<String>()
        return groups.filter { seen.insert($0.group_id).inserted }
    }
}

extension GroupPickerViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let item = dataSource.itemIdentifier(for: indexPath), let group = group(for: item) else {
            collectionView.deselectItem(at: indexPath, animated: true)
            return
        }
        if state.isComparing {
            collectionView.deselectItem(at: indexPath, animated: true)
            HapticManager.shared.selection()
            onToggleComparison?(group)
            return
        }
        onSelectGroup?(group)
    }

    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        guard state.isComparing,
              let item = dataSource.itemIdentifier(for: indexPath),
              let group = group(for: item) else { return true }
        switch compareMark(for: group) {
        case .own, .unselected(isEnabled: false): return false
        default: return true
        }
    }

    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        self.collectionView(collectionView, shouldHighlightItemAt: indexPath)
    }

    func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard indexPaths.count == 1, !state.isComparing,
              let item = dataSource.itemIdentifier(for: indexPaths[0]),
              let group = group(for: item) else { return nil }

        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            guard let self else { return nil }
            return makeContextMenu(for: group)
        }
    }

    func makeContextMenu(for group: GroupResponse) -> UIMenu {
        var children: [UIMenuElement] = []

        if let current = state.currentGroupID, current != group.group_id, state.comparisonLimit > 0 {
            if state.comparedGroupIDs.contains(group.group_id) {
                children.append(UIAction(
                    title: "Убрать из сравнения",
                    image: UIImage(systemName: "calendar.badge.minus")
                ) { [weak self] _ in
                    self?.onToggleComparison?(group)
                })
            } else {
                let compare = UIAction(
                    title: "Сравнить с моей группой",
                    subtitle: state.canAddComparison ? nil : "Не больше \(state.comparisonLimit) групп",
                    image: UIImage(systemName: "calendar.badge.clock")
                ) { [weak self] _ in
                    self?.onToggleComparison?(group)
                }
                if !state.canAddComparison {
                    compare.attributes = .disabled
                }
                children.append(compare)
            }
        }

        let isFavorite = favoriteIDs.contains(group.group_id)
        children.append(UIAction(
            title: isFavorite ? "Убрать из избранного" : "Добавить в избранное",
            image: UIImage(systemName: isFavorite ? "star.slash" : "star")
        ) { [weak self] _ in
            self?.toggleFavorite(group)
        })

        return UIMenu(children: children)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
