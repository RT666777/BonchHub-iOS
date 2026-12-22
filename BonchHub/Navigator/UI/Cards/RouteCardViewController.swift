import UIKit

private nonisolated enum RouteSection: Hashable, Sendable {
    case endpoints
    case options
    case steps
}

private nonisolated enum RouteItem: Hashable, Sendable {
    case endpoints
    case mode(RouteOptions.Mode)
    case outdoor
    case step(Int)
    case failure
}

final class RouteCardViewController: NavigatorCardViewController {
    private let viewModel: NavigatorViewModel

    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let stepPager = RouteStepPagerView()

    private lazy var dataSource = makeDataSource()
    private var state: NavigatorState

    init(viewModel: NavigatorViewModel) {
        self.viewModel = viewModel
        self.state = viewModel.state
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        headerStack.addArrangedSubview(
            makeTitleRow(title: titleLabel, subtitle: subtitleLabel) { [weak self] in
                self?.viewModel.closeTopCard()
            }
        )
        stepPager.onPrevious = { [weak self] in self?.viewModel.selectPreviousSegment() }
        stepPager.onNext = { [weak self] in self?.viewModel.selectNextSegment() }
        peekStack.addArrangedSubview(stepPager)

        collectionView.delegate = self
        render(animated: false)
    }

    override func apply(state: NavigatorState) {
        let previous = self.state
        self.state = state
        guard isViewLoaded else { return }
        let structureChanged = previous.route != state.route
            || previous.routeFailure != state.routeFailure
            || previous.origin != state.origin
            || previous.destination != state.destination
            || previous.routeOptions != state.routeOptions
            || previous.minutesByMode != state.minutesByMode
        if structureChanged || previous.selectedSegment != state.selectedSegment {
            render(animated: true, reconfigureAll: structureChanged)
        }
    }

    private func render(animated: Bool, reconfigureAll: Bool = true) {
        if let route = state.route {
            titleLabel.text = RouteInstructions.summary(of: route)
            subtitleLabel.text = state.destination.map { "До «\(viewModel.title(for: $0))»" }
            subtitleLabel.textColor = NavigatorListStyle.secondaryColor
            stepPager.isHidden = false
            let index = min(state.selectedSegment, route.segments.count - 1)
            let segment = route.segments[index]
            stepPager.configure(
                floor: segment.floor,
                instruction: RouteInstructions.instruction(for: segment, places: viewModel.places),
                position: index + 1,
                total: route.segments.count
            )
        } else {
            titleLabel.text = "Маршрут"
            subtitleLabel.text = state.routeFailure ?? (state.destination == nil ? "Выберите, куда идти" : "Выберите, откуда идти")
            subtitleLabel.textColor = state.routeFailure == nil ? NavigatorListStyle.secondaryColor : .systemRed
            stepPager.isHidden = true
        }

        var snapshot = NSDiffableDataSourceSnapshot<RouteSection, RouteItem>()
        snapshot.appendSections([.endpoints])
        snapshot.appendItems([.endpoints], toSection: .endpoints)
        let options = viewModel.routeModes.map(RouteItem.mode) + (viewModel.offersOutdoorChoice ? [.outdoor] : [])
        if !options.isEmpty {
            snapshot.appendSections([.options])
            snapshot.appendItems(options, toSection: .options)
        }
        if let route = state.route {
            snapshot.appendSections([.steps])
            snapshot.appendItems(route.segments.indices.map(RouteItem.step), toSection: .steps)
        } else if state.routeFailure != nil {
            snapshot.appendSections([.steps])
            snapshot.appendItems([.failure], toSection: .steps)
        }
        if reconfigureAll {
            snapshot.reconfigureItems(snapshot.itemIdentifiers)
        } else {
            snapshot.reconfigureItems(snapshot.itemIdentifiers.filter { if case .step = $0 { return true } else { return false } })
        }
        dataSource.apply(snapshot, animatingDifferences: animated && !UIAccessibility.isReduceMotionEnabled)

        invalidateCollapsedHeight()
    }

    override func layoutSection(at index: Int, environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection? {
        switch dataSource.snapshot().sectionIdentifiers[safe: index] {
        case .steps:
            return listSection(hasHeader: true, hasFooter: state.route != nil, environment: environment)
        case .options:
            return listSection(hasHeader: true, environment: environment)
        case .endpoints:
            return listSection(showsSeparators: false, environment: environment)
        case nil:
            return nil
        }
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<RouteSection, RouteItem> {
        let endpoints = UICollectionView.CellRegistration<RouteEndpointsCell, NavigatorState> { [weak self] cell, _, state in
            guard let self else { return }
            cell.onEdit = { [weak self] role in self?.viewModel.editEndpoint(role) }
            cell.onSwap = { [weak self] in self?.viewModel.swapEndpoints() }
            cell.configure(
                origin: state.origin.map { (self.viewModel.title(for: $0), self.viewModel.detail(for: $0)) },
                destination: state.destination.map { (self.viewModel.title(for: $0), self.viewModel.detail(for: $0)) }
            )
        }
        let outdoor = UICollectionView.CellRegistration<RouteOutdoorCell, Bool> { [weak self] cell, _, isOn in
            cell.onChange = { [weak self] value in self?.viewModel.setAvoidsOutdoor(value) }
            cell.configure(isOn: isOn)
        }
        let list = UICollectionView.CellRegistration<NavigatorListCell, RouteItem> { [weak self] cell, _, item in
            self?.configure(cell, with: item)
        }
        let header = UICollectionView.SupplementaryRegistration<NavigatorListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, indexPath in
            let section = self?.dataSource.snapshot().sectionIdentifiers[safe: indexPath.section]
            header.contentConfiguration = NavigatorListStyle.header(section == .options ? "Как идти" : "По шагам")
        }
        let footer = UICollectionView.SupplementaryRegistration<NavigatorListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { footer, _, _ in
            footer.contentConfiguration = NavigatorListStyle.footer("Время и расстояние — ориентировочные.")
        }

        let dataSource = UICollectionViewDiffableDataSource<RouteSection, RouteItem>(
            collectionView: collectionView
        ) { [weak self] collectionView, indexPath, item in
            guard let self else {
                return collectionView.dequeueConfiguredReusableCell(using: list, for: indexPath, item: item)
            }
            switch item {
            case .endpoints:
                return collectionView.dequeueConfiguredReusableCell(using: endpoints, for: indexPath, item: self.state)
            case .outdoor:
                return collectionView.dequeueConfiguredReusableCell(
                    using: outdoor,
                    for: indexPath,
                    item: self.state.routeOptions.avoidsOutdoor
                )
            default:
                return collectionView.dequeueConfiguredReusableCell(using: list, for: indexPath, item: item)
            }
        }
        dataSource.supplementaryViewProvider = { [weak self] collectionView, kind, indexPath in
            if let peek = self?.peekView(ofKind: kind, at: indexPath) { return peek }
            return kind == UICollectionView.elementKindSectionFooter
                ? collectionView.dequeueConfiguredReusableSupplementary(using: footer, for: indexPath)
                : collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
        return dataSource
    }

    private func isAvailable(_ mode: RouteOptions.Mode) -> Bool {
        let hasEndpoints = state.origin != nil && state.destination != nil
        return !hasEndpoints || state.minutesByMode[mode] != nil || mode == state.routeOptions.mode
    }

    private func configure(_ cell: UICollectionViewListCell, with item: RouteItem) {
        cell.accessories = []
        switch item {
        case .mode(let mode):
            let available = isAvailable(mode)
            var content = UIListContentConfiguration.valueCell()
            content.text = mode.title
            if state.origin != nil, state.destination != nil {
                content.secondaryText = state.minutesByMode[mode].map { "≈ \($0) мин" } ?? "нет пути"
            }
            content.textProperties.color = available ? .label : NavigatorListStyle.tertiaryColor
            content.secondaryTextProperties.color = available ? NavigatorListStyle.secondaryColor : NavigatorListStyle.tertiaryColor
            cell.contentConfiguration = content
            if mode == state.routeOptions.mode { cell.accessories = [.checkmark()] }
            cell.accessibilityTraits = mode == state.routeOptions.mode ? [.button, .selected] : [.button]
            cell.accessibilityHint = mode.accessibilityDescription

        case .step(let index):
            guard let route = state.route, route.segments.indices.contains(index) else { return }
            let segment = route.segments[index]
            let isSelected = index == state.selectedSegment
            var content = UIListContentConfiguration.subtitleCell()
            content.text = RouteInstructions.instruction(for: segment, places: viewModel.places)
            content.textProperties.numberOfLines = 0
            content.secondaryText = [segment.floor.title, RouteInstructions.distance(of: segment)]
                .compactMap { $0 }
                .joined(separator: " · ")
            content.secondaryTextProperties.color = NavigatorListStyle.secondaryColor
            content.setSymbol(
                RouteInstructions.symbolName(for: segment),
                tint: isSelected ? NavigatorListStyle.accentColor : NavigatorListStyle.secondaryColor
            )
            cell.contentConfiguration = content
            cell.accessibilityTraits = isSelected ? [.button, .selected] : [.button]

        case .failure:
            var content = UIListContentConfiguration.subtitleCell()
            content.text = "Маршрут не построен"
            content.secondaryText = state.routeFailure
            content.secondaryTextProperties.color = NavigatorListStyle.secondaryColor
            content.secondaryTextProperties.numberOfLines = 0
            content.setSymbol("exclamationmark.triangle.fill", tint: .systemOrange)
            cell.contentConfiguration = content

        case .endpoints, .outdoor:
            break
        }
    }
}

extension RouteCardViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        switch dataSource.itemIdentifier(for: indexPath) {
        case .step: return true
        case .mode(let mode): return isAvailable(mode)
        default: return false
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .step(let index):
            UISelectionFeedbackGenerator().selectionChanged()
            viewModel.selectSegment(index)
        case .mode(let mode):
            guard isAvailable(mode) else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            viewModel.setRouteMode(mode)
        default:
            break
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

private final class RouteStepPagerView: UIView {
    var onPrevious: (() -> Void)?
    var onNext: (() -> Void)?

    private let previousButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let floorLabel = UILabel()
    private let instructionLabel = UILabel()
    private let textStack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)

        for (button, symbol, label) in [
            (previousButton, "chevron.backward", "Предыдущий шаг"),
            (nextButton, "chevron.forward", "Следующий шаг")
        ] {
            var configuration = UIButton.Configuration.plain()
            configuration.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
            button.configuration = configuration
            button.configurationUpdateHandler = { button in
                button.configuration?.baseForegroundColor = button.isEnabled ? .tintColor : .tertiaryLabel
            }
            button.accessibilityLabel = label
            button.translatesAutoresizingMaskIntoConstraints = false
            button.widthAnchor.constraint(equalToConstant: 44).isActive = true
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        }
        previousButton.addAction(UIAction { [weak self] _ in self?.onPrevious?() }, for: .touchUpInside)
        nextButton.addAction(UIAction { [weak self] _ in self?.onNext?() }, for: .touchUpInside)

        floorLabel.font = .preferredFont(forTextStyle: .footnote)
        floorLabel.textColor = NavigatorListStyle.secondaryColor
        floorLabel.adjustsFontForContentSizeCategory = true

        instructionLabel.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 17, weight: .semibold))
        instructionLabel.adjustsFontForContentSizeCategory = true
        instructionLabel.numberOfLines = 0

        textStack.axis = .vertical
        textStack.spacing = 2
        textStack.addArrangedSubview(instructionLabel)
        textStack.addArrangedSubview(floorLabel)
        textStack.isAccessibilityElement = true

        let row = UIStackView(arrangedSubviews: [textStack, previousButton, nextButton])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 0
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: 10)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(floor: Floor, instruction: String, position: Int, total: Int) {
        floorLabel.text = total > 1 ? "Шаг \(position) из \(total) · \(floor.title)" : floor.title
        instructionLabel.text = instruction
        previousButton.isEnabled = position > 1
        nextButton.isEnabled = position < total
        previousButton.isHidden = total < 2
        nextButton.isHidden = total < 2
        textStack.accessibilityLabel = "\(instruction). \(floorLabel.text ?? "")"
    }
}

private final class RouteEndpointsCell: UICollectionViewListCell {
    var onEdit: ((NavigatorEndpointRole) -> Void)?
    var onSwap: (() -> Void)?

    private let originRow = NavigatorEndpointRowView(role: .origin)
    private let destinationRow = NavigatorEndpointRowView(role: .destination)
    private let separator = UIView()
    private let swapButton = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        originRow.onTap = { [weak self] in self?.onEdit?(.origin) }
        destinationRow.onTap = { [weak self] in self?.onEdit?(.destination) }

        separator.backgroundColor = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false

        var swap = UIButton.Configuration.gray()
        swap.image = UIImage(systemName: "arrow.up.arrow.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold))
        swap.baseForegroundColor = .tintColor
        swap.cornerStyle = .capsule
        swapButton.configuration = swap
        swapButton.accessibilityLabel = "Поменять начало и конец местами"
        swapButton.translatesAutoresizingMaskIntoConstraints = false
        swapButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0.5) {
                self.swapButton.transform = self.swapButton.transform.rotated(by: .pi)
            }
            self.onSwap?()
        }, for: .touchUpInside)

        let rows = UIStackView(arrangedSubviews: [originRow, destinationRow])
        rows.axis = .vertical
        rows.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(rows)
        backgroundConfiguration = NavigatorListStyle.cellBackground
        contentView.addSubview(separator)
        contentView.addSubview(swapButton)

        NSLayoutConstraint.activate([
            rows.topAnchor.constraint(equalTo: contentView.topAnchor),
            rows.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            rows.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            rows.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

            separator.heightAnchor.constraint(equalToConstant: 1 / max(traitCollection.displayScale, 1)),
            separator.leadingAnchor.constraint(
                equalTo: contentView.leadingAnchor,
                constant: NavigatorCardViewController.contentMargin + 28 + 14
            ),
            separator.trailingAnchor.constraint(equalTo: swapButton.leadingAnchor, constant: -8),
            separator.centerYAnchor.constraint(equalTo: originRow.bottomAnchor),

            swapButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -10),
            swapButton.centerYAnchor.constraint(equalTo: separator.centerYAnchor),
            swapButton.widthAnchor.constraint(equalToConstant: 36),
            swapButton.heightAnchor.constraint(equalToConstant: 36)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(origin: (title: String, detail: String)?, destination: (title: String, detail: String)?) {
        originRow.configure(title: origin?.title, detail: origin?.detail)
        destinationRow.configure(title: destination?.title, detail: destination?.detail)
        swapButton.isEnabled = origin != nil || destination != nil
    }
}

private final class RouteOutdoorCell: UICollectionViewListCell {
    var onChange: ((Bool) -> Void)?

    private let toggle = UISwitch()

    override init(frame: CGRect) {
        super.init(frame: frame)
        toggle.accessibilityLabel = "Не через двор"
        toggle.accessibilityHint = "Только по коридорам"
        toggle.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.onChange?(self.toggle.isOn)
        }, for: .valueChanged)
        accessories = [.customView(configuration: .init(customView: toggle, placement: .trailing()))]

        var content = UIListContentConfiguration.cell()
        content.text = "Не через двор"
        contentConfiguration = content
        backgroundConfiguration = NavigatorListStyle.cellBackground
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(isOn: Bool) {
        guard toggle.isOn != isOn else { return }
        toggle.setOn(isOn, animated: window != nil)
    }
}
