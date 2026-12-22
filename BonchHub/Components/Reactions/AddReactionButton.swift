import UIKit

final class AddReactionButton: UIControl {
    static let size = CGSize(width: 52, height: ChatReactionLayout.buttonHeight)

    private let faceView = UIImageView()
    private let plusView = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)

        backgroundColor = .tertiarySystemFill
        layer.cornerCurve = .continuous

        faceView.image = UIImage(
            systemName: "face.smiling",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .regular)
        )
        faceView.contentMode = .center
        plusView.image = UIImage(
            systemName: "plus",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        )
        plusView.contentMode = .center
        for view in [faceView, plusView] {
            view.tintColor = .secondaryLabel
            view.isUserInteractionEnabled = false
            addSubview(view)
        }

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "Добавить реакцию"
        accessibilityHint = "Открывает меню с реакциями"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2

        let emojiCenter = ChatReactionButtonView.emojiCenter(inButtonOfSize: bounds.size)
        let box = ChatReactionLayout.emojiBoxSide
        faceView.frame = CGRect(x: emojiCenter.x - box / 2, y: emojiCenter.y - box / 2, width: box, height: box)
        let plusX = ChatReactionLayout.countOrigin - 2
        plusView.frame = CGRect(x: plusX, y: 0, width: max(0, bounds.width - plusX - 6), height: bounds.height)
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            UIView.animate(
                withDuration: isHighlighted ? 0.12 : 0.25,
                delay: 0,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.92, y: 0.92) : .identity
            }
        }
    }
}
