import UIKit

final class PickOnMapCardViewController: NavigatorCardViewController {
    private let viewModel: NavigatorViewModel
    private let role: NavigatorEndpointRole

    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private var shownHint: String?

    init(viewModel: NavigatorViewModel, role: NavigatorEndpointRole) {
        self.viewModel = viewModel
        self.role = role
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var supportedDetents: Set<NavigatorSheetDetent> { [.collapsed] }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.isHidden = true
        titleLabel.text = role == .origin ? "Где вы?" : "Куда идём?"
        headerStack.addArrangedSubview(
            makeTitleRow(title: titleLabel, subtitle: subtitleLabel) { [weak self] in
                self?.viewModel.closeTopCard()
            }
        )
        apply(state: viewModel.state)
    }

    override func apply(state: NavigatorState) {
        guard isViewLoaded else { return }
        let oldText = subtitleLabel.text
        if let hint = state.pickingHint {
            subtitleLabel.text = hint
            subtitleLabel.textColor = .systemOrange
            if hint != shownHint { UIAccessibility.post(notification: .announcement, argument: hint) }
        } else {
            subtitleLabel.text = "Коснитесь помещения или коридора на карте"
            subtitleLabel.textColor = NavigatorListStyle.secondaryColor
        }
        shownHint = state.pickingHint
        if subtitleLabel.text != oldText { invalidateCollapsedHeight() }
    }
}
