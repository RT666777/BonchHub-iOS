import UIKit

final class WhatsNewFeatureRowView: UIView {
    private let feature: WhatsNewFeature
    private let onOpenLink: (URL) -> Void

    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let detailsLabel = WhatsNewLinkLabel()

    private var iconTopConstraint: NSLayoutConstraint?

    init(feature: WhatsNewFeature, onOpenLink: @escaping (URL) -> Void) {
        self.feature = feature
        self.onOpenLink = onOpenLink
        super.init(frame: .zero)
        setUpSubviews()
        applyContent()

        _ = registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (row: WhatsNewFeatureRowView, _) in
            row.applyContent()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setUpSubviews() {
        shouldGroupAccessibilityChildren = true

        iconView.tintColor = .tintColor
        iconView.contentMode = .center
        iconView.clipsToBounds = false

        titleLabel.numberOfLines = 0
        titleLabel.textColor = .label
        titleLabel.adjustsFontForContentSizeCategory = true

        for label in [titleLabel, detailsLabel] as [UILabel] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }

        for subview in [iconView, titleLabel, detailsLabel] as [UIView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            addSubview(subview)
        }

        let iconTop = iconView.topAnchor.constraint(equalTo: titleLabel.topAnchor)
        iconTopConstraint = iconTop

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor),
            iconView.widthAnchor.constraint(equalToConstant: WhatsNewStyle.Metrics.iconColumnWidth),
            iconTop,

            titleLabel.topAnchor.constraint(equalTo: topAnchor),
            titleLabel.leadingAnchor.constraint(
                equalTo: iconView.trailingAnchor,
                constant: WhatsNewStyle.Metrics.iconTrailingSpacing
            ),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor),

            detailsLabel.topAnchor.constraint(
                equalTo: titleLabel.bottomAnchor,
                constant: WhatsNewStyle.Metrics.featureTitleBottomSpacing
            ),
            detailsLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            detailsLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            detailsLabel.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    private func applyContent() {
        iconView.image = UIImage(
            systemName: feature.symbolName,
            withConfiguration: WhatsNewStyle.iconConfiguration
        )

        titleLabel.font = WhatsNewStyle.featureTitle
        titleLabel.text = feature.title
        let font = titleLabel.font ?? WhatsNewStyle.featureTitle
        iconTopConstraint?.constant = font.ascender - font.capHeight

        let details = WhatsNewStyle.detailsText(for: feature)
        detailsLabel.configure(
            text: details.text,
            linkRange: details.linkRange,
            linkTitle: feature.link?.title,
            onLinkTap: feature.link.map { link in { [onOpenLink] in onOpenLink(link.url) } }
        )
    }
}
