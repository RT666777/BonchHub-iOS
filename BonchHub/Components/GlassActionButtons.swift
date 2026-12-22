import SwiftUI
import UIKit

struct GlassActionItem {
    enum Style {
        case regular
        case prominent
        case destructive
    }

    enum Feedback {
        case tap
        case toggle
    }

    struct Confirmation {
        let title: String
        let message: String
        let actionTitle: String
    }

    enum SymbolEffect {
        case none
        case bellSwing
        case bounce
    }

    let title: String
    let systemImage: String
    var style: Style = .regular
    var symbolEffect: SymbolEffect = .none
    let feedback: Feedback
    var confirmation: Confirmation?
    var isBusy = false
    var isEnabled = true
    let action: () -> Void
}

enum GlassActionShape {
    case circle
    case capsule
}

struct GlassActionsRow: UIViewRepresentable {
    let items: [GlassActionItem]
    var shape: GlassActionShape = .circle

    func makeUIView(context: Context) -> GlassActionsRowView {
        GlassActionsRowView(shape: shape)
    }

    func updateUIView(_ uiView: GlassActionsRowView, context: Context) {
        uiView.configure(items: items)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: GlassActionsRowView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let height = uiView.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        return CGSize(width: width, height: height)
    }
}

final class GlassActionsRowView: UIView {
    private let shape: GlassActionShape
    private let stackView = UIStackView()
    private var itemViews: [GlassActionItemView] = []

    init(shape: GlassActionShape) {
        self.shape = shape
        super.init(frame: .zero)
        stackView.axis = .horizontal
        stackView.alignment = shape == .circle ? .top : .fill
        stackView.distribution = .fillEqually
        stackView.spacing = shape == .capsule ? 12 : 0
        stackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stackView)
        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor),
            stackView.topAnchor.constraint(equalTo: topAnchor),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(items: [GlassActionItem]) {
        while itemViews.count < items.count {
            let itemView = GlassActionItemView(shape: shape)
            itemViews.append(itemView)
            stackView.addArrangedSubview(itemView)
        }
        var visibilityChanges: [(GlassActionItemView, isHidden: Bool)] = []
        for (index, itemView) in itemViews.enumerated() {
            let isShown = index < items.count
            if isShown {
                itemView.configure(with: items[index])
            }
            if itemView.isHidden == isShown {
                visibilityChanges.append((itemView, !isShown))
            }
        }
        guard !visibilityChanges.isEmpty else { return }

        let apply = {
            for (itemView, isHidden) in visibilityChanges {
                itemView.isHidden = isHidden
                itemView.alpha = isHidden ? 0 : 1
            }
            self.stackView.layoutIfNeeded()
        }
        if window == nil {
            apply()
        } else {
            UIView.animate(springDuration: 0.35, bounce: 0, animations: apply)
        }
    }
}

final class GlassActionItemView: UIView {
    private static let circleSize: CGFloat = 54
    private static let capsuleMinimumHeight: CGFloat = 50

    private let shape: GlassActionShape

    private let circleView: UIView
    private let button = UIButton(type: .custom)
    private let symbolView = UIImageView()
    private let titleLabel = UILabel()
    private var action: (() -> Void)?
    private var confirmation: GlassActionItem.Confirmation?
    private var systemImage: String?
    private var appearance: Appearance?
    private var feedback: GlassActionItem.Feedback = .tap
    private lazy var tapFeedback = UIImpactFeedbackGenerator(style: .light, view: self)
    private lazy var toggleFeedback = UIImpactFeedbackGenerator(style: .medium, view: self)

    init(shape: GlassActionShape) {
        self.shape = shape
        if #available(iOS 26.0, *) {
            circleView = UIVisualEffectView(effect: nil)
        } else {
            circleView = UIView()
        }
        super.init(frame: .zero)

        switch shape {
        case .circle:
            circleView.layer.cornerRadius = Self.circleSize / 2
            circleView.layer.cornerCurve = .circular
        case .capsule:
            if #available(iOS 26.0, *) {
                circleView.cornerConfiguration = .capsule()
            }
        }
        circleView.clipsToBounds = true
        circleView.translatesAutoresizingMaskIntoConstraints = false

        symbolView.contentMode = .center
        symbolView.isUserInteractionEnabled = false
        symbolView.preferredSymbolConfiguration = shape == .circle
            ? UIImage.SymbolConfiguration(pointSize: 20, weight: .medium)
            : UIImage.SymbolConfiguration(textStyle: .body).applying(UIImage.SymbolConfiguration(weight: .semibold))
        symbolView.translatesAutoresizingMaskIntoConstraints = false
        button.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            superview?.bringSubviewToFront(self)
            currentFeedbackGenerator?.prepare()
        }, for: .touchDown)
        button.addAction(UIAction { [weak self] _ in
            self?.performAction()
        }, for: .primaryActionTriggered)
        button.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textAlignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        switch shape {
        case .circle:
            titleLabel.font = .preferredFont(forTextStyle: .caption1)
            titleLabel.textColor = .secondaryLabel
            titleLabel.numberOfLines = 2
            layoutAsCircle()
        case .capsule:
            titleLabel.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: 17, weight: .semibold))
            titleLabel.numberOfLines = 1
            layoutAsCapsule()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var glassContent: UIView {
        (circleView as? UIVisualEffectView)?.contentView ?? circleView
    }

    private func layoutAsCircle() {
        addSubview(titleLabel)
        addSubview(circleView)
        let buttonContainer = glassContent
        buttonContainer.addSubview(symbolView)
        buttonContainer.addSubview(button)
        NSLayoutConstraint.activate([
            circleView.topAnchor.constraint(equalTo: topAnchor),
            circleView.centerXAnchor.constraint(equalTo: centerXAnchor),
            circleView.widthAnchor.constraint(equalToConstant: Self.circleSize),
            circleView.heightAnchor.constraint(equalToConstant: Self.circleSize),

            symbolView.centerXAnchor.constraint(equalTo: buttonContainer.centerXAnchor),
            symbolView.centerYAnchor.constraint(equalTo: buttonContainer.centerYAnchor),

            button.leadingAnchor.constraint(equalTo: buttonContainer.leadingAnchor),
            button.trailingAnchor.constraint(equalTo: buttonContainer.trailingAnchor),
            button.topAnchor.constraint(equalTo: buttonContainer.topAnchor),
            button.bottomAnchor.constraint(equalTo: buttonContainer.bottomAnchor),

            titleLabel.topAnchor.constraint(equalTo: circleView.bottomAnchor, constant: 6),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            titleLabel.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    private func layoutAsCapsule() {
        let content = UIStackView(arrangedSubviews: [symbolView, titleLabel])
        content.axis = .horizontal
        content.alignment = .center
        content.spacing = 6
        content.isUserInteractionEnabled = false
        content.translatesAutoresizingMaskIntoConstraints = false

        addSubview(circleView)
        let container = glassContent
        container.addSubview(content)
        container.addSubview(button)
        NSLayoutConstraint.activate([
            circleView.topAnchor.constraint(equalTo: topAnchor),
            circleView.leadingAnchor.constraint(equalTo: leadingAnchor),
            circleView.trailingAnchor.constraint(equalTo: trailingAnchor),
            circleView.bottomAnchor.constraint(equalTo: bottomAnchor),
            circleView.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.capsuleMinimumHeight),

            content.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            content.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            content.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 16),
            content.topAnchor.constraint(greaterThanOrEqualTo: container.topAnchor, constant: 14),

            button.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            button.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            button.topAnchor.constraint(equalTo: container.topAnchor),
            button.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if shape == .capsule, #unavailable(iOS 26.0) {
            circleView.layer.cornerRadius = circleView.bounds.height / 2
        }
    }

    private struct Appearance: Equatable {
        let style: GlassActionItem.Style
        let isEnabled: Bool
    }

    func configure(with item: GlassActionItem) {
        action = item.action
        confirmation = item.confirmation
        feedback = item.feedback
        button.isUserInteractionEnabled = !item.isBusy
        button.isEnabled = item.isEnabled
        button.accessibilityLabel = item.title

        let newAppearance = Appearance(style: item.style, isEnabled: item.isEnabled)
        if appearance != newAppearance {
            appearance = newAppearance
            applyAppearance(newAppearance)
        }

        let isSymbolChange = systemImage != nil && systemImage != item.systemImage
        if systemImage != item.systemImage {
            systemImage = item.systemImage
            if let image = UIImage(systemName: item.systemImage) {
                if isSymbolChange {
                    symbolView.setSymbolImage(image, contentTransition: .replace.magic(fallback: .replace.downUp))
                } else {
                    symbolView.image = image
                }
            }
        }

        if titleLabel.text != item.title {
            if isSymbolChange {
                UIView.transition(with: titleLabel, duration: 0.2, options: .transitionCrossDissolve) {
                    self.titleLabel.text = item.title
                }
            } else {
                titleLabel.text = item.title
            }
        }

        if isSymbolChange {
            playSymbolEffect(item.symbolEffect)
        }
    }

    private var currentFeedbackGenerator: UIImpactFeedbackGenerator? {
        guard HapticManager.shared.isEnabled else { return nil }
        switch feedback {
        case .tap: return tapFeedback
        case .toggle: return toggleFeedback
        }
    }

    private func performAction() {
        currentFeedbackGenerator?.impactOccurred(at: CGPoint(x: bounds.midX, y: circleView.frame.midY))
        if let confirmation {
            presentConfirmation(confirmation)
        } else {
            action?()
        }
    }

    private func presentConfirmation(_ confirmation: GlassActionItem.Confirmation) {
        guard let presenter = hostingViewController, presenter.presentedViewController == nil else { return }

        let sheet = UIAlertController(
            title: confirmation.title,
            message: confirmation.message,
            preferredStyle: .actionSheet
        )
        sheet.addAction(UIAlertAction(title: confirmation.actionTitle, style: .destructive) { [weak self] _ in
            self?.action?()
        })
        sheet.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = circleView
            popover.sourceRect = circleView.bounds
        }
        presenter.present(sheet, animated: true)
    }

    private var hostingViewController: UIViewController? {
        sequence(first: self as UIResponder, next: \.next).lazy.compactMap { $0 as? UIViewController }.first
    }

    private func applyAppearance(_ appearance: Appearance) {
        let accent = UIColor.systemBlue
        let isProminent = appearance.style == .prominent && appearance.isEnabled

        if #available(iOS 26.0, *), let glassView = circleView as? UIVisualEffectView {
            let glass = UIGlassEffect(style: .regular)
            glass.isInteractive = appearance.isEnabled
            glass.tintColor = isProminent ? accent : nil
            glassView.effect = glass
        } else {
            circleView.backgroundColor = isProminent ? accent : .secondarySystemGroupedBackground
        }

        guard appearance.isEnabled else {
            symbolView.tintColor = .tertiaryLabel
            titleLabel.textColor = .tertiaryLabel
            return
        }

        let foreground: UIColor
        switch appearance.style {
        case .regular: foreground = accent
        case .prominent: foreground = .white
        case .destructive: foreground = .systemRed
        }
        symbolView.tintColor = foreground
        titleLabel.textColor = shape == .capsule ? foreground : .secondaryLabel
    }

    private func playSymbolEffect(_ effect: GlassActionItem.SymbolEffect) {
        let imageView = symbolView
        switch effect {
        case .none:
            break
        case .bellSwing:
            imageView.addSymbolEffect(.wiggle.clockwise, options: .nonRepeating)
        case .bounce:
            imageView.addSymbolEffect(.bounce, options: .nonRepeating)
        }
    }
}
