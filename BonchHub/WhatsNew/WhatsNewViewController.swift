import UIKit

final class WhatsNewViewController: UIViewController {
    var onContinue: (() -> Void)?
    var onOpenLink: (URL) -> Void = { url in
        UIApplication.shared.open(url)
    }
    var onDidAppear: (() -> Void)?

    private let page: WhatsNewPage

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let titleLabel = UILabel()
    private let footerView = UIView()
    private let footerSeparator = UIView()
    private let continueButton = UIButton(type: .system)
    private var separatorHeightConstraint: NSLayoutConstraint?

    private let usesGlassFooter: Bool = {
        if #available(iOS 26.0, *) { return true }
        return false
    }()

    init(page: WhatsNewPage) {
        self.page = page
        super.init(nibName: nil, bundle: nil)
        isModalInPresentation = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setUpScrollView()
        setUpFooter()
        applyFonts()

        _ = registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: WhatsNewViewController, _) in
            controller.applyFonts()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        onDidAppear?()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        separatorHeightConstraint?.constant = 1 / max(traitCollection.displayScale, 1)
        updateScrollInsets()
        updateFooterSeparator(animated: false)
    }

    override func accessibilityPerformEscape() -> Bool {
        onContinue?()
        return true
    }

    private func setUpScrollView() {
        scrollView.delegate = self
        scrollView.alwaysBounceVertical = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        titleLabel.text = page.title
        titleLabel.textColor = .label
        titleLabel.numberOfLines = 0
        titleLabel.accessibilityTraits = .header
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        contentStack.axis = .vertical
        contentStack.alignment = .fill
        contentStack.spacing = WhatsNewStyle.Metrics.featureSpacing
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        contentStack.addArrangedSubview(titleLabel)
        contentStack.setCustomSpacing(WhatsNewStyle.Metrics.titleBottomSpacing, after: titleLabel)
        for feature in page.features {
            contentStack.addArrangedSubview(
                WhatsNewFeatureRowView(feature: feature) { [weak self] url in
                    self?.onOpenLink(url)
                }
            )
        }

        let content = scrollView.contentLayoutGuide
        let frame = scrollView.frameLayoutGuide

        let fullWidth = contentStack.widthAnchor.constraint(
            equalTo: frame.widthAnchor,
            constant: -2 * WhatsNewStyle.Metrics.horizontalInset
        )
        fullWidth.priority = .required - 1

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            content.widthAnchor.constraint(equalTo: frame.widthAnchor),

            contentStack.topAnchor.constraint(
                equalTo: content.topAnchor,
                constant: WhatsNewStyle.Metrics.titleTopInset
            ),
            contentStack.bottomAnchor.constraint(
                equalTo: content.bottomAnchor,
                constant: -WhatsNewStyle.Metrics.contentBottomInset
            ),
            contentStack.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            contentStack.leadingAnchor.constraint(
                greaterThanOrEqualTo: content.leadingAnchor,
                constant: WhatsNewStyle.Metrics.horizontalInset
            ),
            contentStack.trailingAnchor.constraint(
                lessThanOrEqualTo: content.trailingAnchor,
                constant: -WhatsNewStyle.Metrics.horizontalInset
            ),
            contentStack.widthAnchor.constraint(
                lessThanOrEqualToConstant: WhatsNewStyle.Metrics.maxContentWidth
            ),
            fullWidth
        ])
    }

    private func setUpFooter() {
        footerView.backgroundColor = usesGlassFooter ? .clear : .systemBackground
        footerView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(footerView)

        footerSeparator.backgroundColor = .separator
        footerSeparator.isHidden = usesGlassFooter
        footerSeparator.alpha = 0
        footerSeparator.translatesAutoresizingMaskIntoConstraints = false
        footerView.addSubview(footerSeparator)

        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) {
            configuration = .prominentGlass()
        } else {
            configuration = .filled()
        }
        configuration.title = page.continueTitle
        configuration.cornerStyle = .capsule
        configuration.baseBackgroundColor = .tintColor
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 20, bottom: 14, trailing: 20)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = WhatsNewStyle.continueButtonTitle
            return attributes
        }
        continueButton.configuration = configuration
        continueButton.translatesAutoresizingMaskIntoConstraints = false
        continueButton.addAction(
            UIAction { [weak self] _ in self?.onContinue?() },
            for: .touchUpInside
        )
        footerView.addSubview(continueButton)

        let fullWidth = continueButton.widthAnchor.constraint(
            equalTo: footerView.widthAnchor,
            constant: -2 * WhatsNewStyle.Metrics.horizontalInset
        )
        fullWidth.priority = .required - 1

        let separatorHeight = footerSeparator.heightAnchor.constraint(equalToConstant: 1)
        separatorHeightConstraint = separatorHeight

        NSLayoutConstraint.activate([
            footerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            footerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            footerView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            footerView.topAnchor.constraint(
                equalTo: continueButton.topAnchor,
                constant: -WhatsNewStyle.Metrics.footerTopSpacing
            ),

            footerSeparator.topAnchor.constraint(equalTo: footerView.topAnchor),
            footerSeparator.leadingAnchor.constraint(equalTo: footerView.leadingAnchor),
            footerSeparator.trailingAnchor.constraint(equalTo: footerView.trailingAnchor),
            separatorHeight,

            continueButton.centerXAnchor.constraint(equalTo: footerView.centerXAnchor),
            continueButton.leadingAnchor.constraint(
                greaterThanOrEqualTo: footerView.leadingAnchor,
                constant: WhatsNewStyle.Metrics.horizontalInset
            ),
            continueButton.widthAnchor.constraint(
                lessThanOrEqualToConstant: WhatsNewStyle.Metrics.maxContentWidth
            ),
            fullWidth,
            continueButton.heightAnchor.constraint(
                greaterThanOrEqualToConstant: WhatsNewStyle.Metrics.continueButtonMinHeight
            ),
            continueButton.bottomAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.bottomAnchor,
                constant: -WhatsNewStyle.Metrics.footerBottomSpacing
            )
        ])
    }

    private func applyFonts() {
        titleLabel.font = WhatsNewStyle.title
        continueButton.setNeedsUpdateConfiguration()
    }

    private func updateScrollInsets() {
        let overlap = max(0, footerView.bounds.height - view.safeAreaInsets.bottom)
        guard abs(scrollView.contentInset.bottom - overlap) > 0.5 else { return }
        scrollView.contentInset.bottom = overlap
        scrollView.verticalScrollIndicatorInsets.bottom = overlap
    }

    private func updateFooterSeparator(animated: Bool) {
        guard !usesGlassFooter else { return }

        let maxOffset = scrollView.contentSize.height
            + scrollView.adjustedContentInset.bottom
            - scrollView.bounds.height
        let isAtBottom = scrollView.contentOffset.y >= maxOffset - 0.5
        let targetAlpha: CGFloat = isAtBottom ? 0 : 1

        guard footerSeparator.alpha != targetAlpha else { return }
        guard animated else {
            footerSeparator.alpha = targetAlpha
            return
        }
        UIView.animate(withDuration: 0.2) {
            self.footerSeparator.alpha = targetAlpha
        }
    }
}

extension WhatsNewViewController: UIScrollViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateFooterSeparator(animated: true)
    }
}
