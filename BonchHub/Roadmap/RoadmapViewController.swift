import Combine
import SwiftUI
import UIKit

struct RoadmapScreen: View {
    @Environment(\.openDeepLink) private var openDeepLink
    @Environment(\.openURL) private var openURL

    var body: some View {
        UIKitNavigationScreen {
            RoadmapViewController(source: .store(.shared), openLink: open)
        }
        .ignoresSafeArea()
    }

    private func open(_ link: String) {
        if let deepLink = DeepLink(urlString: link) {
            openDeepLink(deepLink)
        } else if let url = URL(string: link) {
            openURL(url)
        }
    }
}

struct RoadmapPreviewScreen: View {
    let document: RoadmapDocument

    var body: some View {
        UIKitNavigationScreen {
            RoadmapViewController(source: .preview(document.visible), openLink: { _ in })
        }
        .ignoresSafeArea()
    }
}

final class RoadmapViewController: UIViewController {
    enum Source {
        case store(RoadmapStore)
        case preview(RoadmapDocument)
    }

    private let source: Source
    private let openLink: (String) -> Void
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private var shownDocument: RoadmapDocument?
    private var expandedOverrides: [String: Bool] = [:]
    private var subscription: AnyCancellable?

    init(source: Source, openLink: @escaping (String) -> Void) {
        self.source = source
        self.openLink = openLink
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        switch source {
        case .store:
            title = "Дорожная карта"
        case .preview:
            title = "Предпросмотр"
        }
        navigationItem.largeTitleDisplayMode = .always
        view.backgroundColor = .systemGroupedBackground
        WinterBackdropView.install(in: view, mood: .quiet, base: .systemGroupedBackground)

        scrollView.alwaysBounceVertical = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        let content = scrollView.contentLayoutGuide
        let frame = scrollView.frameLayoutGuide
        let width = contentStack.widthAnchor.constraint(
            equalTo: frame.widthAnchor,
            constant: -2 * RoadmapStyle.horizontalInset
        )
        width.priority = .required - 1

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            contentStack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -24),
            contentStack.centerXAnchor.constraint(equalTo: frame.centerXAnchor),
            contentStack.widthAnchor.constraint(lessThanOrEqualToConstant: RoadmapStyle.maxContentWidth),
            width
        ])

        setContentScrollView(scrollView, for: .top)

        switch source {
        case .store(let store):
            let refresh = UIRefreshControl()
            refresh.addAction(UIAction { [weak self, weak refresh] _ in
                Task {
                    await store.refresh(force: true)
                    refresh?.endRefreshing()
                    _ = self
                }
            }, for: .valueChanged)
            scrollView.refreshControl = refresh

            subscription = store.$document
                .removeDuplicates()
                .sink { [weak self] document in self?.show(document) }
            Task { await store.refresh() }
        case .preview(let document):
            show(document)
        }
    }

    private func show(_ document: RoadmapDocument) {
        guard document != shownDocument else { return }
        shownDocument = document

        for view in contentStack.arrangedSubviews {
            contentStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        let milestones = document.milestones
        let latestReleaseID = milestones.first { $0.stage == .released }?.id

        let views = milestones.map { milestone in
            let isCollapsible = milestone.stage == .released && milestone.id != latestReleaseID
                && !milestone.items.isEmpty
            let view = RoadmapMilestoneView(
                milestone: milestone,
                isLatestRelease: milestone.id == latestReleaseID,
                isCollapsible: isCollapsible,
                isExpanded: isCollapsible ? expandedOverrides[milestone.id] ?? false : true
            )
            view.onToggle = { [weak self] isExpanded in
                self?.expandedOverrides[milestone.id] = isExpanded
                self?.animateLayoutChange()
            }
            view.onOpenLink = { [weak self] link in self?.openLink(link) }
            return view
        }
        for view in views {
            contentStack.addArrangedSubview(view)
        }
        for (view, next) in zip(views, views.dropFirst()) {
            view.connectRail(to: next)
        }
        views.last?.connectRail(to: nil)
    }

    private func animateLayoutChange() {
        UIView.animate(springDuration: 0.42, bounce: 0) {
            self.scrollView.layoutIfNeeded()
        }
    }
}

private enum RoadmapStyle {
    static let horizontalInset: CGFloat = 16
    static let maxContentWidth: CGFloat = 560
    static let railWidth: CGFloat = 22
    static let railSpacing: CGFloat = 10
    static let nodeSize: CGFloat = 14
    static let lineWidth: CGFloat = 2
    static let nodeGap: CGFloat = 5
    static let milestoneSpacing: CGFloat = 24
    static let cardCornerRadius: CGFloat = 16
    static let iconSize: CGFloat = 30

    static let solidLineColor = UIColor.systemGray4
    static let dashedLineColor = UIColor.systemGray3

    static func color(for topic: RoadmapTopic) -> UIColor {
        switch topic {
        case .schedule: return .systemBlue
        case .navigator: return .systemPurple
        case .messenger: return .systemPink
        case .profile: return .systemOrange
        case .teachers: return .systemTeal
        case .study: return .systemIndigo
        case .other: return .systemGray
        }
    }

    static func font(_ style: UIFont.TextStyle, weight: UIFont.Weight = .regular) -> UIFont {
        let size: CGFloat
        switch style {
        case .title3: size = 20
        case .footnote: size = 13
        case .caption1: size = 12
        default: size = 15
        }
        return UIFontMetrics(forTextStyle: style).scaledFont(for: .systemFont(ofSize: size, weight: weight))
    }
}

private final class RoadmapMilestoneView: UIView {
    var onToggle: ((Bool) -> Void)?
    var onOpenLink: ((String) -> Void)?

    private let milestone: RoadmapMilestone
    private let isLatestRelease: Bool
    private let isCollapsible: Bool
    private var isExpanded: Bool

    private let node = RoadmapNodeView()
    private let segment: RoadmapRailSegmentView
    private let titleLabel = UILabel()
    private let card = RoadmapCardView()
    private let itemsStack = UIStackView()
    private let summaryLabel = UILabel()
    private let toggleButton = UIButton(type: .system)
    private var itemRows: [UIView] = []

    init(milestone: RoadmapMilestone, isLatestRelease: Bool, isCollapsible: Bool, isExpanded: Bool) {
        self.milestone = milestone
        self.isLatestRelease = isLatestRelease
        self.isCollapsible = isCollapsible
        self.isExpanded = isExpanded
        self.segment = RoadmapRailSegmentView(isDashed: milestone.stage == .planned)
        super.init(frame: .zero)
        setUpSubviews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func connectRail(to next: RoadmapMilestoneView?) {
        let bottom: NSLayoutConstraint
        if let next {
            bottom = segment.bottomAnchor.constraint(equalTo: next.node.topAnchor, constant: -RoadmapStyle.nodeGap)
        } else {
            bottom = segment.bottomAnchor.constraint(equalTo: card.bottomAnchor)
        }
        bottom.isActive = true
    }

    private func setUpSubviews() {
        node.stage = milestone.stage
        node.isHighlighted = isLatestRelease

        titleLabel.font = RoadmapStyle.font(.title3, weight: .semibold)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = milestone.stage == .released && !isLatestRelease ? .secondaryLabel : .label
        titleLabel.text = milestone.title
        titleLabel.accessibilityTraits = .header
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)

        let header = UIStackView(arrangedSubviews: [titleLabel])
        header.axis = .horizontal
        header.alignment = .firstBaseline
        header.spacing = 8
        if let badge = makeBadge() {
            header.addArrangedSubview(badge)
        }
        if let date = milestone.date {
            let dateLabel = UILabel()
            dateLabel.font = RoadmapStyle.font(.subheadline)
            dateLabel.adjustsFontForContentSizeCategory = true
            dateLabel.textColor = .secondaryLabel
            dateLabel.text = date
            header.addArrangedSubview(dateLabel)
        }
        header.addArrangedSubview(UIView())

        configureCard()

        for subview in [segment, node, header, card] as [UIView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            addSubview(subview)
        }

        let railCenter = RoadmapStyle.railWidth / 2
        let contentLeading = RoadmapStyle.railWidth + RoadmapStyle.railSpacing

        NSLayoutConstraint.activate([
            node.centerXAnchor.constraint(equalTo: leadingAnchor, constant: railCenter),
            node.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

            segment.centerXAnchor.constraint(equalTo: node.centerXAnchor),
            segment.widthAnchor.constraint(equalToConstant: RoadmapStyle.lineWidth),
            segment.topAnchor.constraint(equalTo: node.bottomAnchor, constant: RoadmapStyle.nodeGap),

            header.topAnchor.constraint(equalTo: topAnchor),
            header.leadingAnchor.constraint(equalTo: leadingAnchor, constant: contentLeading),
            header.trailingAnchor.constraint(equalTo: trailingAnchor),

            card.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            card.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -RoadmapStyle.milestoneSpacing)
        ])
    }

    private func makeBadge() -> UIView? {
        switch milestone.stage {
        case .planned:
            return nil
        case .inProgress:
            let percent = Int((milestone.progressFraction * 100).rounded())
            return RoadmapBadgeView(text: "в работе · \(percent)%", color: .tintColor)
        case .released:
            return isLatestRelease ? RoadmapBadgeView(text: "текущая", color: .systemGreen) : nil
        }
    }

    private func configureCard() {
        card.isDashed = milestone.stage == .planned

        itemsStack.axis = .vertical
        itemsStack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(itemsStack)
        NSLayoutConstraint.activate([
            itemsStack.topAnchor.constraint(equalTo: card.topAnchor),
            itemsStack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            itemsStack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            itemsStack.bottomAnchor.constraint(equalTo: card.bottomAnchor)
        ])

        if isCollapsible {
            summaryLabel.font = RoadmapStyle.font(.subheadline)
            summaryLabel.adjustsFontForContentSizeCategory = true
            summaryLabel.textColor = .secondaryLabel
            summaryLabel.numberOfLines = 0
            summaryLabel.text = milestone.items.map(\.title).joined(separator: " · ")
            let summary = padded(summaryLabel, bottom: 0)
            summary.isHidden = isExpanded
            summary.alpha = isExpanded ? 0 : 1
            itemsStack.addArrangedSubview(summary)
        }

        for (index, item) in milestone.items.enumerated() {
            let row = RoadmapItemRowView(item: item, showsSeparator: index > 0)
            if let link = item.link {
                row.addAction(UIAction { [weak self] _ in self?.onOpenLink?(link) }, for: .touchUpInside)
            }
            row.isHidden = !isExpanded
            row.alpha = isExpanded ? 1 : 0
            itemRows.append(row)
            itemsStack.addArrangedSubview(row)
        }

        if milestone.stage == .inProgress {
            itemsStack.addArrangedSubview(makeProgressFooter(progress: milestone.progressFraction))
        } else if milestone.items.isEmpty {
            card.isHidden = true
        }

        if isCollapsible {
            var configuration = UIButton.Configuration.plain()
            configuration.imagePlacement = .trailing
            configuration.imagePadding = 4
            configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .footnote, scale: .small)
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 14, bottom: 12, trailing: 14)
            toggleButton.configuration = configuration
            toggleButton.contentHorizontalAlignment = .leading
            toggleButton.addAction(UIAction { [weak self] _ in self?.toggle() }, for: .primaryActionTriggered)
            itemsStack.addArrangedSubview(toggleButton)
            updateToggleButton()
        }
    }

    private func makeProgressFooter(progress: Double) -> UIView {
        let bar = UIProgressView(progressViewStyle: .default)
        bar.progress = Float(progress)
        bar.trackTintColor = .tertiarySystemFill

        let caption = UILabel()
        caption.font = RoadmapStyle.font(.footnote)
        caption.adjustsFontForContentSizeCategory = true
        caption.textColor = .secondaryLabel
        caption.text = "Готово примерно на \(Int((progress * 100).rounded()))%"

        let stack = UIStackView(arrangedSubviews: [bar, caption])
        stack.axis = .vertical
        stack.spacing = 6
        stack.isAccessibilityElement = true
        stack.accessibilityLabel = caption.text
        return padded(stack, top: 4)
    }

    private func padded(_ view: UIView, top: CGFloat = 12, bottom: CGFloat = 12) -> UIView {
        let container = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: container.topAnchor, constant: top),
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -bottom)
        ])
        return container
    }

    private func toggle() {
        isExpanded.toggle()
        updateToggleButton()

        let summary = summaryLabel.superview
        UIView.animate(springDuration: 0.42, bounce: 0) {
            for row in self.itemRows where row.isHidden == self.isExpanded {
                row.isHidden = !self.isExpanded
            }
            for row in self.itemRows {
                row.alpha = self.isExpanded ? 1 : 0
            }
            if summary?.isHidden != self.isExpanded {
                summary?.isHidden = self.isExpanded
            }
            summary?.alpha = self.isExpanded ? 0 : 1
        }
        onToggle?(isExpanded)
    }

    private func updateToggleButton() {
        var configuration = toggleButton.configuration
        var title = AttributedString(isExpanded ? "Свернуть" : "Показать всё")
        title.font = RoadmapStyle.font(.subheadline, weight: .medium)
        configuration?.attributedTitle = title
        configuration?.image = UIImage(systemName: isExpanded ? "chevron.up" : "chevron.down")
        toggleButton.configuration = configuration
    }
}

private final class RoadmapItemRowView: UIControl {
    private let hasLink: Bool

    init(item: RoadmapItem, showsSeparator: Bool) {
        hasLink = item.link != nil
        super.init(frame: .zero)

        let tile = UIView()
        tile.backgroundColor = RoadmapStyle.color(for: item.topic)
        tile.layer.cornerRadius = 8
        tile.layer.cornerCurve = .continuous

        let symbolConfiguration = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        let icon = UIImageView(image:
            UIImage(systemName: item.symbolName, withConfiguration: symbolConfiguration)
                ?? UIImage(systemName: "sparkles", withConfiguration: symbolConfiguration)
        )
        icon.tintColor = .white
        icon.contentMode = .center

        let titleLabel = UILabel()
        titleLabel.font = RoadmapStyle.font(.subheadline, weight: .semibold)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 0
        titleLabel.text = item.title

        let detailsLabel = UILabel()
        detailsLabel.font = RoadmapStyle.font(.subheadline)
        detailsLabel.adjustsFontForContentSizeCategory = true
        detailsLabel.textColor = .secondaryLabel
        detailsLabel.numberOfLines = 0
        detailsLabel.text = item.details

        let separator = UIView()
        separator.backgroundColor = .separator
        separator.isHidden = !showsSeparator

        let chevron = UIImageView(image: UIImage(
            systemName: "chevron.forward",
            withConfiguration: UIImage.SymbolConfiguration(textStyle: .footnote, scale: .medium)
        ))
        chevron.tintColor = .tertiaryLabel
        chevron.isHidden = !hasLink
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)

        for subview in [tile, titleLabel, detailsLabel, separator, chevron] as [UIView] {
            subview.isUserInteractionEnabled = false
            subview.translatesAutoresizingMaskIntoConstraints = false
            addSubview(subview)
        }
        icon.translatesAutoresizingMaskIntoConstraints = false
        tile.addSubview(icon)

        let pixel = 1 / max(UITraitCollection.current.displayScale, 1)
        NSLayoutConstraint.activate([
            tile.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            tile.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            tile.widthAnchor.constraint(equalToConstant: RoadmapStyle.iconSize),
            tile.heightAnchor.constraint(equalToConstant: RoadmapStyle.iconSize),
            tile.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -12),

            icon.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: tile.centerYAnchor),

            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 11),
            titleLabel.leadingAnchor.constraint(equalTo: tile.trailingAnchor, constant: 12),
            titleLabel.trailingAnchor.constraint(equalTo: hasLink ? chevron.leadingAnchor : trailingAnchor, constant: hasLink ? -8 : -14),

            chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor),

            detailsLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 1),
            detailsLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            detailsLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
            detailsLabel.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -11),

            separator.topAnchor.constraint(equalTo: topAnchor),
            separator.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: pixel)
        ])

        isAccessibilityElement = true
        accessibilityLabel = item.details.isEmpty ? item.title : "\(item.title). \(item.details)"
        accessibilityTraits = hasLink ? .button : .staticText
        isEnabled = hasLink
    }

    override var isHighlighted: Bool {
        didSet {
            guard hasLink, isHighlighted != oldValue else { return }
            UIView.animate(withDuration: isHighlighted ? 0 : 0.3) {
                self.backgroundColor = self.isHighlighted ? .tertiarySystemFill : .clear
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private final class RoadmapCardView: UIView {
    var isDashed = false {
        didSet { applyStyle() }
    }

    private let border = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = RoadmapStyle.cardCornerRadius
        layer.cornerCurve = .continuous
        clipsToBounds = true

        border.fillColor = nil
        border.lineWidth = 1.5
        border.lineDashPattern = [5, 4]
        layer.addSublayer(border)

        applyStyle()
        _ = registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (card: RoadmapCardView, _) in
            card.applyStyle()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let inset = border.lineWidth / 2
        border.frame = bounds
        border.path = UIBezierPath(
            roundedRect: bounds.insetBy(dx: inset, dy: inset),
            cornerRadius: RoadmapStyle.cardCornerRadius - inset
        ).cgPath
        CATransaction.commit()
    }

    private func applyStyle() {
        backgroundColor = isDashed ? .clear : .secondarySystemGroupedBackground
        border.isHidden = !isDashed
        border.strokeColor = RoadmapStyle.dashedLineColor.resolvedColor(with: traitCollection).cgColor
    }
}

private final class RoadmapNodeView: UIView {
    var stage: RoadmapStage = .planned {
        didSet { applyStyle() }
    }
    var isHighlighted = false {
        didSet { applyStyle() }
    }

    private let halo = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = RoadmapStyle.nodeSize / 2

        halo.isUserInteractionEnabled = false
        halo.translatesAutoresizingMaskIntoConstraints = false
        let haloSize = RoadmapStyle.nodeSize + 10
        halo.layer.cornerRadius = haloSize / 2
        addSubview(halo)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: RoadmapStyle.nodeSize),
            heightAnchor.constraint(equalToConstant: RoadmapStyle.nodeSize),
            halo.centerXAnchor.constraint(equalTo: centerXAnchor),
            halo.centerYAnchor.constraint(equalTo: centerYAnchor),
            halo.widthAnchor.constraint(equalToConstant: haloSize),
            halo.heightAnchor.constraint(equalToConstant: haloSize)
        ])
        sendSubviewToBack(halo)

        applyStyle()
        _ = registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (node: RoadmapNodeView, _) in
            node.applyStyle()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        applyStyle()
    }

    private func applyStyle() {
        halo.isHidden = true
        layer.borderWidth = 0
        switch stage {
        case .planned:
            backgroundColor = .systemGroupedBackground
            layer.borderWidth = RoadmapStyle.lineWidth
            layer.borderColor = RoadmapStyle.dashedLineColor.resolvedColor(with: traitCollection).cgColor
        case .inProgress:
            backgroundColor = tintColor
            halo.isHidden = false
            halo.backgroundColor = tintColor.withAlphaComponent(0.2)
        case .released:
            backgroundColor = isHighlighted ? .systemGreen : RoadmapStyle.dashedLineColor
        }
    }
}

private final class RoadmapRailSegmentView: UIView {
    private let isDashed: Bool

    override class var layerClass: AnyClass { CAShapeLayer.self }
    private var shapeLayer: CAShapeLayer { layer as! CAShapeLayer }

    init(isDashed: Bool) {
        self.isDashed = isDashed
        super.init(frame: .zero)
        isUserInteractionEnabled = false

        if isDashed {
            shapeLayer.lineWidth = RoadmapStyle.lineWidth
            shapeLayer.lineCap = .round
            shapeLayer.lineDashPattern = [1, 6]
        } else {
            layer.cornerRadius = RoadmapStyle.lineWidth / 2
        }
        applyColor()
        _ = registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (segment: RoadmapRailSegmentView, _) in
            segment.applyColor()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard isDashed else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: bounds.midX, y: 0))
        path.addLine(to: CGPoint(x: bounds.midX, y: bounds.height))
        shapeLayer.path = path.cgPath
        CATransaction.commit()
    }

    private func applyColor() {
        if isDashed {
            backgroundColor = .clear
            shapeLayer.strokeColor = RoadmapStyle.dashedLineColor.resolvedColor(with: traitCollection).cgColor
        } else {
            backgroundColor = RoadmapStyle.solidLineColor
        }
    }
}

private final class RoadmapBadgeView: UIView {
    init(text: String, color: UIColor) {
        super.init(frame: .zero)
        backgroundColor = color.withAlphaComponent(0.15)
        layer.cornerCurve = .continuous

        let label = UILabel()
        label.font = RoadmapStyle.font(.caption1, weight: .semibold)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = color
        label.text = text
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8)
        ])
        setContentHuggingPriority(.required, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var forFirstBaselineLayout: UIView { subviews.first ?? self }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }
}
