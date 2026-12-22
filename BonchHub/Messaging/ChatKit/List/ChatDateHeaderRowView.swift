import UIKit

final class ChatDateHeaderRowView: TimelineRowView {
    static let kind = "dateHeader"

    private enum Layout {
        static let font = UIFont.systemFont(ofSize: 13, weight: .medium)
        static let chipHorizontalPadding: CGFloat = 10
        static let chipVerticalPadding: CGFloat = 5
        static let topInset: CGFloat = 12
        static let bottomInset: CGFloat = 10

        static var chipHeight: CGFloat {
            ceil(font.lineHeight) + chipVerticalPadding * 2
        }
    }

    private let chipView = UIView()
    private let titleLabel = UILabel()

    init() {
        super.init(reuseKind: Self.kind)

        backgroundColor = .clear

        chipView.backgroundColor = ChatPalette.dateChipFill
        chipView.layer.cornerRadius = 12

        titleLabel.font = Layout.font
        titleLabel.textColor = ChatPalette.dateChipText
        titleLabel.textAlignment = .center

        chipView.addSubview(titleLabel)
        addSubview(chipView)
    }

    static var height: CGFloat {
        Layout.topInset + Layout.chipHeight + Layout.bottomInset
    }

    func configure(title: String) {
        titleLabel.text = title
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let textWidth = ceil(
            (titleLabel.text as NSString? ?? "").size(withAttributes: [.font: Layout.font]).width
        )
        let chipWidth = min(
            bounds.width,
            textWidth + Layout.chipHorizontalPadding * 2
        )

        chipView.frame = CGRect(
            x: ((bounds.width - chipWidth) / 2).rounded(),
            y: Layout.topInset,
            width: chipWidth,
            height: Layout.chipHeight
        )
        titleLabel.frame = chipView.bounds.insetBy(
            dx: Layout.chipHorizontalPadding,
            dy: Layout.chipVerticalPadding
        )
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: Self.height)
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

        let group = CAAnimationGroup()
        group.animations = [
            animation("opacity", from: 0.0, to: 1.0),
            animation("transform.scale", from: 0.88, to: 1.0)
        ]
        group.duration = duration
        group.fillMode = .backwards
        group.isRemovedOnCompletion = true
        ChatAnimationFrameRate.request(group, for: chipView)

        chipView.layer.add(group, forKey: "appearance")
    }
}
