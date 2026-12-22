import UIKit

final class ChatAttachmentView: UIControl {
    private enum Layout {
        static let padding: CGFloat = 10
        static let iconSide: CGFloat = 36
        static let iconGlyphSide: CGFloat = 18
        static let labelSpacing: CGFloat = 2
        static let titleFont = UIFont.systemFont(ofSize: 15, weight: .semibold)
        static let subtitleFont = UIFont.systemFont(ofSize: 13, weight: .regular)
        static let titleMaximumLines = 2

        static func labelsWidth(forContentWidth width: CGFloat) -> CGFloat {
            max(20, width - padding * 3 - iconSide)
        }
    }

    private let iconContainerView = UIView()
    private let iconImageView = UIImageView()
    private let fileNameLabel = UILabel()
    private let subtitleLabel = UILabel()

    private var fileURL: URL?

    override init(frame: CGRect) {
        super.init(frame: frame)

        layer.cornerRadius = 14
        isUserInteractionEnabled = true
        accessibilityTraits = [.button]

        iconContainerView.layer.cornerRadius = Layout.iconSide / 2
        iconImageView.contentMode = .scaleAspectFit
        iconImageView.tintColor = .white

        fileNameLabel.font = Layout.titleFont
        fileNameLabel.numberOfLines = Layout.titleMaximumLines

        subtitleLabel.font = Layout.subtitleFont
        subtitleLabel.text = "Открыть файл"

        iconContainerView.addSubview(iconImageView)
        addSubview(iconContainerView)
        addSubview(fileNameLabel)
        addSubview(subtitleLabel)

        addTarget(self, action: #selector(openFile), for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    static func height(for fileName: String, width: CGFloat) -> CGFloat {
        let labelsWidth = Layout.labelsWidth(forContentWidth: width)
        let labelsHeight = titleHeight(for: fileName, width: labelsWidth)
            + Layout.labelSpacing
            + ceil(Layout.subtitleFont.lineHeight)

        return max(Layout.iconSide, labelsHeight) + Layout.padding * 2
    }

    private static func titleHeight(for fileName: String, width: CGFloat) -> CGFloat {
        let measured = (fileName as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: Layout.titleFont],
            context: nil
        ).height

        let maximumHeight = ceil(Layout.titleFont.lineHeight) * CGFloat(Layout.titleMaximumLines)
        return min(ceil(measured), maximumHeight)
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        iconContainerView.frame = CGRect(
            x: Layout.padding,
            y: (bounds.height - Layout.iconSide) / 2,
            width: Layout.iconSide,
            height: Layout.iconSide
        )
        iconImageView.frame = CGRect(
            x: (Layout.iconSide - Layout.iconGlyphSide) / 2,
            y: (Layout.iconSide - Layout.iconGlyphSide) / 2,
            width: Layout.iconGlyphSide,
            height: Layout.iconGlyphSide
        )

        let labelsX = Layout.padding * 2 + Layout.iconSide
        let labelsWidth = Layout.labelsWidth(forContentWidth: bounds.width)
        let titleHeight = Self.titleHeight(for: fileNameLabel.text ?? "", width: labelsWidth)
        let subtitleHeight = ceil(Layout.subtitleFont.lineHeight)
        let labelsHeight = titleHeight + Layout.labelSpacing + subtitleHeight
        let labelsY = (bounds.height - labelsHeight) / 2

        fileNameLabel.frame = CGRect(x: labelsX, y: labelsY, width: labelsWidth, height: titleHeight)
        subtitleLabel.frame = CGRect(
            x: labelsX,
            y: labelsY + titleHeight + Layout.labelSpacing,
            width: labelsWidth,
            height: subtitleHeight
        )
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -6, dy: -6).contains(point)
    }

    func configure(attachment: ChatBubbleAttachment, isIncoming: Bool) {
        let fileName = attachment.fileName
        let fileURL = attachment.fileURL

        fileNameLabel.text = fileName
        self.fileURL = fileURL

        let accentColor = isIncoming ? ChatPalette.incomingAccent : ChatPalette.outgoingAccent
        let fillColor = isIncoming ? ChatPalette.attachmentIncomingFill : ChatPalette.attachmentOutgoingFill
        let iconFillColor = isIncoming ? accentColor : ChatPalette.outgoingAttachmentIconFill
        let iconTintColor = isIncoming ? ChatPalette.incomingAttachmentIconTint : accentColor
        let titleColor = isIncoming ? accentColor : UIColor.white
        let subtitleColor = isIncoming ? accentColor.withAlphaComponent(0.8) : UIColor.white.withAlphaComponent(0.78)

        backgroundColor = fillColor
        iconContainerView.backgroundColor = iconFillColor
        fileNameLabel.textColor = titleColor
        subtitleLabel.textColor = subtitleColor
        subtitleLabel.text = fileURL == nil ? "Ссылка недоступна" : "Открыть файл"
        iconImageView.tintColor = iconTintColor
        iconImageView.image = UIImage(systemName: FileKind(fileName: fileName).symbolName)
        isEnabled = fileURL != nil
        alpha = fileURL == nil ? 0.72 : 1
        accessibilityLabel = fileName
        accessibilityHint = fileURL == nil ? "Ссылка на файл недоступна" : "Открывает вложенный файл"
    }

    @objc
    private func openFile() {
        guard let fileURL else { return }
        UIApplication.shared.open(fileURL)
    }
}
