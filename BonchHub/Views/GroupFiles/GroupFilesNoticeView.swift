import UIKit

final class GroupFilesNoticeView: UIView {
    enum Style {
        case header
        case footer
    }

    private static let horizontalMargin: CGFloat = 20

    private let label = UILabel()
    private let style: Style
    private var text: String?
    private var symbolName: String?

    init(style: Style) {
        self.style = style
        super.init(frame: .zero)

        clipsToBounds = true
        directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: 12,
            leading: Self.horizontalMargin,
            bottom: 12,
            trailing: Self.horizontalMargin
        )

        label.numberOfLines = 0
        label.textColor = .secondaryLabel
        label.font = .preferredFont(forTextStyle: style == .header ? .subheadline : .footnote)
        label.textAlignment = style == .header ? .natural : .center
        label.adjustsFontForContentSizeCategory = true
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        let bottom = label.bottomAnchor.constraint(equalTo: layoutMarginsGuide.bottomAnchor)
        bottom.priority = .defaultHigh
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: layoutMarginsGuide.topAnchor),
            bottom,
            label.leadingAnchor.constraint(equalTo: layoutMarginsGuide.leadingAnchor),
            label.trailingAnchor.constraint(equalTo: layoutMarginsGuide.trailingAnchor)
        ])

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: GroupFilesNoticeView, _) in
            view.renderText()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(text: String, systemImage: String?) {
        guard text != self.text || systemImage != symbolName else { return }
        self.text = text
        symbolName = systemImage
        renderText()
    }

    func fittingHeight(width: CGFloat) -> CGFloat {
        systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
    }

    private func renderText() {
        guard let text else { return }

        guard let symbolName, let icon = UIImage(systemName: symbolName) else {
            label.text = text
            return
        }

        let attachment = NSTextAttachment(image: icon.withTintColor(.secondaryLabel, renderingMode: .alwaysOriginal))
        let string = NSMutableAttributedString(attachment: attachment)
        string.append(NSAttributedString(string: "  \(text)", attributes: [
            .foregroundColor: UIColor.secondaryLabel,
            .font: label.font as Any
        ]))
        label.attributedText = string
    }
}
