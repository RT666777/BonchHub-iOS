import UIKit

private nonisolated enum HomeSection: Hashable, Sendable {
    case pickActions
    case lesson
    case favorites
    case recents
    case popular
    case floor(Floor)
    case results
    case people
    case noResults
}

private nonisolated enum HomeItem: Hashable, Sendable {
    case pickOnMap
    case entrance
    case currentLesson
    case nextLesson
    case place(MapNodeID, HomeSection)
    case person(PlacePerson, MapNodeID)
    case floorDirectory(Floor, count: Int)
    case noResults(String)
}

final class HomeCardViewController: NavigatorCardViewController {
    enum Mode: Equatable {
        case browse
        case pickEndpoint(NavigatorEndpointRole)
    }

    var onBeginSearch: (() -> Void)?
    var onEndSearch: (() -> Void)?

    private let viewModel: NavigatorViewModel
    private let mode: Mode

    private let searchField = UISearchTextField()
    private let closeSearchButton = HomeCardViewController.makeCloseSearchButton()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()

    private lazy var dataSource = makeDataSource()
    private var sections: [HomeSection] = []
    private var lastState: NavigatorState?
    private var shortcutStrip: NavigatorChipStripView?

    private var query: String {
        (searchField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    init(viewModel: NavigatorViewModel, mode: Mode) {
        self.viewModel = viewModel
        self.mode = mode
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setUpHeader()
        collectionView.delegate = self
        reload(animated: false)
    }

    private func setUpHeader() {
        if case .pickEndpoint(let role) = mode {
            titleLabel.text = role.title
            subtitleLabel.text = role == .origin ? "Откуда начинается маршрут" : "Куда ведёт маршрут"
            headerStack.addArrangedSubview(
                makeTitleRow(title: titleLabel, subtitle: subtitleLabel) { [weak self] in
                    self?.viewModel.closeTopCard()
                }
            )
        }

        searchField.placeholder = "Аудитория, кафедра, буфет"
        searchField.autocorrectionType = .no
        searchField.autocapitalizationType = .none
        searchField.returnKeyType = .search
        searchField.clearButtonMode = .whileEditing
        searchField.font = .preferredFont(forTextStyle: .body)
        searchField.adjustsFontForContentSizeCategory = true
        searchField.delegate = self
        searchField.addTarget(self, action: #selector(searchTextChanged), for: .editingChanged)
        searchField.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.searchControlHeight).isActive = true
        searchField.accessibilityLabel = "Поиск по корпусу"

        closeSearchButton.isHidden = true
        closeSearchButton.alpha = 0
        closeSearchButton.addAction(UIAction { [weak self] _ in self?.cancelSearch() }, for: .touchUpInside)

        let row = UIStackView(arrangedSubviews: [searchField, closeSearchButton])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 8
        headerStack.addArrangedSubview(row)

        if mode == .browse {
            let strip = NavigatorChipStripView(
                outset: Self.contentMargin,
                inset: Self.contentMargin
            )
            strip.setChips(viewModel.shortcuts.map { shortcut in
                NavigatorChipView(
                    content: .init(title: shortcut.title, symbol: shortcut.symbolName, symbolTint: NavigatorListStyle.accentColor)
                ) { [weak self] in
                    self?.searchField.resignFirstResponder()
                    self?.viewModel.openShortcut(shortcut)
                }
            })
            shortcutStrip = strip
            peekStack.addArrangedSubview(strip)
        }
    }

    func focusSearch() {
        loadViewIfNeeded()
        searchField.becomeFirstResponder()
    }

    @objc private func searchTextChanged() {
        updateShortcutsVisibility()
        reload(animated: false)
        collectionView.setContentOffset(CGPoint(x: 0, y: -collectionView.adjustedContentInset.top), animated: false)
    }

    private func cancelSearch() {
        searchField.text = nil
        updateShortcutsVisibility()
        searchField.resignFirstResponder()
        setCloseSearchVisible(false)
        reload(animated: true)
        onEndSearch?()
    }

    private static let searchControlHeight: CGFloat = 44

    private static func makeCloseSearchButton() -> UIButton {
        let button: UIButton
        if #available(iOS 26.0, *) {
            var configuration = UIButton.Configuration.glass()
            configuration.image = UIImage(systemName: "xmark")
            configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body, scale: .medium)
            configuration.cornerStyle = .capsule
            button = UIButton(configuration: configuration)
        } else {
            button = UIButton(type: .close)
        }
        button.accessibilityLabel = "Закрыть поиск"
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: searchControlHeight),
            button.heightAnchor.constraint(equalToConstant: searchControlHeight)
        ])
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        return button
    }

    private func setCloseSearchVisible(_ visible: Bool) {
        guard closeSearchButton.isHidden == visible else { return }
        let changes = {
            self.closeSearchButton.isHidden = !visible
            self.closeSearchButton.alpha = visible ? 1 : 0
            self.headerStack.layoutIfNeeded()
        }
        guard view.window != nil, !UIAccessibility.isReduceMotionEnabled else { return changes() }
        UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState], animations: changes)
    }

    private func updateShortcutsVisibility() {
        guard let shortcutStrip else { return }
        let hidden = !query.isEmpty
        guard shortcutStrip.isHidden != hidden else { return }
        shortcutStrip.isHidden = hidden
        invalidateCollapsedHeight()
    }

    override func apply(state: NavigatorState) {
        defer { lastState = state }
        guard let lastState else { return }
        let relevantChanged = lastState.favoritePlaceIDs != state.favoritePlaceIDs
            || lastState.recentPlaceIDs != state.recentPlaceIDs
            || lastState.lessonContext != state.lessonContext
            || lastState.visibleFloor != state.visibleFloor
        if relevantChanged, query.isEmpty { reload(animated: true) }
    }

    private func reload(animated: Bool) {
        var snapshot = NSDiffableDataSourceSnapshot<HomeSection, HomeItem>()
        if query.isEmpty {
            appendDefaultSections(to: &snapshot)
        } else {
            appendResults(for: query, to: &snapshot)
        }
        sections = snapshot.sectionIdentifiers
        dataSource.apply(snapshot, animatingDifferences: animated && !UIAccessibility.isReduceMotionEnabled)
    }

    private func appendDefaultSections(to snapshot: inout NSDiffableDataSourceSnapshot<HomeSection, HomeItem>) {
        let state = viewModel.state

        if case .pickEndpoint = mode {
            snapshot.appendSections([.pickActions])
            var actions: [HomeItem] = [.pickOnMap, .entrance]
            if state.lessonContext.current != nil { actions.append(.currentLesson) }
            snapshot.appendItems(actions, toSection: .pickActions)
        } else if state.lessonContext.next != nil {
            snapshot.appendSections([.lesson])
            snapshot.appendItems([.nextLesson], toSection: .lesson)
        }

        let favorites = state.favoritePlaceIDs.filter { viewModel.place($0) != nil }
        if !favorites.isEmpty {
            snapshot.appendSections([.favorites])
            snapshot.appendItems(favorites.map { .place($0, .favorites) }, toSection: .favorites)
        }

        let recents = state.recentPlaceIDs.filter { viewModel.place($0) != nil }.prefix(5)
        if !recents.isEmpty {
            snapshot.appendSections([.recents])
            snapshot.appendItems(recents.map { .place($0, .recents) }, toSection: .recents)
        }

        snapshot.appendSections([.popular])
        snapshot.appendItems(viewModel.places.popular.map { .place($0.id, .popular) }, toSection: .popular)

        if mode == .browse {
            let floor = state.visibleFloor
            let named = viewModel.namedPlaces(on: floor)
            let all = viewModel.places(for: .floor(floor))
            snapshot.appendSections([.floor(floor)])
            snapshot.appendItems(named.prefix(6).map { .place($0.id, .floor(floor)) }, toSection: .floor(floor))
            snapshot.appendItems([.floorDirectory(floor, count: all.count)], toSection: .floor(floor))
        }
    }

    private func appendResults(for query: String, to snapshot: inout NSDiffableDataSourceSnapshot<HomeSection, HomeItem>) {
        let results = viewModel.searchIndex.search(query)
        guard !results.isEmpty else {
            snapshot.appendSections([.noResults])
            snapshot.appendItems([.noResults(query)], toSection: .noResults)
            return
        }
        if !results.places.isEmpty {
            snapshot.appendSections([.results])
            snapshot.appendItems(results.places.map { .place($0.place.id, .results) }, toSection: .results)
        }
        if !results.people.isEmpty {
            snapshot.appendSections([.people])
            snapshot.appendItems(results.people.compactMap { hit in
                guard case .person(let person, let place) = hit else { return nil }
                return .person(person, place.id)
            }, toSection: .people)
        }
    }

    override func layoutSection(at index: Int, environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection? {
        guard sections.indices.contains(index) else { return nil }
        switch sections[index] {
        case .pickActions, .lesson, .noResults:
            return listSection(environment: environment)
        case .favorites, .recents, .popular, .floor, .results, .people:
            return listSection(hasHeader: true, environment: environment)
        }
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<HomeSection, HomeItem> {
        let listCell = UICollectionView.CellRegistration<NavigatorListCell, HomeItem> { [weak self] cell, _, item in
            self?.configure(cell, with: item)
        }
        let header = UICollectionView.SupplementaryRegistration<NavigatorListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, indexPath in
            self?.configure(header, at: indexPath)
        }

        let dataSource = UICollectionViewDiffableDataSource<HomeSection, HomeItem>(
            collectionView: collectionView
        ) { collectionView, indexPath, item in
            collectionView.dequeueConfiguredReusableCell(using: listCell, for: indexPath, item: item)
        }
        dataSource.supplementaryViewProvider = { [weak self] collectionView, kind, indexPath in
            if let peek = self?.peekView(ofKind: kind, at: indexPath) { return peek }
            return collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        return dataSource
    }

    private func configure(_ header: NavigatorListCell, at indexPath: IndexPath) {
        guard sections.indices.contains(indexPath.section) else { return }
        header.accessories = []
        let text: String
        switch sections[indexPath.section] {
        case .favorites: text = "Избранное"
        case .recents:
            text = "Недавние"
            var clear = UIButton.Configuration.plain()
            clear.title = "Очистить"
            clear.contentInsets = .zero
            clear.baseForegroundColor = .tintColor
            let button = UIButton(configuration: clear, primaryAction: UIAction { [weak self] _ in
                self?.viewModel.clearRecents()
            })
            header.accessories = [.customView(configuration: .init(customView: button, placement: .trailing()))]
        case .popular: text = "Популярные места"
        case .floor(let floor): text = "На \(floor.rawValue) этаже"
        case .results: text = "Места"
        case .people: text = "Сотрудники"
        case .pickActions, .lesson, .noResults: text = ""
        }
        header.contentConfiguration = NavigatorListStyle.header(text)
    }

    private func configure(_ cell: UICollectionViewListCell, with item: HomeItem) {
        cell.contentConfiguration = content(for: item)
        switch item {
        case .place, .person, .floorDirectory:
            cell.accessories = [.disclosureIndicator()]
        case .nextLesson:
            let button = NavigatorActionButton.inline(title: "Маршрут") { [weak self] in
                self?.viewModel.routeToNextLesson()
            }
            cell.accessories = [.customView(configuration: .init(customView: button, placement: .trailing()))]
        case .pickOnMap, .entrance, .currentLesson, .noResults:
            cell.accessories = []
        }
    }

    private func content(for item: HomeItem) -> UIContentConfiguration {
        switch item {
        case .place(let id, _):
            guard let place = viewModel.place(id) else { return UIListContentConfiguration.cell() }
            return UIListContentConfiguration.place(place)

        case .person(let person, let id):
            var content = UIListContentConfiguration.subtitleCell()
            content.text = person.name
            let room = viewModel.place(id).map(MapPlaceFormatter.title(for:))
            content.secondaryText = [person.position, room].compactMap { $0 }.joined(separator: " · ")
            content.secondaryTextProperties.color = NavigatorListStyle.secondaryColor
            content.secondaryTextProperties.numberOfLines = 2
            content.setSymbol("person.fill", tint: NavigatorListStyle.secondaryColor)
            return content

        case .floorDirectory(let floor, let count):
            var content = UIListContentConfiguration.valueCell()
            content.text = "Все помещения \(floor.rawValue) этажа"
            content.textProperties.color = .tintColor
            content.secondaryText = PlaceListCardViewController.countTitle(count)
            content.secondaryTextProperties.color = NavigatorListStyle.secondaryColor
            return content

        case .nextLesson:
            guard let next = viewModel.state.lessonContext.next else { return UIListContentConfiguration.cell() }
            var content = UIListContentConfiguration.subtitleCell()
            content.text = "Следующая пара в \(next.lesson.startTime)"
            content.secondaryText = [next.lesson.cleanSubjectName, MapPlaceFormatter.title(for: next.place), next.place.floor.title]
                .joined(separator: " · ")
            content.secondaryTextProperties.color = NavigatorListStyle.secondaryColor
            content.secondaryTextProperties.numberOfLines = 2
            content.setSymbol("graduationcap.fill", tint: NavigatorListStyle.accentColor)
            return content

        case .pickOnMap:
            return actionContent(
                title: "Указать на карте",
                detail: "Коснитесь плана в нужном месте",
                symbol: "hand.tap.fill"
            )
        case .entrance:
            return actionContent(
                title: "Главный вход",
                detail: viewModel.service.map.entrance.map(MapPlaceFormatter.location(for:)) ?? "1 этаж",
                symbol: "door.left.hand.open"
            )
        case .currentLesson:
            let current = viewModel.state.lessonContext.current
            return actionContent(
                title: "Аудитория пары",
                detail: current.map { "\($0.lesson.cleanSubjectName) · \(MapPlaceFormatter.title(for: $0.place))" } ?? "Идущая сейчас пара",
                symbol: "graduationcap.fill"
            )

        case .noResults(let query):
            var content = UIListContentConfiguration.subtitleCell()
            content.text = "Ничего не нашлось"
            content.secondaryText = "По запросу «\(query)» нет мест. Попробуйте номер аудитории, «деканат» или фамилию."
            content.secondaryTextProperties.color = NavigatorListStyle.secondaryColor
            content.secondaryTextProperties.numberOfLines = 0
            content.setSymbol("magnifyingglass", tint: NavigatorListStyle.secondaryColor)
            return content
        }
    }

    private func actionContent(title: String, detail: String, symbol: String) -> UIListContentConfiguration {
        var content = UIListContentConfiguration.subtitleCell()
        content.text = title
        content.textProperties.color = .tintColor
        content.secondaryText = detail
        content.secondaryTextProperties.color = NavigatorListStyle.secondaryColor
        content.secondaryTextProperties.numberOfLines = 2
        content.setSymbol(symbol, tint: NavigatorListStyle.accentColor)
        return content
    }
}

extension HomeCardViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let item = dataSource.itemIdentifier(for: indexPath) else { return }

        switch (item, mode) {
        case (.pickOnMap, .pickEndpoint(let role)):
            viewModel.beginPickingOnMap(for: role)
        case (.entrance, .pickEndpoint(let role)):
            viewModel.chooseEntrance(for: role)
        case (.currentLesson, .pickEndpoint(let role)):
            viewModel.chooseCurrentLesson(for: role)
        case (.place(let id, _), .pickEndpoint(let role)), (.person(_, let id), .pickEndpoint(let role)):
            searchField.resignFirstResponder()
            viewModel.chooseEndpoint(id, for: role)
        case (.place(let id, _), .browse), (.person(_, let id), .browse):
            searchField.resignFirstResponder()
            viewModel.selectPlace(id)
        case (.nextLesson, _):
            if let next = viewModel.state.lessonContext.next { viewModel.selectPlace(next.place.id) }
        case (.floorDirectory, _):
            viewModel.openFloorDirectory()
        default:
            break
        }
    }
}

extension HomeCardViewController: UISearchTextFieldDelegate {
    func textFieldDidBeginEditing(_ textField: UITextField) {
        setCloseSearchVisible(true)
        onBeginSearch?()
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        if query.isEmpty { setCloseSearchVisible(false) }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}

