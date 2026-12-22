import Combine
import UIKit

final class AwardsGalleryViewController: UIViewController {
    private let subject: AwardsSubject
    private var awardsById: [UserAward.ID: UserAward] = [:]
    private var orderedIds: [UserAward.ID] = []
    private var storeSubscription: AnyCancellable?

    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<AwardTier, UserAward.ID>!

    init(subject: AwardsSubject) {
        self.subject = subject
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Награды"
        view.backgroundColor = .systemGroupedBackground
        WinterBackdropView.install(in: view, mood: .quiet, base: .systemGroupedBackground)
        navigationItem.rightBarButtonItem = .dismissItem(.close) { [weak self] in
            self?.dismiss(animated: true)
        }

        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: Self.makeLayout())
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        view.addSubview(collectionView)
        configureDataSource()

        storeSubscription = AwardsStore.shared.$awardsByUser
            .map { [subject] in ($0[subject.userId] ?? []).visible(to: subject.audience) }
            .removeDuplicates()
            .sink { [weak self] awards in
                self?.apply(awards)
            }
    }

    private static func makeLayout() -> UICollectionViewCompositionalLayout {
        UICollectionViewCompositionalLayout { _, environment in
            let spacing = AwardsGridLayout.spacing
            let horizontalInset: CGFloat = 16
            let available = environment.container.effectiveContentSize.width - horizontalInset * 2
            let grid = AwardsGridLayout(width: available)

            let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(
                widthDimension: .absolute(grid.side),
                heightDimension: .absolute(grid.side)
            ))
            let group = NSCollectionLayoutGroup.horizontal(
                layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(grid.side)),
                repeatingSubitem: item,
                count: grid.columns
            )
            group.interItemSpacing = .fixed(spacing)

            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = spacing
            section.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: horizontalInset, bottom: 24, trailing: horizontalInset)

            let header = NSCollectionLayoutBoundarySupplementaryItem(
                layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(36)),
                elementKind: UICollectionView.elementKindSectionHeader,
                alignment: .top
            )
            section.boundarySupplementaryItems = [header]
            return section
        }
    }

    private func configureDataSource() {
        let showsOwnerMarks = subject.audience == .owner
        let cellRegistration = UICollectionView.CellRegistration<AwardGalleryCell, UserAward.ID> { [weak self] cell, _, id in
            guard let award = self?.awardsById[id] else { return }
            cell.tile.configure(award, showsOwnerMarks: showsOwnerMarks)
        }

        let headerRegistration = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, indexPath in
            self?.configureHeader(header, section: indexPath.section)
        }

        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) { collectionView, indexPath, id in
            collectionView.dequeueConfiguredReusableCell(using: cellRegistration, for: indexPath, item: id)
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: headerRegistration, for: indexPath)
        }
    }

    private func apply(_ awards: [UserAward]) {
        let previous = awardsById
        awardsById = Dictionary(uniqueKeysWithValues: awards.map { ($0.id, $0) })

        guard !awards.isEmpty else {
            if presentedViewController == nil, viewIfLoaded?.window != nil {
                dismiss(animated: true)
            }
            return
        }

        var snapshot = NSDiffableDataSourceSnapshot<AwardTier, UserAward.ID>()
        for tier in AwardTier.allCases.reversed() {
            let ids = awards.filter { $0.award.tier == tier }.map(\.id)
            guard !ids.isEmpty else { continue }
            snapshot.appendSections([tier])
            snapshot.appendItems(ids, toSection: tier)
        }
        orderedIds = snapshot.itemIdentifiers
        let changed = awards.filter { previous[$0.id] != nil && previous[$0.id] != $0 }.map(\.id)
        snapshot.reconfigureItems(changed.filter { snapshot.indexOfItem($0) != nil })

        let isFirstApply = dataSource.snapshot().numberOfItems == 0
        dataSource.apply(snapshot, animatingDifferences: !isFirstApply) { [weak self] in
            self?.refreshVisibleHeaders()
        }
    }

    private func configureHeader(_ header: UICollectionViewListCell, section: Int) {
        guard let tier = dataSource.sectionIdentifier(for: section) else { return }
        var content = UIListContentConfiguration.header()
        content.text = tier.pluralTitle
        content.secondaryText = "\(dataSource.snapshot().numberOfItems(inSection: tier))"
        content.prefersSideBySideTextAndSecondaryText = true
        content.directionalLayoutMargins.leading = 16
        header.contentConfiguration = content
    }

    private func refreshVisibleHeaders() {
        let kind = UICollectionView.elementKindSectionHeader
        for indexPath in collectionView.indexPathsForVisibleSupplementaryElements(ofKind: kind) {
            guard let header = collectionView.supplementaryView(forElementKind: kind, at: indexPath) as? UICollectionViewListCell else { continue }
            configureHeader(header, section: indexPath.section)
        }
    }
}

extension AwardsGalleryViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard let id = dataSource.itemIdentifier(for: indexPath) else { return }
        HapticManager.shared.impact(.light)
        AwardsPresenter.presentDetail(
            awards: orderedIds.compactMap { awardsById[$0] },
            selectedAwardId: id,
            subject: subject,
            from: collectionView
        )
    }

    func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard subject.audience == .owner,
              let indexPath = indexPaths.first,
              let id = dataSource.itemIdentifier(for: indexPath),
              let award = awardsById[id]
        else { return nil }

        let ownerId = subject.userId
        return UIContextMenuConfiguration(identifier: NSNumber(value: id), previewProvider: nil) { [weak collectionView] _ in
            AwardOwnerMenu.make(for: award, ownerId: ownerId, anchor: collectionView)
        }
    }

    func collectionView(
        _ collectionView: UICollectionView,
        contextMenuConfiguration configuration: UIContextMenuConfiguration,
        highlightPreviewForItemAt indexPath: IndexPath
    ) -> UITargetedPreview? {
        guard let cell = collectionView.cellForItem(at: indexPath) as? AwardGalleryCell else { return nil }
        return AwardTilePreview.targetedPreview(for: cell.tile)
    }
}

private final class AwardGalleryCell: UICollectionViewCell {
    let tile = AwardTileView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        tile.isUserInteractionEnabled = false
        contentView.addSubview(tile)
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        tile.bounds = CGRect(origin: .zero, size: contentView.bounds.size)
        tile.center = CGPoint(x: contentView.bounds.midX, y: contentView.bounds.midY)
    }

    override var isHighlighted: Bool {
        didSet { tile.isHighlighted = isHighlighted }
    }

    override var accessibilityElements: [Any]? {
        get { [tile] }
        set {}
    }
}
