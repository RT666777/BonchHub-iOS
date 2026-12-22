import UIKit

class NavigatorCardViewController: UIViewController, NavigatorSheetContent {
    let headerStack = UIStackView()
    let peekStack = UIStackView()
    private(set) lazy var collectionView: UICollectionView = {
        let view = CardCollectionView(frame: .zero, collectionViewLayout: makeLayout())
        view.onLayout = { [weak self] in self?.updateHeaderInset() }
        return view
    }()

    var onCollapsedHeightChange: (() -> Void)?
    var onEscape: (() -> Void)?

    static let peekElementKind = "navigator.card.peek"

    static let contentMargin: CGFloat = 20

    private static let headerInsets = NSDirectionalEdgeInsets(top: 2, leading: contentMargin, bottom: 10, trailing: 16)
    private static let peekInsets = NSDirectionalEdgeInsets(top: 0, leading: contentMargin, bottom: 12, trailing: contentMargin)
    private static let grabberClearance: CGFloat = 16

    private let headerView = UIView()
    private var legacyHeaderBackdrop: LegacyHeaderBackdropView?
    private var peekRegistration: UICollectionView.SupplementaryRegistration<PeekHostView>!
    private var laidOutPeek: (height: CGFloat, width: CGFloat) = (0, 0)
    private var hasPinnedTopOnce = false
    private var listBottom: NSLayoutConstraint!

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        collectionView.backgroundColor = .clear
        collectionView.contentInsetAdjustmentBehavior = .automatic
        collectionView.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: 0, leading: Self.contentMargin, bottom: 0, trailing: Self.contentMargin
        )
        collectionView.contentInset.bottom = 12
        collectionView.keyboardDismissMode = .onDrag
        collectionView.alwaysBounceVertical = true
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(collectionView)

        peekStack.axis = .vertical
        peekStack.spacing = 12
        peekStack.isLayoutMarginsRelativeArrangement = true
        peekStack.directionalLayoutMargins = Self.peekInsets
        peekStack.insetsLayoutMarginsFromSafeArea = false
        peekRegistration = UICollectionView.SupplementaryRegistration<PeekHostView>(
            elementKind: Self.peekElementKind
        ) { [weak self] host, _, _ in
            guard let self else { return }
            host.host(self.peekStack)
        }

        headerStack.axis = .vertical
        headerStack.spacing = 12
        headerStack.isLayoutMarginsRelativeArrangement = true
        headerStack.directionalLayoutMargins = Self.headerInsets
        headerStack.insetsLayoutMarginsFromSafeArea = false
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        headerView.insetsLayoutMarginsFromSafeArea = false
        headerView.translatesAutoresizingMaskIntoConstraints = false
        headerView.addSubview(headerStack)
        view.addSubview(headerView)

        if #available(iOS 26.0, *) {
            let interaction = UIScrollEdgeElementContainerInteraction()
            interaction.scrollView = collectionView
            interaction.edge = .top
            headerView.addInteraction(interaction)
        } else {
            let backdrop = LegacyHeaderBackdropView(scrollView: collectionView)
            backdrop.translatesAutoresizingMaskIntoConstraints = false
            headerView.insertSubview(backdrop, at: 0)
            NSLayoutConstraint.activate([
                backdrop.topAnchor.constraint(equalTo: headerView.topAnchor),
                backdrop.bottomAnchor.constraint(equalTo: headerView.bottomAnchor),
                backdrop.leadingAnchor.constraint(equalTo: headerView.leadingAnchor),
                backdrop.trailingAnchor.constraint(equalTo: headerView.trailingAnchor)
            ])
            legacyHeaderBackdrop = backdrop
        }

        view.keyboardLayoutGuide.usesBottomSafeArea = false
        listBottom = collectionView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor)
        listBottom.priority = .required - 1

        NSLayoutConstraint.activate([
            headerView.topAnchor.constraint(equalTo: view.topAnchor),
            headerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            headerStack.topAnchor.constraint(equalTo: headerView.topAnchor, constant: Self.grabberClearance),
            headerStack.leadingAnchor.constraint(equalTo: headerView.leadingAnchor),
            headerStack.trailingAnchor.constraint(equalTo: headerView.trailingAnchor),
            headerStack.bottomAnchor.constraint(equalTo: headerView.bottomAnchor),

            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.heightAnchor.constraint(greaterThanOrEqualToConstant: 0),
            listBottom
        ])

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (card: NavigatorCardViewController, _) in
            card.invalidateCollapsedHeight()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateHeaderInset()
        updatePeekLayout()
        updateCollapsedOverflowCut()
    }

    private func updateCollapsedOverflowCut() {
        var cut: CGFloat = 0
        let overflow = view.safeAreaInsets.bottom
        let width = view.bounds.width
        if overflow > 0, width > 0 {
            let restingHeight = collapsedContentHeight(width: width) + overflow
            cut = min(max(restingHeight + overflow - view.bounds.height, 0), overflow).rounded()
        }
        guard listBottom.constant != -cut else { return }
        listBottom.constant = -cut
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        legacyHeaderBackdrop?.update()
        view.setNeedsLayout()
    }

    func apply(state: NavigatorState) {}

    func invalidateCollapsedHeight() {
        guard isViewLoaded else { return }
        view.setNeedsLayout()
        onCollapsedHeightChange?()
    }

    private func updateHeaderInset() {
        let width = collectionView.bounds.width
        guard width > 0 else { return }
        let header = headerHeight(width: width)
        guard header > 0, abs(collectionView.contentInset.top - header) > 0.25 else { return }

        let wasAtTop = !hasPinnedTopOnce
            || collectionView.contentOffset.y <= -collectionView.adjustedContentInset.top + 0.5
        collectionView.contentInset.top = header
        collectionView.verticalScrollIndicatorInsets.top = header
        if wasAtTop {
            hasPinnedTopOnce = true
            collectionView.contentOffset.y = -collectionView.adjustedContentInset.top
        }
        legacyHeaderBackdrop?.update()
    }

    private func headerHeight(width: CGFloat) -> CGFloat {
        let fitting = headerStack.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        return (Self.grabberClearance + fitting).rounded(.up)
    }

    private func peekHeight(width: CGFloat) -> CGFloat {
        guard peekStack.arrangedSubviews.contains(where: { !$0.isHidden }) else { return 0 }
        return peekStack.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height.rounded(.up)
    }

    private func updatePeekLayout() {
        let width = collectionView.bounds.width
        guard width > 0 else { return }
        let height = peekHeight(width: width)
        guard (height, width) != laidOutPeek,
              let layout = collectionView.collectionViewLayout as? UICollectionViewCompositionalLayout else { return }
        let heightChanged = height != laidOutPeek.height
        laidOutPeek = (height, width)
        guard heightChanged else { return }
        let top = -collectionView.adjustedContentInset.top
        let wasAtTop = collectionView.contentOffset.y <= top + 0.5
        let configuration = UICollectionViewCompositionalLayoutConfiguration()
        configuration.boundarySupplementaryItems = height > 0
            ? [NSCollectionLayoutBoundarySupplementaryItem(
                layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(height)),
                elementKind: Self.peekElementKind,
                alignment: .top
            )]
            : []
        layout.configuration = configuration
        if wasAtTop { collectionView.contentOffset.y = -collectionView.adjustedContentInset.top }
    }

    func peekView(ofKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView? {
        guard kind == Self.peekElementKind else { return nil }
        return collectionView.dequeueConfiguredReusableSupplementary(using: peekRegistration, for: indexPath)
    }

    func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout(sectionProvider: { [weak self] section, environment in
            guard let self else { return nil }
            return self.layoutSection(at: section, environment: environment)
                ?? self.listSection(environment: environment)
        }, configuration: UICollectionViewCompositionalLayoutConfiguration())
    }

    func layoutSection(at index: Int, environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection? {
        listSection(environment: environment)
    }

    func listConfiguration(
        hasHeader: Bool = false,
        hasFooter: Bool = false,
        showsSeparators: Bool = true
    ) -> UICollectionLayoutListConfiguration {
        var configuration = UICollectionLayoutListConfiguration(appearance: .plain)
        configuration.backgroundColor = .clear
        configuration.showsSeparators = showsSeparators
        configuration.headerMode = hasHeader ? .supplementary : .none
        configuration.footerMode = hasFooter ? .supplementary : .none
        if showsSeparators {
            configuration.separatorConfiguration = NavigatorListStyle.separatorConfiguration
            configuration.itemSeparatorHandler = { [weak self] indexPath, separator in
                guard let self else { return separator }
                var separator = separator
                if indexPath.item >= self.collectionView.numberOfItems(inSection: indexPath.section) - 1 {
                    separator.bottomSeparatorVisibility = .hidden
                }
                return separator
            }
        }
        return configuration
    }

    func listSection(
        hasHeader: Bool = false,
        hasFooter: Bool = false,
        showsSeparators: Bool = true,
        environment: NSCollectionLayoutEnvironment
    ) -> NSCollectionLayoutSection {
        let section = NSCollectionLayoutSection.list(
            using: listConfiguration(hasHeader: hasHeader, hasFooter: hasFooter, showsSeparators: showsSeparators),
            layoutEnvironment: environment
        )
        for item in section.boundarySupplementaryItems { item.pinToVisibleBounds = false }
        return section
    }

    func collapsedContentHeight(width: CGFloat) -> CGFloat {
        loadViewIfNeeded()
        let width = width > 0 ? width : 390
        return headerHeight(width: width) + peekHeight(width: width)
    }

    var trackingScrollView: UIScrollView? { collectionView }

    var supportedDetents: Set<NavigatorSheetDetent> { Set(NavigatorSheetDetent.allCases) }

    func updateAccessibility(isCollapsed: Bool) {
        loadViewIfNeeded()
        view.accessibilityElements = isCollapsed ? [headerView, peekStack] : nil
    }

    override func accessibilityPerformEscape() -> Bool {
        guard let onEscape else { return false }
        onEscape()
        return true
    }

    func makeTitleRow(
        title: UILabel,
        subtitle: UILabel?,
        closeAction: (() -> Void)?
    ) -> UIView {
        title.font = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .systemFont(ofSize: 22, weight: .bold))
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 2
        title.accessibilityTraits.insert(.header)

        let texts = UIStackView(arrangedSubviews: [title] + (subtitle.map { [$0] } ?? []))
        texts.axis = .vertical
        texts.spacing = 2
        if let subtitle {
            subtitle.font = .preferredFont(forTextStyle: .subheadline)
            subtitle.adjustsFontForContentSizeCategory = true
            subtitle.textColor = NavigatorListStyle.secondaryColor
            subtitle.numberOfLines = 0
        }

        let row = UIStackView()
        row.axis = .horizontal
        row.alignment = .top
        row.spacing = 12
        row.addArrangedSubview(texts)

        if let closeAction {
            let close = UIButton(type: .close)
            close.accessibilityLabel = "Закрыть"
            close.addAction(UIAction { _ in closeAction() }, for: .touchUpInside)
            close.setContentHuggingPriority(.required, for: .horizontal)
            close.setContentCompressionResistancePriority(.required, for: .horizontal)
            let holder = UIView()
            holder.translatesAutoresizingMaskIntoConstraints = false
            close.translatesAutoresizingMaskIntoConstraints = false
            holder.addSubview(close)
            NSLayoutConstraint.activate([
                holder.widthAnchor.constraint(equalToConstant: 44),
                holder.heightAnchor.constraint(equalToConstant: 32),
                close.centerXAnchor.constraint(equalTo: holder.centerXAnchor, constant: 6),
                close.centerYAnchor.constraint(equalTo: holder.centerYAnchor)
            ])
            row.addArrangedSubview(holder)
        }
        return row
    }
}

private final class PeekHostView: UICollectionReusableView {
    private weak var hostedView: UIView?

    func host(_ view: UIView) {
        guard hostedView !== view || view.superview !== self else { return }
        hostedView = view
        view.removeFromSuperview()
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: topAnchor),
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.trailingAnchor.constraint(equalTo: trailingAnchor),
            view.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor)
        ])
    }
}

private final class LegacyHeaderBackdropView: UIView {
    private weak var scrollView: UIScrollView?
    private let material = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private let hairline = UIView()
    private var observation: NSKeyValueObservation?

    init(scrollView: UIScrollView) {
        self.scrollView = scrollView
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        material.frame = bounds
        material.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(material)
        hairline.backgroundColor = .separator
        hairline.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hairline)
        NSLayoutConstraint.activate([
            hairline.leadingAnchor.constraint(equalTo: leadingAnchor),
            hairline.trailingAnchor.constraint(equalTo: trailingAnchor),
            hairline.bottomAnchor.constraint(equalTo: bottomAnchor),
            hairline.heightAnchor.constraint(equalToConstant: 1 / max(UITraitCollection.current.displayScale, 1))
        ])
        alpha = 0
        observation = scrollView.observe(\.contentOffset) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.update() }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update() {
        guard let scrollView else { return }
        let isScrolledUnder = scrollView.contentOffset.y > -scrollView.adjustedContentInset.top + 1
        let target: CGFloat = isScrolledUnder ? 1 : 0
        guard alpha != target else { return }
        UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.alpha = target
        }
    }
}

enum NavigatorListStyle {
    static func steadyColor(_ color: UIColor) -> UIColor {
        precondition(color !== UIColor.tintColor, "tintColor разрешается по самой вьюхе — используйте NavigatorListStyle.accentColor")
        return UIColor { color.resolvedColor(with: $0) }
    }

    static let accentColor = steadyColor(.systemBlue)

    static let secondaryColor = steadyColor(.secondaryLabel)

    static let tertiaryColor = steadyColor(.tertiaryLabel)

    static var separatorConfiguration: UIListSeparatorConfiguration {
        var configuration = UIListSeparatorConfiguration(listAppearance: .plain)
        configuration.topSeparatorVisibility = .hidden
        return configuration
    }

    static func header(_ text: String) -> UIListContentConfiguration {
        var content = UIListContentConfiguration.header()
        content.text = text
        content.textProperties.font = UIFontMetrics(forTextStyle: .headline)
            .scaledFont(for: .systemFont(ofSize: 17, weight: .semibold))
        content.textProperties.color = .label
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 14, leading: 0, bottom: 6, trailing: 0)
        return content
    }

    static func footer(_ text: String) -> UIListContentConfiguration {
        var content = UIListContentConfiguration.footer()
        content.text = text
        content.textProperties.font = .preferredFont(forTextStyle: .caption1)
        content.textProperties.color = NavigatorListStyle.tertiaryColor
        content.textProperties.numberOfLines = 0
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0)
        return content
    }

    static func cellBackground(isHighlighted: Bool) -> UIBackgroundConfiguration {
        var background = UIBackgroundConfiguration.clear()
        if isHighlighted { background.backgroundColor = .systemFill }
        return background
    }

    static var cellBackground: UIBackgroundConfiguration { cellBackground(isHighlighted: false) }
}

class NavigatorListCell: UICollectionViewListCell {
    override func updateConfiguration(using state: UICellConfigurationState) {
        super.updateConfiguration(using: state)
        backgroundConfiguration = NavigatorListStyle.cellBackground(
            isHighlighted: state.isHighlighted || state.isSelected
        )
    }

    override func preferredLayoutAttributesFitting(
        _ layoutAttributes: UICollectionViewLayoutAttributes
    ) -> UICollectionViewLayoutAttributes {
        let attributes = super.preferredLayoutAttributesFitting(layoutAttributes)
        attributes.size.width = layoutAttributes.size.width
        attributes.size.height = attributes.size.height.rounded(.up)
        return attributes
    }
}

extension UIListContentConfiguration {
    static func place(_ place: MapPlace, detail: String? = nil) -> UIListContentConfiguration {
        var content = UIListContentConfiguration.subtitleCell()
        content.text = MapPlaceFormatter.title(for: place)
        content.textProperties.numberOfLines = 2
        content.secondaryText = detail ?? [MapPlaceFormatter.subtitle(for: place), MapPlaceFormatter.location(for: place)]
            .compactMap { $0 }
            .joined(separator: " · ")
        content.secondaryTextProperties.color = NavigatorListStyle.secondaryColor
        content.secondaryTextProperties.numberOfLines = 2
        content.setSymbol(PlaceStyle.symbolName(for: place), tint: PlaceStyle.tint(for: place))
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 11, leading: 0, bottom: 11, trailing: 0)
        return content
    }

    mutating func setSymbol(_ name: String, tint: UIColor) {
        image = PlaceStyle.symbol(name)
        imageProperties.tintColor = NavigatorListStyle.steadyColor(tint)
        imageProperties.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body, scale: .large)
        let standard = UIListContentConfiguration.ImageProperties.standardDimension
        imageProperties.reservedLayoutSize = CGSize(width: standard, height: standard)
    }
}

enum NavigatorActionButton {
    static func primary(title: String, symbol: String, action: @escaping () -> Void) -> UIButton {
        var configuration = GlassStyling.prominentButtonConfiguration()
        configuration.title = title
        configuration.image = UIImage(systemName: symbol)
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body, scale: .medium)
        configuration.imagePadding = 8
        configuration.cornerStyle = .capsule
        configuration.buttonSize = .large
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 17, weight: .semibold))
            return attributes
        }
        let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        return button
    }

    static func icon(symbol: String, accessibilityLabel: String, action: (() -> Void)? = nil) -> UIButton {
        var configuration: UIButton.Configuration
        if #available(iOS 26.0, *) {
            configuration = .glass()
        } else {
            configuration = .gray()
            configuration.baseForegroundColor = .tintColor
        }
        configuration.image = UIImage(systemName: symbol)
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body, scale: .medium)
        configuration.cornerStyle = .capsule
        configuration.buttonSize = .large
        let button = UIButton(configuration: configuration)
        if let action { button.addAction(UIAction { _ in action() }, for: .primaryActionTriggered) }
        button.accessibilityLabel = accessibilityLabel
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalTo: button.heightAnchor).isActive = true
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        return button
    }

    static func inline(title: String, action: @escaping () -> Void) -> UIButton {
        var configuration = UIButton.Configuration.filled()
        configuration.title = title
        configuration.cornerStyle = .capsule
        configuration.buttonSize = .small
        let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
        button.setContentHuggingPriority(.required, for: .horizontal)
        return button
    }
}

private final class CardCollectionView: UICollectionView {
    var onLayout: (() -> Void)?

    override func layoutSubviews() {
        onLayout?()
        super.layoutSubviews()
    }
}
