import UIKit

final class GroupFileCell: UITableViewCell {
    static let reuseID = "GroupFileCell"

    struct Presentation: Equatable {
        var isContinuation = false
        var isMessageExpanded = false
    }

    var onToggleMessage: (() -> Void)? {
        get { messageView.onToggle }
        set { messageView.onToggle = newValue }
    }

    var onOpenLink: ((URL) -> Void)? {
        get { messageView.onOpenLink }
        set { messageView.onOpenLink = newValue }
    }

    var canToggleMessage: Bool { !messageView.isHidden && messageView.canToggle }

    var messageNeedsExpansionForTextSelection: Bool {
        !messageView.isHidden && messageView.needsExpansionForTextSelection
    }

    @discardableResult
    func beginMessageTextSelection() -> Bool {
        !messageView.isHidden && messageView.beginTextSelection()
    }

    func endMessageTextSelection() {
        messageView.endTextSelection()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        messageView.endTextSelection()
    }

    private let iconContainer = UIView()
    private let iconView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)

    private let fileNameLabel = UILabel()
    private let timestampLabel = UILabel()
    private let titleLine = UIStackView()
    private let headerStack = UIStackView()
    private var metaBySymbol: [String: (label: UILabel, text: String)] = [:]
    private let subjectLabel = UILabel()
    private let senderLabel = UILabel()
    private let messageView = GroupFileMessageView()
    private let unavailableLabel = UILabel()
    private let textStack = UIStackView()

    private enum Layout {
        static let iconColumn: CGFloat = 30
        static let iconGlyphSize: CGFloat = 25
    }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setUp()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setUp() {
        contentView.layer.allowsGroupOpacity = false

        iconView.contentMode = .center
        iconView.translatesAutoresizingMaskIntoConstraints = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        iconContainer.translatesAutoresizingMaskIntoConstraints = false
        iconContainer.addSubview(iconView)
        iconContainer.addSubview(spinner)

        configureLabels()

        [fileNameLabel, timestampLabel].forEach(titleLine.addArrangedSubview)
        titleLine.axis = .horizontal
        titleLine.alignment = .firstBaseline
        titleLine.spacing = 8

        headerStack.axis = .vertical
        headerStack.alignment = .leading
        headerStack.spacing = 2
        [titleLine, subjectLabel, senderLabel].forEach(headerStack.addArrangedSubview)

        textStack.axis = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2
        [headerStack, messageView, unavailableLabel].forEach(textStack.addArrangedSubview)

        textStack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(iconContainer)
        contentView.addSubview(textStack)

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (cell: GroupFileCell, _) in
            for (symbol, meta) in cell.metaBySymbol {
                cell.setMeta(meta.text, symbol: symbol, on: meta.label, visible: true)
            }
        }

        let margins = contentView.layoutMarginsGuide
        let textBottom = textStack.bottomAnchor.constraint(equalTo: margins.bottomAnchor, constant: -4)
        textBottom.priority = UILayoutPriority(749)
        NSLayoutConstraint.activate([
            iconContainer.widthAnchor.constraint(equalToConstant: Layout.iconColumn),
            iconContainer.heightAnchor.constraint(equalToConstant: Layout.iconColumn),
            iconContainer.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            iconContainer.centerYAnchor.constraint(equalTo: headerStack.centerYAnchor),
            iconView.centerXAnchor.constraint(equalTo: iconContainer.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconContainer.centerYAnchor),
            spinner.centerXAnchor.constraint(equalTo: iconContainer.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: iconContainer.centerYAnchor),

            textStack.leadingAnchor.constraint(equalTo: iconContainer.trailingAnchor, constant: 12),
            textStack.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            textStack.topAnchor.constraint(equalTo: margins.topAnchor, constant: 4),
            textBottom,
            messageView.widthAnchor.constraint(equalTo: textStack.widthAnchor)
        ])
    }

    private func configureLabels() {
        fileNameLabel.font = Self.semibold(.body)
        fileNameLabel.numberOfLines = 1
        fileNameLabel.lineBreakMode = .byTruncatingMiddle
        fileNameLabel.adjustsFontForContentSizeCategory = true
        fileNameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        fileNameLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

        timestampLabel.font = .preferredFont(forTextStyle: .caption1)
        timestampLabel.textColor = .secondaryLabel
        timestampLabel.adjustsFontForContentSizeCategory = true
        timestampLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        timestampLabel.setContentHuggingPriority(.required, for: .horizontal)

        [subjectLabel, senderLabel].forEach {
            $0.font = .preferredFont(forTextStyle: .subheadline)
            $0.textColor = .secondaryLabel
            $0.numberOfLines = 1
        }

        unavailableLabel.font = .preferredFont(forTextStyle: .caption1)
        unavailableLabel.numberOfLines = 1

        [subjectLabel, senderLabel, unavailableLabel].forEach {
            $0.adjustsFontForContentSizeCategory = true
        }
    }

    func configure(
        with item: GroupFileItem,
        isLoading: Bool,
        grouping: GroupFilesGrouping,
        presentation: Presentation
    ) {
        if isLoading {
            iconView.isHidden = true
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
            iconView.isHidden = false
            let config = UIImage.SymbolConfiguration(pointSize: Layout.iconGlyphSize)
                .applying(UIImage.SymbolConfiguration(hierarchicalColor: item.kind.uiTint))
            iconView.image = UIImage(systemName: item.kind.symbolName, withConfiguration: config)
        }

        fileNameLabel.text = item.title
        timestampLabel.text = timestamp(for: item)

        let showsContext = !presentation.isContinuation
        setMeta(item.subject, symbol: "book.closed", on: subjectLabel, visible: showsContext && showsSubject(item, grouping))
        setMeta(item.sender, symbol: "person", on: senderLabel, visible: showsContext && showsSender(item, grouping))

        let showsMessage = showsContext && !item.message.isEmpty
        messageView.isHidden = !showsMessage
        if showsMessage {
            messageView.configure(message: item.message, isExpanded: presentation.isMessageExpanded)
        }

        textStack.setCustomSpacing(showsMessage ? 8 : 2, after: headerStack)

        unavailableLabel.isHidden = item.isAvailable
        if !item.isAvailable {
            unavailableLabel.attributedText = Self.unavailableText()
        }

        contentView.alpha = item.isAvailable ? 1 : 0.6
        selectionStyle = item.isAvailable ? .default : .none
    }

    func beginMessageTransition(expanding: Bool) -> (from: CGFloat, to: CGFloat)? {
        guard !messageView.isHidden else { return nil }
        return messageView.beginTransition(expanding: expanding)
    }

    var isInMessageTransition: Bool { messageView.isInTransition }

    func setMessageTransitionHeight(_ height: CGFloat) {
        messageView.setTransitionHeight(height)
    }

    func finishMessageTransition() {
        messageView.finishTransition()
    }

    private func setMeta(_ text: String, symbol: String, on label: UILabel, visible: Bool) {
        label.isHidden = !visible
        metaBySymbol[symbol] = visible ? (label, text) : nil
        guard visible else { return }
        let font = UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traitCollection)
        let icon = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(font: font, scale: .small))?
            .withTintColor(.tertiaryLabel, renderingMode: .alwaysOriginal)
        let string = NSMutableAttributedString()
        if let icon {
            string.append(NSAttributedString(attachment: NSTextAttachment(image: icon)))
            string.append(NSAttributedString(string: " "))
        }
        string.append(NSAttributedString(string: text))
        string.addAttributes([.font: font, .foregroundColor: UIColor.secondaryLabel], range: NSRange(location: 0, length: string.length))
        label.attributedText = string
        label.accessibilityLabel = text
    }

    private func showsSubject(_ item: GroupFileItem, _ grouping: GroupFilesGrouping) -> Bool {
        !item.subject.isEmpty && grouping != .subject
    }

    private func showsSender(_ item: GroupFileItem, _ grouping: GroupFilesGrouping) -> Bool {
        !item.sender.isEmpty && grouping != .sender
    }

    private func timestamp(for item: GroupFileItem) -> String {
        guard let sentAt = item.sentAt else { return item.rawDate }
        return GroupFileDateLabel.timestamp(for: sentAt, hasTime: item.hasSentTime)
    }

    private static func unavailableText() -> NSAttributedString {
        let config = UIImage.SymbolConfiguration(textStyle: .caption1)
        let icon = UIImage(systemName: "exclamationmark.triangle", withConfiguration: config)?
            .withTintColor(.systemOrange, renderingMode: .alwaysOriginal)
        let attachment = NSTextAttachment()
        attachment.image = icon

        let string = NSMutableAttributedString(attachment: attachment)
        string.append(NSAttributedString(
            string: "  Ссылка недоступна",
            attributes: [
                .foregroundColor: UIColor.systemOrange,
                .font: UIFont.preferredFont(forTextStyle: .caption1)
            ]
        ))
        return string
    }

    private static func semibold(_ style: UIFont.TextStyle) -> UIFont {
        let base = UIFont.preferredFont(forTextStyle: style)
        let descriptor = base.fontDescriptor.addingAttributes([
            .traits: [UIFontDescriptor.TraitKey.weight: UIFont.Weight.semibold]
        ])
        return UIFont(descriptor: descriptor, size: base.pointSize)
    }
}
