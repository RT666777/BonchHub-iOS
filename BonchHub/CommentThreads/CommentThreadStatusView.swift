import UIKit

final class CommentThreadStatusView: UIView {
    enum Status: Equatable {
        case hidden
        case loading
        case note(String)
        case failure(String)
    }

    var onRetry: (() -> Void)?

    private let stackView = UIStackView()
    private let activityIndicator = UIActivityIndicatorView(style: .medium)
    private let messageLabel = UILabel()
    private let retryButton = UIButton(type: .system)

    private var status: Status = .hidden

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true

        isUserInteractionEnabled = true
        backgroundColor = .clear

        stackView.axis = .vertical
        stackView.alignment = .center
        stackView.spacing = 12

        messageLabel.font = .preferredFont(forTextStyle: .subheadline)
        messageLabel.textColor = .secondaryLabel
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0

        retryButton.setTitle("Повторить", for: .normal)
        retryButton.titleLabel?.font = .preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
        retryButton.addAction(UIAction { [weak self] _ in self?.onRetry?() }, for: .touchUpInside)

        stackView.addArrangedSubview(activityIndicator)
        stackView.addArrangedSubview(messageLabel)
        stackView.addArrangedSubview(retryButton)

        addSubview(stackView)
        stackView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stackView.centerXAnchor.constraint(equalTo: centerXAnchor),
            stackView.centerYAnchor.constraint(equalTo: centerYAnchor),
            stackView.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 32),
            stackView.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -32)
        ])

        apply(.hidden)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === retryButton ? hit : nil
    }

    func apply(_ status: Status) {
        guard status != self.status else { return }
        self.status = status

        switch status {
        case .hidden:
            isHidden = true
            activityIndicator.stopAnimating()

        case .loading:
            isHidden = false
            activityIndicator.startAnimating()
            activityIndicator.isHidden = false
            messageLabel.isHidden = true
            retryButton.isHidden = true

        case let .note(text):
            isHidden = false
            activityIndicator.stopAnimating()
            activityIndicator.isHidden = true
            messageLabel.isHidden = false
            messageLabel.text = text
            retryButton.isHidden = true

        case let .failure(text):
            isHidden = false
            activityIndicator.stopAnimating()
            activityIndicator.isHidden = true
            messageLabel.isHidden = false
            messageLabel.text = text
            retryButton.isHidden = false
        }
    }
}

private extension UIFont {
    func withWeight(_ weight: UIFont.Weight) -> UIFont {
        let descriptor = fontDescriptor.addingAttributes([
            .traits: [UIFontDescriptor.TraitKey.weight: weight]
        ])
        return UIFont(descriptor: descriptor, size: pointSize)
    }
}
