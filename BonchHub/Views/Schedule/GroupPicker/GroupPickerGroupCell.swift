import UIKit

final class GroupPickerGroupCell: UICollectionViewListCell {
    struct Comparison {
        let isCompared: Bool
        let toggle: () -> Void
    }

    enum CompareMark: Equatable {
        case selected(UIColor)
        case unselected(isEnabled: Bool)
        case own
    }

    let favoriteButton = UIButton(configuration: .plain())
    private let markView = UIImageView()

    private var groupID: String?
    private var onToggleFavorite: (() -> Void)?

    private lazy var markAccessory = UICellAccessory.customView(
        configuration: .init(
            customView: markView,
            placement: .leading(displayed: .always),
            maintainsFixedSize: true
        )
    )

    private lazy var favoriteAccessory = UICellAccessory.customView(
        configuration: .init(
            customView: favoriteButton,
            placement: .trailing(displayed: .always, at: { accessories in accessories.count }),
            maintainsFixedSize: true
        )
    )

    override init(frame: CGRect) {
        super.init(frame: frame)

        favoriteButton.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        favoriteButton.addAction(UIAction { [weak self] _ in
            self?.onToggleFavorite?()
        }, for: .primaryActionTriggered)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(
        group: GroupResponse,
        isCurrent: Bool,
        isFavorite: Bool,
        animatesSymbol: Bool,
        comparison: Comparison? = nil,
        compareMark: CompareMark? = nil,
        onToggleFavorite: @escaping () -> Void
    ) {
        let isSameGroup = groupID == group.group_id
        groupID = group.group_id
        self.onToggleFavorite = onToggleFavorite

        var content = defaultContentConfiguration()
        content.text = group.group_name
        switch compareMark {
        case .own:
            content.secondaryText = "Ваша группа"
            content.textProperties.color = .secondaryLabel
        case .unselected(isEnabled: false):
            content.textProperties.color = .tertiaryLabel
        default:
            break
        }
        contentConfiguration = content

        var button = favoriteButton.configuration ?? .plain()
        button.image = UIImage(systemName: isFavorite ? "star.fill" : "star")
        button.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body)
        button.baseForegroundColor = isFavorite ? nil : .secondaryLabel
        button.contentInsets = .zero
        if #available(iOS 26.0, *) {
            button.symbolContentTransition = animatesSymbol && isSameGroup
                ? UISymbolContentTransition(.replace)
                : nil
        }
        favoriteButton.configuration = button

        if let compareMark {
            configureMark(compareMark)
            accessories = [markAccessory]
        } else {
            accessories = isCurrent ? [.checkmark(), favoriteAccessory] : [favoriteAccessory]
        }

        isAccessibilityElement = true
        accessibilityLabel = group.group_name
        let value = [
            isFavorite ? "В избранном" : nil,
            comparison?.isCompared == true ? "В сравнении" : nil,
        ].compactMap { $0 }
        accessibilityValue = value.isEmpty ? nil : value.joined(separator: ", ")
        accessibilityTraits = isCurrent ? [.button, .selected] : .button
        if let compareMark {
            switch compareMark {
            case .selected:
                accessibilityValue = "В сравнении"
                accessibilityTraits = [.button, .selected]
            case .unselected(let isEnabled):
                accessibilityValue = nil
                accessibilityTraits = isEnabled ? .button : [.button, .notEnabled]
            case .own:
                accessibilityValue = "Ваша группа"
                accessibilityTraits = .notEnabled
            }
            accessibilityCustomActions = []
            return
        }
        var actions = [
            UIAccessibilityCustomAction(
                name: isFavorite ? "Убрать из избранного" : "Добавить в избранное"
            ) { [weak self] _ in
                self?.onToggleFavorite?()
                return true
            }
        ]
        if let comparison {
            actions.insert(
                UIAccessibilityCustomAction(
                    name: comparison.isCompared ? "Убрать из сравнения" : "Сравнить с моей группой"
                ) { _ in
                    comparison.toggle()
                    return true
                },
                at: 0
            )
        }
        accessibilityCustomActions = actions
    }

    private func configureMark(_ mark: CompareMark) {
        let symbol = UIImage.SymbolConfiguration(textStyle: .title3)
        switch mark {
        case .selected(let color):
            markView.image = UIImage(systemName: "checkmark.circle.fill", withConfiguration: symbol)
            markView.tintColor = color
        case .unselected(let isEnabled):
            markView.image = UIImage(systemName: "circle", withConfiguration: symbol)
            markView.tintColor = isEnabled ? .tertiaryLabel : .quaternaryLabel
        case .own:
            markView.image = UIImage(systemName: "circle", withConfiguration: symbol)
            markView.tintColor = .quaternaryLabel
        }
        markView.sizeToFit()
    }
}
