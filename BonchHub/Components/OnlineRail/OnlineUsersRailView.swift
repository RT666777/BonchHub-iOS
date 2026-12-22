import UIKit

@MainActor
final class OnlineUsersRailView: UIView {
    var onSelect: ((PublicUserResponse) -> Void)?

    private enum Metrics {
        static let itemSpacing: CGFloat = 14
        static let verticalPadding: CGFloat = 4
        static let labelSpacing: CGFloat = 6

        static let avatarSize: CGFloat = 56
        static let avatarSizeCap: CGFloat = 84
        static let itemWidth: CGFloat = 64
        static let itemWidthCap: CGFloat = 116
    }

    private let collectionView: UICollectionView
    private var dataSource: UICollectionViewDiffableDataSource<Int, String>!

    private var usersByID: [String: PublicUserResponse] = [:]
    private var order: [String] = []
    private var labels: [String: String] = [:]
    private var edgeInset: CGFloat = 0

    override init(frame: CGRect) {
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewLayout())
        super.init(frame: frame)

        collectionView.backgroundColor = .clear
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.alwaysBounceHorizontal = true
        collectionView.clipsToBounds = false
        collectionView.register(OnlineUserRailCell.self, forCellWithReuseIdentifier: OnlineUserRailCell.reuseID)
        collectionView.delegate = self
        collectionView.setCollectionViewLayout(makeLayout(), animated: false)
        addSubview(collectionView)

        dataSource = UICollectionViewDiffableDataSource<Int, String>(
            collectionView: collectionView
        ) { [weak self] collectionView, indexPath, userID in
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: OnlineUserRailCell.reuseID,
                for: indexPath
            ) as! OnlineUserRailCell
            guard let self, let user = usersByID[userID] else { return cell }
            cell.configure(
                user: user,
                label: labels[userID] ?? user.displayName,
                metrics: cellMetrics
            )
            return cell
        }

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: OnlineUsersRailView, _) in
            view.contentSizeCategoryDidChange()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var scaledAvatarSize: CGFloat {
        min(
            UIFontMetrics(forTextStyle: .caption1).scaledValue(for: Metrics.avatarSize),
            Metrics.avatarSizeCap
        )
    }

    private var scaledItemWidth: CGFloat {
        max(
            min(
                UIFontMetrics(forTextStyle: .caption1).scaledValue(for: Metrics.itemWidth),
                Metrics.itemWidthCap
            ),
            scaledAvatarSize + 8
        )
    }

    private var cellMetrics: OnlineUserRailCell.Metrics {
        let avatar = scaledAvatarSize
        return OnlineUserRailCell.Metrics(
            avatarSize: avatar,
            dotDiameter: max(14, avatar * 0.29),
            labelSpacing: Metrics.labelSpacing
        )
    }

    var intrinsicHeight: CGFloat {
        let label = UIFont.preferredFont(forTextStyle: .caption1).lineHeight.rounded(.up)
        return Metrics.verticalPadding * 2 + scaledAvatarSize + Metrics.labelSpacing + label
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: intrinsicHeight)
    }

    private var avatarSideAir: CGFloat {
        (scaledItemWidth - scaledAvatarSize) / 2
    }

    private var cardEdgeInset: CGFloat {
        max(0, InsetGroupedMetrics.cardInset(forWidth: bounds.width) - avatarSideAir)
    }

    private var leadingInset: CGFloat {
        let captionText = InsetGroupedMetrics.cardInset(forWidth: bounds.width)
            + InsetGroupedMetrics.rowContentMargin
        let underCaption = max(0, captionText - avatarSideAir - edgeInset)
        guard !order.isEmpty else { return underCaption }

        let content = CGFloat(order.count) * scaledItemWidth
            + CGFloat(order.count - 1) * Metrics.itemSpacing
        let fits = underCaption + edgeInset + content <= bounds.width - edgeInset
        return fits ? underCaption : 0
    }

    private func railFrame() -> CGRect {
        let leading = leadingInset
        return CGRect(x: leading, y: 0, width: max(0, bounds.width - leading), height: bounds.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let inset = cardEdgeInset
        if inset != edgeInset {
            edgeInset = inset
            collectionView.collectionViewLayout.invalidateLayout()
        }
        collectionView.frame = railFrame()
    }

    private func contentSizeCategoryDidChange() {
        invalidateIntrinsicContentSize()
        collectionView.setCollectionViewLayout(makeLayout(), animated: false)
        setNeedsLayout()
        dataSource.applySnapshotUsingReloadData(currentSnapshot())
    }

    private func makeLayout() -> UICollectionViewLayout {
        let itemWidth = scaledItemWidth
        let item = NSCollectionLayoutItem(
            layoutSize: NSCollectionLayoutSize(
                widthDimension: .absolute(itemWidth),
                heightDimension: .fractionalHeight(1)
            )
        )
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: NSCollectionLayoutSize(
                widthDimension: .absolute(itemWidth),
                heightDimension: .fractionalHeight(1)
            ),
            subitems: [item]
        )
        let configuration = UICollectionViewCompositionalLayoutConfiguration()
        configuration.scrollDirection = .horizontal
        return UICollectionViewCompositionalLayout(sectionProvider: { [weak self] _, _ in
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = Metrics.itemSpacing
            let edge = self?.edgeInset ?? 0
            section.contentInsets = NSDirectionalEdgeInsets(
                top: Metrics.verticalPadding,
                leading: edge,
                bottom: Metrics.verticalPadding,
                trailing: edge
            )
            return section
        }, configuration: configuration)
    }

    func apply(_ users: [PublicUserResponse], animated: Bool) {
        var seen = Set<String>()
        let users = users.filter { seen.insert($0.userId).inserted }

        usersByID = Dictionary(uniqueKeysWithValues: users.map { ($0.userId, $0) })
        labels = OnlineUserLabels.shortNames(
            for: users.map {
                OnlineRosterName(
                    id: $0.userId,
                    firstName: $0.firstName,
                    lastName: $0.lastName,
                    fallback: $0.displayName
                )
            }
        )

        let previousOrder = order
        let newOrder = users.map(\.userId)
        order = newOrder

        var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
        snapshot.appendSections([0])
        snapshot.appendItems(newOrder)
        let changed = newOrder.filter { id in
            previousOrder.contains(id)
        }
        if !changed.isEmpty {
            snapshot.reconfigureItems(changed)
        }

        guard animated else {
            dataSource.applySnapshotUsingReloadData(snapshot)
            collectionView.frame = railFrame()
            return
        }

        PresenceMotion.run { [weak self] in
            guard let self else { return }
            dataSource.apply(snapshot, animatingDifferences: true)
            collectionView.frame = railFrame()
        }
    }

    private func currentSnapshot() -> NSDiffableDataSourceSnapshot<Int, String> {
        var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
        snapshot.appendSections([0])
        snapshot.appendItems(order)
        return snapshot
    }
}

extension OnlineUsersRailView: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        guard
            let userID = dataSource.itemIdentifier(for: indexPath),
            let user = usersByID[userID]
        else { return }
        onSelect?(user)
    }
}
