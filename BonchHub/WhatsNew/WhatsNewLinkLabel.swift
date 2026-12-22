import UIKit

final class WhatsNewLinkLabel: UILabel {
    private var linkRange: NSRange?
    private var onLinkTap: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        numberOfLines = 0
        lineBreakMode = .byWordWrapping
        isUserInteractionEnabled = true
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(
        text: NSAttributedString,
        linkRange: NSRange?,
        linkTitle: String?,
        onLinkTap: (() -> Void)?
    ) {
        attributedText = text
        self.linkRange = linkRange
        self.onLinkTap = onLinkTap

        if let linkRange, linkRange.length > 0, let linkTitle, let onLinkTap {
            accessibilityCustomActions = [
                UIAccessibilityCustomAction(name: linkTitle) { _ in
                    onLinkTap()
                    return true
                }
            ]
        } else {
            accessibilityCustomActions = nil
        }
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard onLinkTap != nil, containsLink(at: recognizer.location(in: self)) else { return }
        onLinkTap?()
    }

    private func containsLink(at point: CGPoint) -> Bool {
        guard let linkRange, linkRange.length > 0, let attributedText else { return false }

        let storage = NSTextStorage(attributedString: attributedText)
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: bounds.width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.lineBreakMode = lineBreakMode
        container.maximumNumberOfLines = numberOfLines
        storage.addLayoutManager(layoutManager)
        layoutManager.addTextContainer(container)
        layoutManager.ensureLayout(for: container)

        let verticalOffset = max(0, (bounds.height - layoutManager.usedRect(for: container).height) / 2)
        let glyphRange = layoutManager.glyphRange(forCharacterRange: linkRange, actualCharacterRange: nil)

        var isInside = false
        layoutManager.enumerateEnclosingRects(
            forGlyphRange: glyphRange,
            withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
            in: container
        ) { rect, stop in
            if rect.offsetBy(dx: 0, dy: verticalOffset).insetBy(dx: -6, dy: -6).contains(point) {
                isInside = true
                stop.pointee = true
            }
        }
        return isInside
    }
}
