import UIKit

final class MentionLabel: UILabel {
    var mentionColor: UIColor = .systemBlue {
        didSet {
            guard mentionColor != oldValue else { return }
            applyText()
        }
    }

    private var plainText: String = ""
    private var mentionRanges: [(range: NSRange, username: String)] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = true
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setTextWithMentions(_ text: String) {
        guard text != plainText else { return }
        plainText = text
        mentionRanges = Username.mentions(in: text).map { ($0.range, $0.username) }
        applyText()
    }

    private func applyText() {
        guard !mentionRanges.isEmpty else {
            attributedText = nil
            text = plainText
            return
        }

        let attributed = NSMutableAttributedString(
            string: plainText,
            attributes: [
                .font: font ?? .preferredFont(forTextStyle: .body),
                .foregroundColor: textColor ?? .label
            ]
        )
        for mention in mentionRanges where mention.range.location + mention.range.length <= attributed.length {
            attributed.addAttribute(.foregroundColor, value: mentionColor, range: mention.range)
        }
        attributedText = attributed
    }

    @objc
    private func handleTap(_ gesture: UITapGestureRecognizer) {
        guard !mentionRanges.isEmpty, let attributedText else { return }

        let layoutManager = NSLayoutManager()
        let textStorage = NSTextStorage(attributedString: attributedText)
        let textContainer = NSTextContainer(
            size: CGSize(width: bounds.width, height: .greatestFiniteMagnitude)
        )
        textContainer.lineFragmentPadding = 0
        textContainer.lineBreakMode = lineBreakMode
        textContainer.maximumNumberOfLines = numberOfLines
        layoutManager.addTextContainer(textContainer)
        textStorage.addLayoutManager(layoutManager)

        let index = layoutManager.characterIndex(
            for: gesture.location(in: self),
            in: textContainer,
            fractionOfDistanceBetweenInsertionPoints: nil
        )

        guard let mention = mentionRanges.first(where: { NSLocationInRange(index, $0.range) }) else {
            return
        }
        UserProfilePresenter.shared.open(username: mention.username)
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let targetWidth = bounds.width
        guard targetWidth > 0, preferredMaxLayoutWidth != targetWidth else { return }

        preferredMaxLayoutWidth = targetWidth
        invalidateIntrinsicContentSize()
    }
}
