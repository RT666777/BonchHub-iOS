import UIKit

@MainActor
final class OnlineUserRailCell: UICollectionViewCell {
    static let reuseID = "OnlineUserRailCell"

    struct Metrics: Equatable {
        let avatarSize: CGFloat
        let dotDiameter: CGFloat
        let labelSpacing: CGFloat
    }

    private static let pressFeedbackDuration: TimeInterval = 0.18

    private let avatarView = ChatAvatarView(initialsFontSize: 20)
    private let dotView = PresenceDotView(diameter: 16, ringColor: .systemGroupedBackground)
    private let nameLabel = UILabel()

    private var metrics = Metrics(avatarSize: 56, dotDiameter: 16, labelSpacing: 6)

    override init(frame: CGRect) {
        super.init(frame: frame)

        nameLabel.font = .preferredFont(forTextStyle: .caption1)
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.textColor = .label
        nameLabel.textAlignment = .center
        nameLabel.numberOfLines = 1
        nameLabel.adjustsFontSizeToFitWidth = true
        nameLabel.minimumScaleFactor = 0.85

        contentView.addSubview(avatarView)
        contentView.addSubview(dotView)
        assert(
            dotView.translatesAutoresizingMaskIntoConstraints,
            "кружок присутствия в полке раскладывается кадрами"
        )
        contentView.addSubview(nameLabel)

        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        avatarView.reset()
        dotView.setUserId(nil)
        contentView.alpha = 1
        accessibilityLabel = nil
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            let target: CGFloat = isHighlighted ? 0.55 : 1
            guard !PresenceMotion.isMuted else {
                contentView.alpha = target
                return
            }
            UIView.animate(
                springDuration: Self.pressFeedbackDuration,
                bounce: 0,
                options: [.allowUserInteraction]
            ) { [weak self] in
                self?.contentView.alpha = target
            }
        }
    }

    func configure(user: PublicUserResponse, label: String, metrics: Metrics) {
        if self.metrics != metrics {
            self.metrics = metrics
            setNeedsLayout()
        }

        avatarView.configure(
            name: user.displayName,
            avatarURL: user.avatar_url,
            colorSeed: user.displayName
        )
        dotView.setUserId(user.userId)
        dotView.settleWithoutAnimation()
        nameLabel.text = label
        accessibilityLabel = "\(user.displayName), в сети"
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let width = contentView.bounds.width
        let avatar = metrics.avatarSize
        avatarView.frame = CGRect(
            x: ((width - avatar) / 2).rounded(),
            y: 0,
            width: avatar,
            height: avatar
        )

        let dot = metrics.dotDiameter
        dotView.frame = CGRect(
            x: avatarView.frame.maxX - dot,
            y: avatarView.frame.maxY - dot,
            width: dot,
            height: dot
        )

        let labelTop = avatarView.frame.maxY + metrics.labelSpacing
        nameLabel.frame = CGRect(
            x: 0,
            y: labelTop,
            width: width,
            height: max(0, contentView.bounds.height - labelTop)
        )
    }
}
