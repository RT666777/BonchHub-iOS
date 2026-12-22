import UIKit

final class UserMessagingLoadingHeaderView: UIView {
    static let height: CGFloat = 44

    private let indicator = UIActivityIndicatorView(style: .medium)

    override init(frame: CGRect) {
        super.init(frame: frame)

        indicator.color = .systemGray2
        indicator.hidesWhenStopped = true
        addSubview(indicator)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setActive(_ isActive: Bool) {
        if isActive {
            indicator.startAnimating()
        } else {
            indicator.stopAnimating()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        indicator.sizeToFit()
        indicator.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }
}
