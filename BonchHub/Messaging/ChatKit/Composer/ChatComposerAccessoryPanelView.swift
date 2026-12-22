import UIKit

struct ChatComposerAccessoryContent: Equatable {
    enum Kind: Equatable {
        case reply
        case edit
        case photo
    }

    let kind: Kind
    let title: String
    let text: String
    var thumbnail: UIImage? = nil
    var progress: Double? = nil
    var isTextWarning = false
}

struct ChatComposerAccessoryColors: Equatable {
    let accent: UIColor
    let primaryText: UIColor
    let control: UIColor
}

final class ChatComposerAccessoryPanelView: UIView {
    static let height: CGFloat = 52

    private enum Layout {
        static let lineFrame = CGRect(x: 12, y: 8, width: 2, height: height - 8 - 6)
        static let contentSpacing: CGFloat = 8
        static let titleY: CGFloat = 10
        static let titleTextSpacing: CGFloat = 1
        static let thumbnailSide: CGFloat = lineFrame.height
        static let thumbnailCornerRadius: CGFloat = 6
        static let closeButtonSide: CGFloat = 44
        static let titleFont = UIFont.systemFont(ofSize: 14, weight: .medium)
        static let textFont = UIFont.systemFont(ofSize: 14, weight: .regular)
    }

    var onClose: (() -> Void)?
    var onTap: (() -> Void)?

    private let lineView = UIView()
    private let titleLabel = UILabel()
    private let textLabel = UILabel()
    private let thumbnailView = UIImageView()
    private let progressView = ChatMediaProgressRingView()
    private let closeIconView = UIImageView(image: ChatComposerAccessoryPanelView.closeIcon)
    private let closeButton = UIButton(type: .custom)
    private let tapGesture = UITapGestureRecognizer()
    private lazy var summaryElement = UIAccessibilityElement(accessibilityContainer: self)

    private(set) var content: ChatComposerAccessoryContent?
    private var colors = ChatComposerAccessoryColors(accent: .tintColor, primaryText: .label, control: .secondaryLabel)

    override init(frame: CGRect) {
        super.init(frame: frame)

        backgroundColor = .clear

        lineView.layer.cornerRadius = Layout.lineFrame.width / 2
        addSubview(lineView)

        thumbnailView.contentMode = .scaleAspectFill
        thumbnailView.clipsToBounds = true
        thumbnailView.layer.cornerRadius = Layout.thumbnailCornerRadius
        thumbnailView.layer.cornerCurve = .continuous
        thumbnailView.isHidden = true
        addSubview(thumbnailView)

        progressView.lineWidth = 2
        progressView.isHidden = true
        thumbnailView.addSubview(progressView)

        titleLabel.font = Layout.titleFont
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        addSubview(titleLabel)

        textLabel.font = Layout.textFont
        textLabel.numberOfLines = 1
        textLabel.lineBreakMode = .byTruncatingTail
        addSubview(textLabel)

        closeIconView.isUserInteractionEnabled = false
        addSubview(closeIconView)
        closeButton.accessibilityLabel = "Отменить"
        closeButton.addTarget(self, action: #selector(handleClose), for: .touchUpInside)
        closeButton.addTarget(self, action: #selector(handleClosePressChange), for: [.touchDown, .touchDragEnter, .touchUpInside, .touchUpOutside, .touchDragExit, .touchCancel])
        addSubview(closeButton)

        tapGesture.addTarget(self, action: #selector(handleTap))
        addGestureRecognizer(tapGesture)

        isAccessibilityElement = false
        accessibilityElements = [summaryElement, closeButton]
        applyColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: Self.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        lineView.frame = Layout.lineFrame
        closeButton.frame = CGRect(
            x: bounds.width - Layout.closeButtonSide,
            y: floor((Self.height - Layout.closeButtonSide) / 2),
            width: Layout.closeButtonSide,
            height: Layout.closeButtonSide
        )
        let iconSize = closeIconView.image?.size ?? .zero
        closeIconView.frame = CGRect(
            x: closeButton.frame.midX - iconSize.width / 2,
            y: closeButton.frame.midY - iconSize.height / 2,
            width: iconSize.width,
            height: iconSize.height
        )

        var contentX = Layout.lineFrame.maxX + Layout.contentSpacing
        thumbnailView.frame = CGRect(
            x: contentX,
            y: Layout.lineFrame.minY,
            width: Layout.thumbnailSide,
            height: Layout.thumbnailSide
        )
        progressView.frame = thumbnailView.bounds
        if !thumbnailView.isHidden {
            contentX = thumbnailView.frame.maxX + Layout.contentSpacing
        }

        let textWidth = max(0, bounds.width - contentX - Layout.closeButtonSide)
        let titleHeight = ceil(Layout.titleFont.lineHeight)
        titleLabel.frame = CGRect(x: contentX, y: Layout.titleY, width: textWidth, height: titleHeight)
        textLabel.frame = CGRect(
            x: contentX,
            y: titleLabel.frame.maxY + Layout.titleTextSpacing,
            width: textWidth,
            height: ceil(Layout.textFont.lineHeight)
        )
        summaryElement.accessibilityFrameInContainerSpace = CGRect(
            x: 0,
            y: 0,
            width: max(0, bounds.width - Layout.closeButtonSide),
            height: bounds.height
        )
    }

    func configure(_ content: ChatComposerAccessoryContent) {
        let previous = self.content
        self.content = content

        titleLabel.text = content.title
        textLabel.text = content.text
        thumbnailView.image = content.thumbnail
        let hadThumbnail = !thumbnailView.isHidden
        thumbnailView.isHidden = content.thumbnail == nil
        applyProgress(content.progress, previous: previous?.progress)
        applyColors()

        switch content.kind {
        case .reply:
            summaryElement.accessibilityLabel = "Ответ. \(content.title): \(content.text)"
        case .edit, .photo:
            summaryElement.accessibilityLabel = "\(content.title). \(content.text)"
        }
        closeButton.accessibilityLabel = content.kind == .photo ? "Убрать фото" : "Отменить"
        if hadThumbnail != !thumbnailView.isHidden {
            setNeedsLayout()
        }
    }

    func apply(colors: ChatComposerAccessoryColors) {
        guard colors != self.colors else { return }
        self.colors = colors
        applyColors()
    }

    private func applyColors() {
        lineView.backgroundColor = colors.accent
        titleLabel.textColor = colors.accent
        textLabel.textColor = content?.isTextWarning == true ? .systemRed : colors.primaryText
        closeIconView.tintColor = colors.control
    }

    private func applyProgress(_ progress: Double?, previous: Double?) {
        guard let progress else {
            guard previous != nil, !progressView.isHidden else {
                progressView.isHidden = true
                return
            }
            UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState]) {
                self.progressView.alpha = 0
            } completion: { finished in
                guard finished, self.content?.progress == nil else { return }
                self.progressView.isHidden = true
            }
            return
        }
        if progressView.isHidden || progressView.alpha < 1 {
            progressView.isHidden = false
            UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState]) {
                self.progressView.alpha = 1
            }
        }
        progressView.setProgress(progress)
    }

    private static let alphaAnimationOptions: UIView.AnimationOptions = [
        .beginFromCurrentState,
        .curveEaseInOut,
        .overrideInheritedDuration,
        .overrideInheritedCurve
    ]

    func animateAppearance() {
        UIView.animate(withDuration: 0.15, delay: 0, options: Self.alphaAnimationOptions) {
            self.alpha = 1
        }
    }

    func animateDisappearance(completion: @escaping () -> Void) {
        UIView.animate(withDuration: 0.2, delay: 0, options: Self.alphaAnimationOptions) {
            self.alpha = 0
        } completion: { _ in
            completion()
        }
    }

    @objc
    private func handleClose() {
        onClose?()
    }

    @objc
    private func handleClosePressChange() {
        let highlighted = closeButton.isHighlighted
        UIView.animate(withDuration: highlighted ? 0.1 : 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.closeIconView.alpha = highlighted ? 0.4 : 1
        }
    }

    @objc
    private func handleTap() {
        onTap?()
    }

    private static let closeIcon: UIImage = {
        let size = CGSize(width: 12, height: 12)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 1, y: 1))
            path.addLine(to: CGPoint(x: size.width - 1, y: size.height - 1))
            path.move(to: CGPoint(x: size.width - 1, y: 1))
            path.addLine(to: CGPoint(x: 1, y: size.height - 1))
            path.lineWidth = 2
            path.lineCapStyle = .round
            UIColor.black.setStroke()
            path.stroke()
        }
        return image.withRenderingMode(.alwaysTemplate)
    }()
}
