import UIKit

final class GroupFileMessageView: UIControl {
    var onToggle: (() -> Void)?
    var onOpenLink: ((URL) -> Void)?

    private(set) var isExpanded = false
    private(set) var isTruncated = false
    var canToggle: Bool { isExpanded || isTruncated }

    static let collapsedLineCount = 3

    private let textView = LinkOnlyTextView(usingTextLayoutManager: false)
    private let moreLabel = UILabel()
    private let collapseLabel = UILabel()

    private var message: LKMessageText = .empty
    private var displayText = NSAttributedString()
    private var collapsedBottom: NSLayoutConstraint!
    private var expandedBottom: NSLayoutConstraint!
    private var transitionHeight: NSLayoutConstraint!
    private(set) var isInTransition = false
    private var measuredWidth: CGFloat = -1

    private enum Layout {
        static let insets = NSDirectionalEdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)
        static let cornerRadius: CGFloat = 12
        static let moreSpacing: CGFloat = 4
        static let collapseTopSpacing: CGFloat = 4
        static let paragraphSpacing: CGFloat = 8
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setUp()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setUp() {
        layer.cornerRadius = Layout.cornerRadius
        layer.cornerCurve = .continuous
        clipsToBounds = true
        backgroundColor = Self.fill(highlighted: false)

        textView.isEditable = false
        textView.isSelectable = true
        textView.isScrollEnabled = false
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.linkTextAttributes = [.foregroundColor: UIColor.tintColor]
        textView.delegate = self
        textView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(textView)

        configure(moreLabel, text: "ещё")
        moreLabel.textAlignment = .right
        moreLabel.isHidden = true
        textView.addSubview(moreLabel)

        configure(collapseLabel, text: "Свернуть")
        collapseLabel.isHidden = true
        collapseLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(collapseLabel)

        let insets = Layout.insets
        collapsedBottom = textView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -insets.bottom)
        expandedBottom = collapseLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -insets.bottom)
        transitionHeight = heightAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: topAnchor, constant: insets.top),
            textView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: insets.leading),
            textView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -insets.trailing),
            collapseLabel.topAnchor.constraint(equalTo: textView.bottomAnchor, constant: Layout.collapseTopSpacing),
            collapseLabel.leadingAnchor.constraint(equalTo: textView.leadingAnchor),
            collapsedBottom
        ])

        addAction(UIAction { [weak self] _ in self?.onToggle?() }, for: .touchUpInside)

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: GroupFileMessageView, _) in
            view.render()
        }
    }

    private func configure(_ label: UILabel, text: String) {
        label.text = text
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .tintColor
        label.isAccessibilityElement = false
    }

    private static func fill(highlighted: Bool) -> UIColor {
        highlighted ? .systemFill : .tertiarySystemFill
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            UIView.animate(withDuration: isHighlighted ? 0 : 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.backgroundColor = Self.fill(highlighted: self.isHighlighted)
            }
        }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        guard hit === self else { return hit }
        return canToggle ? self : nil
    }

    func configure(message: LKMessageText, isExpanded: Bool) {
        let messageChanged = message != self.message
        if messageChanged {
            endTextSelection()
        }
        self.message = message
        self.isExpanded = isExpanded
        if messageChanged {
            render()
        } else {
            applyState()
        }
    }

    func beginTransition(expanding: Bool) -> (from: CGFloat, to: CGFloat)? {
        let width = textView.bounds.width
        guard width > 0, expanding != isExpanded || isInTransition else { return nil }
        let from = bounds.height
        isExpanded = expanding

        let container = textView.textContainer
        container.maximumNumberOfLines = 0
        container.lineBreakMode = .byWordWrapping
        container.exclusionPaths = []
        moreLabel.isHidden = true
        collapseLabel.isHidden = false
        measuredWidth = -1

        let to = expanding ? expandedHeight(width: width) : collapsedHeight(width: width)

        collapsedBottom.isActive = false
        expandedBottom.isActive = false
        transitionHeight.constant = from
        transitionHeight.isActive = true
        isInTransition = true
        textView.invalidateIntrinsicContentSize()
        setNeedsLayout()
        updateAccessibility()
        return (from, to)
    }

    func setTransitionHeight(_ height: CGFloat) {
        guard isInTransition else { return }
        transitionHeight.constant = height
    }

    func finishTransition() {
        guard isInTransition else { return }
        guard !isExpanded, window != nil else {
            applyState()
            return
        }
        UIView.transition(with: textView, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.applyState()
            self.layoutIfNeeded()
        }
    }

    private func render() {
        displayText = Self.attributedText(for: message, traits: traitCollection)
        textView.attributedText = displayText
        applyState()
    }

    private func applyState() {
        let container = textView.textContainer
        container.maximumNumberOfLines = isExpanded ? 0 : Self.collapsedLineCount
        container.lineBreakMode = isExpanded ? .byWordWrapping : .byTruncatingTail
        container.exclusionPaths = []
        moreLabel.isHidden = true
        isTruncated = false
        measuredWidth = -1

        collapseLabel.isHidden = !isExpanded
        transitionHeight.isActive = false
        isInTransition = false
        collapsedBottom.isActive = !isExpanded
        expandedBottom.isActive = isExpanded

        textView.invalidateIntrinsicContentSize()
        setNeedsLayout()
        updateAccessibility()
    }

    override func layoutSubviews() {
        UIView.performWithoutAnimation {
            super.layoutSubviews()
            updateTruncation()
        }
    }

    private func updateTruncation() {
        let width = textView.bounds.width
        guard !isExpanded, !isInTransition, width > 0, width != measuredWidth else { return }
        measuredWidth = width

        let container = textView.textContainer
        let layoutManager = textView.layoutManager
        container.exclusionPaths = []
        layoutManager.ensureLayout(for: container)

        let shown = layoutManager.usedRect(for: container).height
        let full = displayText.boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        ).height
        let truncated = full > shown + 0.5
        if truncated != isTruncated {
            isTruncated = truncated
            updateAccessibility()
        }

        guard truncated else {
            moreLabel.isHidden = true
            return
        }

        var lastLine = CGRect.zero
        layoutManager.enumerateLineFragments(forGlyphRange: layoutManager.glyphRange(for: container)) { _, usedRect, _, _, _ in
            lastLine = usedRect
        }

        let labelWidth = ceil(moreLabel.intrinsicContentSize.width)
        let labelFrame = CGRect(x: width - labelWidth, y: lastLine.minY, width: labelWidth, height: lastLine.height)
        let exclusion = CGRect(
            x: labelFrame.minX - Layout.moreSpacing,
            y: lastLine.minY,
            width: labelWidth + Layout.moreSpacing,
            height: lastLine.height
        )
        container.exclusionPaths = [UIBezierPath(rect: exclusion)]
        moreLabel.frame = labelFrame
        moreLabel.isHidden = false
    }

    private func collapsedHeight(width: CGFloat) -> CGFloat {
        let container = textView.textContainer
        let lines = container.maximumNumberOfLines
        let breakMode = container.lineBreakMode
        container.maximumNumberOfLines = Self.collapsedLineCount
        container.lineBreakMode = .byTruncatingTail
        let text = textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        container.maximumNumberOfLines = lines
        container.lineBreakMode = breakMode
        return Layout.insets.top + text + Layout.insets.bottom
    }

    private func expandedHeight(width: CGFloat) -> CGFloat {
        let text = textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let collapse = collapseLabel.intrinsicContentSize.height
        return Layout.insets.top + text + Layout.collapseTopSpacing + collapse + Layout.insets.bottom
    }

    private func updateAccessibility() {
        isAccessibilityElement = true
        accessibilityLabel = message.plainText
        accessibilityTraits = canToggle ? .button : .staticText
        accessibilityHint = isExpanded
            ? "Свернуть сообщение"
            : (isTruncated ? "Показать сообщение полностью" : nil)
        accessibilityCustomActions = message.links.map { link in
            UIAccessibilityCustomAction(name: "Открыть: \(link.title)") { [weak self] _ in
                self?.onOpenLink?(link.url)
                return true
            }
        }
    }

    override func accessibilityActivate() -> Bool {
        guard canToggle else { return false }
        onToggle?()
        return true
    }

    private static func attributedText(for message: LKMessageText, traits: UITraitCollection) -> NSAttributedString {
        let base = UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits)
        let result = NSMutableAttributedString()

        for run in message.runs {
            var attributes: [NSAttributedString.Key: Any] = [
                .font: font(base, bold: run.isBold, italic: run.isItalic),
                .foregroundColor: UIColor.label
            ]
            if let link = run.link {
                attributes[.link] = link
            }
            result.append(NSAttributedString(string: run.text, attributes: attributes))
        }
        return blankLinesAsParagraphSpacing(result)
    }

    private static func blankLinesAsParagraphSpacing(_ text: NSMutableAttributedString) -> NSAttributedString {
        var range = (text.string as NSString).range(of: "\n\n")
        while range.location != NSNotFound {
            text.deleteCharacters(in: NSRange(location: range.location + 1, length: 1))
            let paragraph = (text.string as NSString).paragraphRange(for: NSRange(location: range.location, length: 0))
            let style = NSMutableParagraphStyle()
            style.paragraphSpacing = Layout.paragraphSpacing
            text.addAttribute(.paragraphStyle, value: style, range: paragraph)
            range = (text.string as NSString).range(of: "\n\n")
        }
        return text
    }

    private static func font(_ base: UIFont, bold: Bool, italic: Bool) -> UIFont {
        guard bold || italic else { return base }
        var traits = base.fontDescriptor.symbolicTraits
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        guard let descriptor = base.fontDescriptor.withSymbolicTraits(traits) else { return base }
        return UIFont(descriptor: descriptor, size: base.pointSize)
    }
}

extension GroupFileMessageView {
    var needsExpansionForTextSelection: Bool { !isExpanded && isTruncated }

    var isSelectingText: Bool { textView.isInPlaceSelectionActive }

    @discardableResult
    func beginTextSelection() -> Bool {
        guard !message.isEmpty, !needsExpansionForTextSelection, !isInTransition else { return false }
        textView.beginInPlaceSelection()
        return textView.isInPlaceSelectionActive
    }

    func endTextSelection() {
        textView.endInPlaceSelection()
    }
}

extension GroupFileMessageView: UITextViewDelegate {
    func textViewDidChangeSelection(_ textView: UITextView) {
        self.textView.inPlaceSelectionDidChange()
    }

    func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
        guard case .link(let url) = textItem.content else { return defaultAction }
        return UIAction { [weak self] _ in self?.onOpenLink?(url) }
    }
}

final class LinkOnlyTextView: InPlaceSelectableTextView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        if isInPlaceSelectionActive { return hit }
        return link(at: point) != nil ? hit : nil
    }

    func link(at point: CGPoint) -> URL? {
        guard attributedText.length > 0 else { return nil }
        let location = CGPoint(x: point.x - textContainerInset.left, y: point.y - textContainerInset.top)
        let glyph = layoutManager.glyphIndex(for: location, in: textContainer, fractionOfDistanceThroughGlyph: nil)
        let glyphRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer)
        guard glyphRect.insetBy(dx: -4, dy: -4).contains(location) else { return nil }
        let character = layoutManager.characterIndexForGlyph(at: glyph)
        guard character < attributedText.length else { return nil }
        return attributedText.attribute(.link, at: character, effectiveRange: nil) as? URL
    }
}
