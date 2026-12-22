import UIKit

final class FloorSwitcherView: UIView {
    var onSelectFloor: ((Floor) -> Void)?

    private let background = UIVisualEffectView(effect: GlassStyling.surfaceEffect())
    private let stack = UIStackView()
    private let selectionView = UIView()
    private let selectedStack = UIStackView()
    private var buttons: [Floor: UIButton] = [:]
    private var containers: [Floor: UIView] = [:]
    private var markers: [Floor: [UIView]] = [:]

    private(set) var selectedFloor: Floor = .first
    private var selectionCenterConstraint: NSLayoutConstraint?

    private let buttonSize: CGFloat = 36

    init(floors: [Floor]) {
        super.init(frame: .zero)
        setUpSubviews(floors: floors)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setUpSubviews(floors: [Floor]) {
        background.translatesAutoresizingMaskIntoConstraints = false
        if #available(iOS 26.0, *) {
            background.cornerConfiguration = .capsule()
        } else {
            background.layer.cornerRadius = 18
            background.layer.cornerCurve = .continuous
            background.clipsToBounds = true
        }
        addSubview(background)
        GlassStyling.applyLegacyShadow(to: self, radius: 12, opacity: 0.16, offsetY: 4)

        stack.axis = .vertical
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        background.contentView.addSubview(stack)

        selectionView.backgroundColor = .tintColor
        selectionView.isUserInteractionEnabled = false
        selectionView.layer.cornerRadius = buttonSize / 2
        selectionView.layer.cornerCurve = .continuous
        selectionView.clipsToBounds = true
        selectionView.translatesAutoresizingMaskIntoConstraints = false
        background.contentView.addSubview(selectionView)

        selectedStack.axis = .vertical
        selectedStack.alignment = .center
        selectedStack.isAccessibilityElement = false
        selectedStack.accessibilityElementsHidden = true
        selectedStack.translatesAutoresizingMaskIntoConstraints = false
        selectionView.addSubview(selectedStack)

        for floor in floors.sorted(by: >) {
            let button = makeButton(for: floor)
            let container = makeCell(content: button, markerColor: .tintColor, floor: floor)
            buttons[floor] = button
            containers[floor] = container
            stack.addArrangedSubview(container)

            let selectedTitle = UILabel()
            selectedTitle.text = floor.shortTitle
            selectedTitle.textColor = .white
            selectedTitle.textAlignment = .center
            selectedTitle.font = Self.titleFont
            selectedTitle.adjustsFontForContentSizeCategory = true
            selectedStack.addArrangedSubview(makeCell(content: selectedTitle, markerColor: .white, floor: floor))
        }

        NSLayoutConstraint.activate([
            background.leadingAnchor.constraint(equalTo: leadingAnchor),
            background.trailingAnchor.constraint(equalTo: trailingAnchor),
            background.topAnchor.constraint(equalTo: topAnchor),
            background.bottomAnchor.constraint(equalTo: bottomAnchor),

            stack.leadingAnchor.constraint(equalTo: background.contentView.leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: background.contentView.trailingAnchor, constant: -4),
            stack.topAnchor.constraint(equalTo: background.contentView.topAnchor, constant: 5),
            stack.bottomAnchor.constraint(equalTo: background.contentView.bottomAnchor, constant: -5),

            selectionView.widthAnchor.constraint(equalToConstant: buttonSize),
            selectionView.heightAnchor.constraint(equalToConstant: buttonSize),
            selectionView.centerXAnchor.constraint(equalTo: stack.centerXAnchor),

            selectedStack.topAnchor.constraint(equalTo: stack.topAnchor),
            selectedStack.centerXAnchor.constraint(equalTo: stack.centerXAnchor)
        ])

        addInteraction(UILargeContentViewerInteraction())

        apply(selectedFloor: selectedFloor, markedFloors: [])
    }

    private static var titleFont: UIFont {
        UIFontMetrics(forTextStyle: .subheadline)
            .scaledFont(for: .systemFont(ofSize: 15, weight: .semibold), maximumPointSize: 19)
    }

    private func makeButton(for floor: Floor) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.title = floor.shortTitle
        configuration.baseForegroundColor = .label
        configuration.contentInsets = .zero
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = Self.titleFont
            return attributes
        }
        let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
            self?.onSelectFloor?(floor)
        })
        button.accessibilityLabel = floor.title
        button.showsLargeContentViewer = true
        button.largeContentTitle = floor.title
        return button
    }

    private func makeCell(content: UIView, markerColor: UIColor, floor: Floor) -> UIView {
        let cell = UIView()
        cell.translatesAutoresizingMaskIntoConstraints = false
        content.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(content)

        let marker = UIView()
        marker.backgroundColor = markerColor
        marker.layer.cornerRadius = 2
        marker.isHidden = true
        marker.isUserInteractionEnabled = false
        marker.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(marker)
        markers[floor, default: []].append(marker)

        NSLayoutConstraint.activate([
            cell.widthAnchor.constraint(equalToConstant: buttonSize),
            cell.heightAnchor.constraint(equalToConstant: buttonSize),
            content.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
            content.topAnchor.constraint(equalTo: cell.topAnchor),
            content.bottomAnchor.constraint(equalTo: cell.bottomAnchor),

            marker.widthAnchor.constraint(equalToConstant: 4),
            marker.heightAnchor.constraint(equalToConstant: 4),
            marker.centerXAnchor.constraint(equalTo: cell.centerXAnchor),
            marker.bottomAnchor.constraint(equalTo: cell.bottomAnchor, constant: -2)
        ])
        return cell
    }

    func apply(selectedFloor: Floor, markedFloors: Set<Floor>, markDescription: String? = nil) {
        let floorChanged = self.selectedFloor != selectedFloor
        self.selectedFloor = selectedFloor

        for (floor, button) in buttons {
            let isMarked = markedFloors.contains(floor)
            markers[floor]?.forEach { $0.isHidden = !isMarked }
            button.accessibilityTraits = floor == selectedFloor ? [.button, .selected] : [.button]
            button.accessibilityValue = isMarked ? markDescription : nil
        }
        moveSelection(animated: floorChanged && window != nil && !UIAccessibility.isReduceMotionEnabled)
    }

    private func moveSelection(animated: Bool) {
        guard let container = containers[selectedFloor] else { return }
        selectionCenterConstraint?.isActive = false
        let constraint = selectionView.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        constraint.isActive = true
        selectionCenterConstraint = constraint
        guard animated else {
            layoutIfNeeded()
            return
        }
        UIView.animate(
            springDuration: 0.35,
            bounce: 0.15,
            initialSpringVelocity: 0,
            delay: 0,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.layoutIfNeeded()
        }
    }
}
