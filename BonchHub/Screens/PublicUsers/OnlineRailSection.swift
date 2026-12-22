import UIKit

@MainActor
enum OnlineRailSection {
    static func layoutSection(height: CGFloat) -> NSCollectionLayoutSection {
        let size = NSCollectionLayoutSize(
            widthDimension: .fractionalWidth(1),
            heightDimension: .absolute(max(1, height))
        )
        let item = NSCollectionLayoutItem(layoutSize: size)
        let group = NSCollectionLayoutGroup.vertical(layoutSize: size, subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        section.contentInsets = .zero
        return section
    }

    static func prepareEntrance(_ view: UIView, height: CGFloat) {
        UIView.performWithoutAnimation {
            view.transform = CGAffineTransform(translationX: 0, y: -height)
            view.alpha = 0
        }
    }

    static func finishEntrance(_ view: UIView) {
        view.transform = .identity
        view.alpha = 1
    }

    static func startExit(_ view: UIView, height: CGFloat) {
        view.transform = CGAffineTransform(translationX: 0, y: -height)
        view.alpha = 0
    }

    static func settle(_ view: UIView) {
        UIView.performWithoutAnimation {
            view.transform = .identity
            view.alpha = 1
        }
    }
}

@MainActor
final class OnlineRailHostCell: UICollectionViewCell {
    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        contentView.clipsToBounds = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func host(_ view: UIView) {
        guard view.superview !== contentView else { return }
        view.removeFromSuperview()
        contentView.addSubview(view)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for view in contentView.subviews {
            view.bounds = CGRect(origin: .zero, size: contentView.bounds.size)
            view.center = CGPoint(x: contentView.bounds.midX, y: contentView.bounds.midY)
        }
    }
}

