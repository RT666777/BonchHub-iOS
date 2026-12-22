import UIKit

@MainActor
enum InsetGroupedMetrics {
    static func cardInset(forWidth width: CGFloat) -> CGFloat {
        let key = (width * 2).rounded()
        if let cached = cardInsetCache[key] { return cached }

        let measured = measureCardInset(width: width)
        cardInsetCache[key] = measured
        return measured
    }

    static var rowContentMargin: CGFloat {
        UIListContentConfiguration.cell().directionalLayoutMargins.leading
    }

    private static var cardInsetCache: [CGFloat: CGFloat] = [:]

    private static func measureCardInset(width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }

        let configuration = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
        let layout = UICollectionViewCompositionalLayout.list(using: configuration)
        let probe = UICollectionView(
            frame: CGRect(x: 0, y: 0, width: width, height: 200),
            collectionViewLayout: layout
        )
        let source = ProbeDataSource()
        probe.dataSource = source
        probe.register(UICollectionViewListCell.self, forCellWithReuseIdentifier: ProbeDataSource.cellID)
        probe.layoutIfNeeded()

        let inset = withExtendedLifetime(source) {
            layout.layoutAttributesForItem(at: IndexPath(item: 0, section: 0))?.frame.minX
        }

        return inset ?? 0
    }

    private final class ProbeDataSource: NSObject, UICollectionViewDataSource {
        static let cellID = "probe"

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { 1 }

        func collectionView(
            _ collectionView: UICollectionView,
            cellForItemAt indexPath: IndexPath
        ) -> UICollectionViewCell {
            collectionView.dequeueReusableCell(withReuseIdentifier: Self.cellID, for: indexPath)
        }
    }
}
