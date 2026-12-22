import UIKit

final class ChatServiceMessageRowView: TimelineRowView {
    static let kind = "service"

    private enum Layout {
        static let font = UIFont.systemFont(ofSize: 13, weight: .medium)
        static let horizontalPadding: CGFloat = 10
        static let verticalPadding: CGFloat = 4
        static let cornerRadius: CGFloat = 12
        static let topInset: CGFloat = 6
        static let bottomInset: CGFloat = 6
        static let sideInset: CGFloat = 40
        static let maximumWidth: CGFloat = 320
        static let photoSide: CGFloat = 96
        static let photoSpacing: CGFloat = 6
    }

    private let chipView = UIView()
    private let textLabel = UILabel()
    private let photoView = ChatThumbnailImageView()
    private var text = ""
    private var hasPhoto = false

    init() {
        super.init(reuseKind: Self.kind)
        backgroundColor = .clear

        chipView.backgroundColor = ChatPalette.dateChipFill
        chipView.layer.cornerRadius = Layout.cornerRadius
        chipView.layer.cornerCurve = .continuous

        textLabel.font = Layout.font
        textLabel.textColor = ChatPalette.dateChipText
        textLabel.textAlignment = .center
        textLabel.numberOfLines = 0

        photoView.layer.cornerRadius = Layout.photoSide / 2
        photoView.layer.cornerCurve = .circular
        photoView.isHidden = true

        chipView.addSubview(textLabel)
        addSubview(chipView)
        addSubview(photoView)
        isAccessibilityElement = true
    }

    static func height(text: String, hasPhoto: Bool, availableWidth: CGFloat) -> CGFloat {
        Layout.topInset
            + chipSize(text: text, availableWidth: availableWidth).height
            + (hasPhoto ? Layout.photoSpacing + Layout.photoSide : 0)
            + Layout.bottomInset
    }

    func configure(text: String, photo: ChatBubbleThumbnail?, imageProvider: ChatMediaImageProviding?) {
        self.text = text
        hasPhoto = photo != nil
        textLabel.text = text
        accessibilityLabel = text
        photoView.isHidden = photo == nil
        photoView.configure(photo, imageProvider: imageProvider)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = Self.chipSize(text: text, availableWidth: bounds.width)
        chipView.frame = CGRect(
            x: ((bounds.width - size.width) / 2).rounded(),
            y: Layout.topInset,
            width: size.width,
            height: size.height
        )
        textLabel.frame = chipView.bounds.insetBy(dx: Layout.horizontalPadding, dy: Layout.verticalPadding)
        photoView.frame = CGRect(
            x: ((bounds.width - Layout.photoSide) / 2).rounded(),
            y: chipView.frame.maxY + Layout.photoSpacing,
            width: Layout.photoSide,
            height: Layout.photoSide
        )
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: Self.height(text: text, hasPhoto: hasPhoto, availableWidth: size.width))
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        photoView.prepareForReuse()
    }

    private static func chipSize(text: String, availableWidth: CGFloat) -> CGSize {
        let maximumTextWidth = max(
            1,
            min(Layout.maximumWidth, availableWidth - Layout.sideInset * 2) - Layout.horizontalPadding * 2
        )
        let bounding = (text as NSString).boundingRect(
            with: CGSize(width: maximumTextWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: Layout.font],
            context: nil
        )
        return CGSize(
            width: ceil(bounding.width) + Layout.horizontalPadding * 2,
            height: max(ceil(bounding.height), ceil(Layout.font.lineHeight)) + Layout.verticalPadding * 2
        )
    }

    func animateAppearance(duration: CFTimeInterval) {
        let timing = CAMediaTimingFunction(controlPoints: 0.33, 0.0, 0.0, 1.0)

        func animation(_ keyPath: String, from: CGFloat, to: CGFloat) -> CABasicAnimation {
            let animation = CABasicAnimation(keyPath: keyPath)
            animation.fromValue = from
            animation.toValue = to
            animation.duration = duration
            animation.timingFunction = timing
            animation.fillMode = .backwards
            return animation
        }

        for view in [chipView, photoView] where !view.isHidden {
            let group = CAAnimationGroup()
            group.animations = [
                animation("opacity", from: 0.0, to: 1.0),
                animation("transform.scale", from: 0.88, to: 1.0)
            ]
            group.duration = duration
            group.fillMode = .backwards
            group.isRemovedOnCompletion = true
            ChatAnimationFrameRate.request(group, for: view)
            view.layer.add(group, forKey: "appearance")
        }
    }
}
