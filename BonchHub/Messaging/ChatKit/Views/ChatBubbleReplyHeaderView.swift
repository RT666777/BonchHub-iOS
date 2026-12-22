import UIKit

final class ChatBubbleReplyHeaderView: UIControl {
    private let backgroundView = UIView()
    private let stripeView = UIView()
    private let titleLabel = UILabel()
    private let textLabel = UILabel()
    private var thumbnailView: ChatThumbnailImageView?

    private var metrics: ChatBubbleReplyMetrics?

    override init(frame: CGRect) {
        super.init(frame: frame)

        backgroundView.isUserInteractionEnabled = false
        backgroundView.layer.cornerRadius = ChatLayout.replyCornerRadius
        backgroundView.layer.cornerCurve = .continuous
        backgroundView.clipsToBounds = true
        addSubview(backgroundView)

        stripeView.isUserInteractionEnabled = false
        backgroundView.addSubview(stripeView)

        titleLabel.font = ChatBubbleLayoutEngine.replyTitleFont
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.isUserInteractionEnabled = false
        addSubview(titleLabel)

        textLabel.font = ChatBubbleLayoutEngine.replyTextFont
        textLabel.numberOfLines = 1
        textLabel.lineBreakMode = .byTruncatingTail
        textLabel.isUserInteractionEnabled = false
        addSubview(textLabel)

        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(
        reply: ChatBubbleReply,
        metrics: ChatBubbleReplyMetrics,
        accentColor: UIColor,
        primaryTextColor: UIColor,
        secondaryTextColor: UIColor,
        imageProvider: ChatMediaImageProviding?
    ) {
        self.metrics = metrics

        if let thumbnail = reply.thumbnail, metrics.imageFrame != nil {
            let view = thumbnailView ?? makeThumbnailView()
            view.isHidden = false
            view.configure(thumbnail, imageProvider: imageProvider)
        } else if let thumbnailView {
            thumbnailView.prepareForReuse()
            thumbnailView.isHidden = true
        }

        backgroundView.backgroundColor = accentColor.withAlphaComponent(ChatLayout.replyBackgroundAlpha)
        stripeView.backgroundColor = accentColor

        titleLabel.text = reply.title
        titleLabel.textColor = accentColor

        textLabel.text = reply.text
        textLabel.textColor = reply.isPlaceholder ? secondaryTextColor : primaryTextColor

        accessibilityLabel = "Ответ на сообщение. \(reply.title): \(reply.text)"
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        backgroundView.frame = bounds
        stripeView.frame = CGRect(x: 0, y: 0, width: ChatLayout.replyStripeWidth, height: bounds.height)

        guard let metrics else { return }
        titleLabel.frame = metrics.titleFrame
        textLabel.frame = metrics.textFrame
        if let imageFrame = metrics.imageFrame {
            thumbnailView?.frame = imageFrame
        }
    }

    private func makeThumbnailView() -> ChatThumbnailImageView {
        let view = ChatThumbnailImageView()
        view.layer.cornerRadius = ChatBubbleReplyMetrics.imageCornerRadius
        view.isUserInteractionEnabled = false
        addSubview(view)
        thumbnailView = view
        return view
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            UIView.animate(
                withDuration: isHighlighted ? 0.3 : 0.2,
                delay: 0,
                options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseInOut]
            ) {
                self.alpha = self.isHighlighted ? 0.55 : 1.0
            }
        }
    }
}
