import UIKit

final class NavigatorChipView: UIControl {
    struct Content {
        let title: String
        var detail: String?
        let symbol: String
        let symbolTint: UIColor
        var accessibilityLabel: String?
    }

    private let onTap: () -> Void
    private let iconView = UIImageView()
    private let label = UILabel()

    init(content: Content, onTap: @escaping () -> Void) {
        self.onTap = onTap
        super.init(frame: .zero)

        backgroundColor = .quaternarySystemFill
        layer.cornerCurve = .continuous

        iconView.image = PlaceStyle.symbol(content.symbol)
        iconView.tintColor = NavigatorListStyle.steadyColor(content.symbolTint)
        iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .subheadline, scale: .medium)
        iconView.contentMode = .center
        iconView.setContentHuggingPriority(.required, for: .horizontal)

        let font = UIFont.preferredFont(forTextStyle: .subheadline)
        let text = NSMutableAttributedString(string: content.title, attributes: [.font: font, .foregroundColor: UIColor.label])
        if let detail = content.detail {
            text.append(NSAttributedString(string: " · \(detail)", attributes: [.font: font, .foregroundColor: UIColor.secondaryLabel]))
        }
        label.attributedText = text
        label.adjustsFontForContentSizeCategory = true
        label.setContentCompressionResistancePriority(.required, for: .horizontal)

        let stack = UIStackView(arrangedSubviews: [iconView, label])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 6
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 36)
        ])

        addAction(UIAction { [weak self] _ in self?.onTap() }, for: .touchUpInside)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = content.accessibilityLabel ?? [content.title, content.detail].compactMap { $0 }.joined(separator: ", ")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted else { return }
            UIView.animate(withDuration: 0.15, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.alpha = self.isHighlighted ? 0.6 : 1
            }
        }
    }
}

final class NavigatorChipStripView: UIView {
    private let scrollView = UIScrollView()
    private let stack = UIStackView()

    init(outset: CGFloat, inset: CGFloat) {
        super.init(frame: .zero)
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: -outset),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: outset),

            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: inset),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -inset),
            heightAnchor.constraint(equalTo: stack.heightAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setChips(_ chips: [NavigatorChipView]) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        chips.forEach(stack.addArrangedSubview)
        accessibilityElements = chips
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        scrollView.frame.contains(point)
    }
}
