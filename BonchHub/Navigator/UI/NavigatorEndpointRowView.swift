import UIKit

final class NavigatorEndpointRowView: UIControl {
    let role: NavigatorEndpointRole

    var onTap: (() -> Void)?

    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()

    init(role: NavigatorEndpointRole) {
        self.role = role
        super.init(frame: .zero)
        setUpSubviews()
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isHighlighted: Bool {
        didSet {
            UIView.animate(withDuration: 0.15) {
                self.alpha = self.isHighlighted ? 0.55 : 1
            }
        }
    }

    private func setUpSubviews() {
        iconView.image = UIImage(systemName: role.symbolName)
        iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body, scale: .large)
        iconView.tintColor = NavigatorListStyle.steadyColor(role == .origin ? .systemBlue : .systemRed)
        iconView.contentMode = .center
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = .preferredFont(forTextStyle: .body)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0

        detailLabel.font = .preferredFont(forTextStyle: .subheadline)
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.textColor = NavigatorListStyle.secondaryColor
        detailLabel.numberOfLines = 0

        let texts = UIStackView(arrangedSubviews: [titleLabel, detailLabel])
        texts.axis = .vertical
        texts.spacing = 1

        let stack = UIStackView(arrangedSubviews: [iconView, texts])
        stack.axis = .horizontal
        stack.spacing = 14
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.isUserInteractionEnabled = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 28),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: NavigatorCardViewController.contentMargin),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -52),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 56)
        ])

        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    func configure(title: String?, detail: String?) {
        titleLabel.text = title ?? (role == .origin ? "Выберите начало" : "Выберите место")
        titleLabel.textColor = title == nil ? .tintColor : .label
        detailLabel.text = detail
        detailLabel.isHidden = detail == nil
        accessibilityLabel = "\(role.title): \(titleLabel.text ?? "")"
        accessibilityValue = detail
        accessibilityHint = "Изменить"
    }

    @objc private func handleTap() {
        onTap?()
    }
}
