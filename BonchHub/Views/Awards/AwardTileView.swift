import UIKit

final class AwardTileView: UIControl {
    static let cornerRadius: CGFloat = 16

    var cornerRadius: CGFloat = AwardTileView.cornerRadius {
        didSet {
            guard cornerRadius != oldValue else { return }
            layer.cornerRadius = cornerRadius
            backdropView.ringCornerRadius = cornerRadius
        }
    }

    private(set) var userAward: UserAward?
    private var showsOwnerMarks = false

    private let backdropView = AwardBackdropView()
    private let stickerView = AwardStickerView()
    private let ribbonView = AwardRibbonView()
    private let countBadge = AwardCountBadge()
    private let ownerMarkView = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = cornerRadius
        layer.cornerCurve = .continuous
        clipsToBounds = true
        backdropView.ringCornerRadius = cornerRadius
        stickerView.playback = .once
        addSubview(backdropView)
        addSubview(stickerView)
        addSubview(ribbonView)
        addSubview(countBadge)

        ownerMarkView.contentMode = .center
        ownerMarkView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        addSubview(ownerMarkView)

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = "Показать, за что выдана награда"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(_ userAward: UserAward, showsOwnerMarks: Bool) {
        guard userAward != self.userAward || showsOwnerMarks != self.showsOwnerMarks else { return }
        self.userAward = userAward
        self.showsOwnerMarks = showsOwnerMarks
        let award = userAward.award

        backdropView.configure(tier: award.tier, backdrop: userAward.backdrop, placement: .tile)
        stickerView.setSticker(award.sticker)

        if let serial = userAward.serialNumber, let backdrop = userAward.backdrop {
            ribbonView.isHidden = false
            ribbonView.configure(text: "№\(serial)", color: UIColor(rgb: backdrop.patternColor))
        } else {
            ribbonView.isHidden = true
        }

        countBadge.isHidden = userAward.grantCount < 2
        countBadge.configure(count: userAward.grantCount, onColoredBackdrop: userAward.backdrop != nil)

        configureOwnerMark(for: userAward)
        let contentAlpha: CGFloat = showsOwnerMarks && userAward.isHidden ? 0.4 : 1
        backdropView.alpha = contentAlpha
        stickerView.alpha = contentAlpha
        ribbonView.alpha = contentAlpha

        accessibilityLabel = award.title
        accessibilityValue = accessibilityDescription(for: userAward)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = bounds.width
        backdropView.frame = bounds
        let scale = max(traitCollection.displayScale, 1)
        let stickerPixels = (side * 0.74 * scale).rounded()
        let stickerOrigin = ((side * scale - stickerPixels) / 2).rounded() / scale
        stickerView.frame = CGRect(
            x: stickerOrigin,
            y: stickerOrigin,
            width: stickerPixels / scale,
            height: stickerPixels / scale
        )

        let ribbonLength = side * 0.72
        let ribbonThickness = max(16, side * 0.15)
        let ribbonOffset = side * 0.21
        ribbonView.bounds = CGRect(x: 0, y: 0, width: ribbonLength, height: ribbonThickness)
        ribbonView.center = CGPoint(x: side - ribbonOffset, y: ribbonOffset)
        ribbonView.transform = CGAffineTransform(rotationAngle: .pi / 4)

        let badgeSize = countBadge.sizeThatFits(bounds.size)
        countBadge.frame = CGRect(
            x: bounds.maxX - badgeSize.width - 7,
            y: bounds.maxY - badgeSize.height - 7,
            width: badgeSize.width,
            height: badgeSize.height
        )
        ownerMarkView.frame = CGRect(x: 6, y: 6, width: 22, height: 22)
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            UIView.animate(
                withDuration: isHighlighted ? 0.12 : 0.35,
                delay: 0,
                usingSpringWithDamping: isHighlighted ? 1 : 0.6,
                initialSpringVelocity: 0,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.95, y: 0.95) : .identity
            }
        }
    }

    private func configureOwnerMark(for userAward: UserAward) {
        let onColor = userAward.backdrop != nil
        let symbol: String?
        if !showsOwnerMarks {
            symbol = nil
        } else if userAward.isHidden {
            symbol = "eye.slash.fill"
        } else if userAward.isPinned {
            symbol = "pin.fill"
        } else {
            symbol = nil
        }
        ownerMarkView.image = symbol.flatMap { UIImage(systemName: $0) }
        ownerMarkView.tintColor = onColor ? .white : .secondaryLabel
        ownerMarkView.isHidden = symbol == nil
    }

    private func accessibilityDescription(for userAward: UserAward) -> String {
        var parts: [String] = []
        if userAward.award.tier != .common {
            parts.append("\(userAward.award.tier.title) награда")
        }
        if let serial = userAward.serialNumber {
            parts.append("номер \(serial)")
        }
        if userAward.grantCount > 1 {
            parts.append(RussianPlural.counted(userAward.grantCount, "раз", "раза", "раз"))
        }
        if showsOwnerMarks, userAward.isPinned {
            parts.append("закреплена")
        }
        if showsOwnerMarks, userAward.isHidden {
            parts.append("скрыта из профиля")
        }
        return parts.joined(separator: ", ")
    }
}

private final class AwardRibbonView: UIView {
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .bold)
        label.textColor = .white
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.7
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(text: String, color: UIColor) {
        label.text = text
        backgroundColor = color.withAlphaComponent(0.92)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: bounds.width * 0.26, dy: 0)
    }
}

private final class AwardCountBadge: UIView {
    private let label = UILabel()
    private static let insets = UIEdgeInsets(top: 2, left: 6, bottom: 2, right: 6)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.cornerCurve = .continuous
        label.font = UIFont.systemFont(ofSize: 12, weight: .semibold).rounded()
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(count: Int, onColoredBackdrop: Bool) {
        label.text = "×\(count)"
        label.textColor = onColoredBackdrop ? .white : .secondaryLabel
        backgroundColor = onColoredBackdrop ? UIColor.black.withAlphaComponent(0.2) : .tertiarySystemFill
        setNeedsLayout()
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let labelSize = label.sizeThatFits(size)
        return CGSize(
            width: ceil(labelSize.width) + Self.insets.left + Self.insets.right,
            height: ceil(labelSize.height) + Self.insets.top + Self.insets.bottom
        )
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        label.frame = bounds.inset(by: Self.insets)
    }
}

private extension UIFont {
    func rounded() -> UIFont {
        guard let descriptor = fontDescriptor.withDesign(.rounded) else { return self }
        return UIFont(descriptor: descriptor, size: pointSize)
    }
}
