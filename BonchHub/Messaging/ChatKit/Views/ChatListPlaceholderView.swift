import UIKit

final class ChatListPlaceholderView: UIView {
    private let imageView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let actionButton = UIButton(type: .system)

    private var action: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)

        imageView.tintColor = .systemGray2
        imageView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 46, weight: .regular)

        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.textColor = .label
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0

        subtitleLabel.font = .systemFont(ofSize: 15, weight: .regular)
        subtitleLabel.textColor = ChatPalette.listSecondaryText
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 0

        actionButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        actionButton.addTarget(self, action: #selector(handleActionTap), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [imageView, titleLabel, subtitleLabel, actionButton])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 14

        addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -24),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(
        iconName: String,
        title: String,
        subtitle: String? = nil,
        actionTitle: String?,
        action: (() -> Void)?
    ) {
        imageView.image = UIImage(systemName: iconName)
        titleLabel.text = title
        subtitleLabel.text = subtitle
        subtitleLabel.isHidden = subtitle == nil
        self.action = action

        if let actionTitle {
            actionButton.isHidden = false
            actionButton.setTitle(actionTitle, for: .normal)
        } else {
            actionButton.isHidden = true
            actionButton.setTitle(nil, for: .normal)
        }
    }

    @objc
    private func handleActionTap() {
        action?()
    }
}
