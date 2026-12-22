import UIKit

@MainActor
final class OnlineRailBlockView: UIView {
    let rail = OnlineUsersRailView()

    private static let captionSpacing: CGFloat = 6

    private let caption: UIListContentView

    private static var bottomSpacing: CGFloat {
        UIListContentConfiguration.header().directionalLayoutMargins.top
    }

    override init(frame: CGRect) {
        caption = UIListContentView(configuration: Self.captionConfiguration())
        super.init(frame: frame)
        addSubview(caption)
        addSubview(rail)
        clipsToBounds = false

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: OnlineRailBlockView, _) in
            view.caption.configuration = Self.captionConfiguration()
            view.setNeedsLayout()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static func captionConfiguration() -> UIListContentConfiguration {
        var configuration = UIListContentConfiguration.header()
        configuration.text = "Сейчас в сети"
        configuration.directionalLayoutMargins.leading = InsetGroupedMetrics.rowContentMargin
        return configuration
    }

    func height(forWidth width: CGFloat) -> CGFloat {
        let cardInset = InsetGroupedMetrics.cardInset(forWidth: width)
        let captionWidth = max(0, width - cardInset)
        let captionHeight = caption
            .sizeThatFits(CGSize(width: captionWidth, height: .greatestFiniteMagnitude))
            .height
        return captionHeight + Self.captionSpacing + rail.intrinsicHeight + Self.bottomSpacing
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let cardInset = InsetGroupedMetrics.cardInset(forWidth: bounds.width)
        let captionWidth = max(0, bounds.width - cardInset)
        let captionHeight = caption
            .sizeThatFits(CGSize(width: captionWidth, height: .greatestFiniteMagnitude))
            .height

        caption.frame = CGRect(x: cardInset, y: 0, width: captionWidth, height: captionHeight)
        rail.frame = CGRect(
            x: 0,
            y: captionHeight + Self.captionSpacing,
            width: bounds.width,
            height: rail.intrinsicHeight
        )
    }
}
