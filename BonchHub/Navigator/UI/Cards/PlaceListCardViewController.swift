import UIKit

private nonisolated struct PlaceListSection: Hashable, Sendable {
    let floor: Floor
}

final class PlaceListCardViewController: NavigatorCardViewController {
    private let viewModel: NavigatorViewModel
    private let query: PlaceListQuery

    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private lazy var dataSource = makeDataSource()
    private var shownFloor: Floor?

    init(viewModel: NavigatorViewModel, query: PlaceListQuery) {
        self.viewModel = viewModel
        self.query = query
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private(set) lazy var places: [MapPlace] = viewModel.places(for: query)

    override func viewDidLoad() {
        super.viewDidLoad()

        titleLabel.text = query.title
        let count = places.count
        subtitleLabel.text = count == 0 ? "Ничего не найдено" : Self.countTitle(count)
        headerStack.addArrangedSubview(
            makeTitleRow(title: titleLabel, subtitle: subtitleLabel) { [weak self] in
                self?.viewModel.closeTopCard()
            }
        )

        collectionView.delegate = self
        reload(currentFloor: viewModel.state.visibleFloor, animated: false)
    }

    override func layoutSection(at index: Int, environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection? {
        listSection(hasHeader: true, environment: environment)
    }

    override func apply(state: NavigatorState) {
        guard isViewLoaded, state.visibleFloor != shownFloor else { return }
        reload(currentFloor: state.visibleFloor, animated: true)
    }

    private func reload(currentFloor: Floor, animated: Bool) {
        shownFloor = currentFloor
        let grouped = Dictionary(grouping: places, by: \.floor)
        let floors = grouped.keys.sorted {
            if $0 == currentFloor { return true }
            if $1 == currentFloor { return false }
            return $0 < $1
        }

        var snapshot = NSDiffableDataSourceSnapshot<PlaceListSection, MapNodeID>()
        for floor in floors {
            let section = PlaceListSection(floor: floor)
            snapshot.appendSections([section])
            snapshot.appendItems(grouped[floor]?.map(\.id) ?? [], toSection: section)
        }
        dataSource.apply(snapshot, animatingDifferences: animated && !UIAccessibility.isReduceMotionEnabled)
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<PlaceListSection, MapNodeID> {
        let cell = UICollectionView.CellRegistration<NavigatorListCell, MapNodeID> { [weak self] cell, _, id in
            cell.accessories = [.disclosureIndicator()]
            guard let self, let place = self.viewModel.place(id) else { return }
            cell.contentConfiguration = UIListContentConfiguration.place(place, detail: self.detail(for: place))
        }
        let header = UICollectionView.SupplementaryRegistration<NavigatorListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, indexPath in
            guard let self,
                  let section = self.dataSource.sectionIdentifier(for: indexPath.section) else { return }
            header.contentConfiguration = NavigatorListStyle.header(section.floor.title)
        }

        let dataSource = UICollectionViewDiffableDataSource<PlaceListSection, MapNodeID>(
            collectionView: collectionView
        ) { collectionView, indexPath, id in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: id)
        }
        dataSource.supplementaryViewProvider = { [weak self] collectionView, kind, indexPath in
            if let peek = self?.peekView(ofKind: kind, at: indexPath) { return peek }
            return collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        return dataSource
    }

    private func detail(for place: MapPlace) -> String {
        var parts = [MapPlaceFormatter.subtitle(for: place)].compactMap { $0 }
        if place.name != nil, let number = MapPlaceFormatter.roomNumberText(for: place) {
            parts.append(number)
        }
        if parts.isEmpty {
            if let wing = place.wing { parts.append("корпус \(wing)") }
            if let landmark = viewModel.places.landmark(for: place),
               let number = MapPlaceFormatter.roomNumberText(for: landmark) {
                parts.append("рядом с ауд. \(number)")
            }
        }
        return parts.joined(separator: " · ")
    }

    static func countTitle(_ count: Int) -> String {
        let lastTwo = count % 100
        let last = count % 10
        let word: String
        if (11...14).contains(lastTwo) {
            word = "мест"
        } else if last == 1 {
            word = "место"
        } else if (2...4).contains(last) {
            word = "места"
        } else {
            word = "мест"
        }
        return "\(count) \(word)"
    }
}

extension PlaceListCardViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let id = dataSource.itemIdentifier(for: indexPath) else { return }
        viewModel.selectPlace(id)
    }
}
