import UIKit

struct ChatContextMenuAction {
    let title: String
    let image: UIImage?
    let isDestructive: Bool
    let handler: () -> Void

    init(title: String, systemImage: String, isDestructive: Bool = false, handler: @escaping () -> Void) {
        self.title = title
        self.image = UIImage(systemName: systemImage)
        self.isDestructive = isDestructive
        self.handler = handler
    }
}

struct ChatContextMenuReactions {
    let quick: [String]
    let extra: [String]
    let chosen: String?
    let onSelect: (String, ChatReactionFlight?) -> Void
}

struct ChatContextMenuSource {
    let snapshot: UIView
    let frameInWindow: CGRect
    let isOutgoing: Bool
    let setSourceHidden: (Bool) -> Void
    let currentFrameInWindow: () -> CGRect?
    var pressedScale: CGFloat = 1
    var shrinksToFit = false
}

final class ChatMessageContextMenu: UIView {
    private enum Layout {
        static let screenMargin: CGFloat = 8
        static let spacing: CGFloat = 8
    }

    private let source: ChatContextMenuSource
    private let reactions: ChatContextMenuReactions?
    private let actions: [ChatContextMenuAction]
    private let onDismiss: (() -> Void)?

    private let backgroundBlurView = UIVisualEffectView(effect: nil)
    private let dimmingView = UIView()
    private let bubbleContainer = UIScrollView()
    private var reactionPanel: ChatContextReactionPanelView?
    private var actionsView: ChatContextActionsView?

    private var targetBubbleFrame: CGRect = .zero
    private var fitScale: CGFloat = 1
    private var isDismissing = false
    private var laidOutSize: CGSize = .zero
    private var pressOrigin: CGPoint?
    private var isPressTracking = false
    private weak var pressedControl: UIControl?

    private init(
        source: ChatContextMenuSource,
        reactions: ChatContextMenuReactions?,
        actions: [ChatContextMenuAction],
        onDismiss: (() -> Void)?
    ) {
        self.source = source
        self.reactions = reactions
        self.actions = actions
        self.onDismiss = onDismiss
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @discardableResult
    static func present(
        in window: UIWindow,
        source: ChatContextMenuSource,
        reactions: ChatContextMenuReactions?,
        actions: [ChatContextMenuAction],
        onDismiss: (() -> Void)? = nil
    ) -> ChatMessageContextMenu {
        let menu = ChatMessageContextMenu(source: source, reactions: reactions, actions: actions, onDismiss: onDismiss)
        menu.frame = window.bounds
        menu.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(menu)
        menu.build(in: window)
        menu.animateIn()
        return menu
    }

    private func build(in window: UIWindow) {
        accessibilityViewIsModal = true

        backgroundBlurView.frame = bounds
        backgroundBlurView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(backgroundBlurView)

        dimmingView.frame = bounds
        dimmingView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dimmingView.backgroundColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(white: 0, alpha: 0.25)
                : UIColor(white: 0, alpha: 0.08)
        }
        dimmingView.alpha = 0
        addSubview(dimmingView)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleBackgroundTap(_:)))
        tap.cancelsTouchesInView = false
        addGestureRecognizer(tap)

        bubbleContainer.clipsToBounds = true
        bubbleContainer.showsVerticalScrollIndicator = false
        bubbleContainer.alwaysBounceVertical = false
        bubbleContainer.contentInsetAdjustmentBehavior = .never
        bubbleContainer.isAccessibilityElement = false
        addSubview(bubbleContainer)
        source.snapshot.isUserInteractionEnabled = false
        bubbleContainer.addSubview(source.snapshot)

        if let reactions {
            let panel = ChatContextReactionPanelView(reactions: reactions, alignsTrailing: source.isOutgoing)
            panel.onSelect = { [weak self] item in self?.selectReaction(item) }
            panel.onExpand = { [weak self] in self?.expandReactions() }
            addSubview(panel)
            reactionPanel = panel
        }
        if !actions.isEmpty {
            let view = ChatContextActionsView(actions: actions)
            view.onSelect = { [weak self] index in self?.performAction(at: index) }
            addSubview(view)
            actionsView = view
        }

        layoutMenu(in: window)
        laidOutSize = bounds.size
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard laidOutSize != .zero, bounds.size != laidOutSize else { return }
        dismiss()
    }

    private func layoutMenu(in window: UIWindow) {
        let safe = window.safeAreaInsets
        let minY = safe.top + Layout.screenMargin
        let maxY = bounds.height - safe.bottom - Layout.screenMargin
        let maxWidth = bounds.width - Layout.screenMargin * 2
        let bubble = source.frameInWindow

        let panelSize = reactionPanel?.collapsedSize(maxWidth: maxWidth) ?? .zero
        let actionsSize = actionsView?.preferredSize(maxWidth: maxWidth) ?? .zero
        let panelBlock = panelSize.height > 0 ? panelSize.height + Layout.spacing : 0
        let actionsBlock = actionsSize.height > 0 ? actionsSize.height + Layout.spacing : 0

        let availableForBubble = max(44, maxY - minY - panelBlock - actionsBlock)
        fitScale = source.shrinksToFit && bubble.height > availableForBubble
            ? availableForBubble / bubble.height
            : 1
        let bubbleSize = fitScale < 1
            ? CGSize(width: bubble.width * fitScale, height: availableForBubble)
            : CGSize(width: bubble.width, height: min(bubble.height, availableForBubble))
        let bubbleX = fitScale < 1 ? bubble.midX - bubbleSize.width / 2 : bubble.minX
        let totalHeight = panelBlock + bubbleSize.height + actionsBlock

        var top = bubble.minY - panelBlock
        top = min(max(top, minY), maxY - totalHeight)

        func alignedX(width: CGFloat) -> CGFloat {
            let desired = source.isOutgoing ? bubbleX + bubbleSize.width - width : bubbleX
            return min(max(desired, Layout.screenMargin), bounds.width - Layout.screenMargin - width)
        }

        if let reactionPanel {
            reactionPanel.frame = CGRect(
                x: alignedX(width: panelSize.width),
                y: top,
                width: panelSize.width,
                height: panelSize.height
            )
        }

        targetBubbleFrame = CGRect(origin: CGPoint(x: bubbleX, y: top + panelBlock), size: bubbleSize)
        bubbleContainer.frame = targetBubbleFrame
        source.snapshot.transform = .identity
        source.snapshot.frame = CGRect(origin: .zero, size: bubble.size)
        if fitScale < 1 {
            bubbleContainer.contentSize = bubbleSize
            source.snapshot.transform = CGAffineTransform(scaleX: fitScale, y: fitScale)
            source.snapshot.center = CGPoint(x: bubbleSize.width / 2, y: bubbleSize.height / 2)
        } else {
            bubbleContainer.contentSize = bubble.size
        }

        if let actionsView {
            actionsView.frame = CGRect(
                x: alignedX(width: actionsSize.width),
                y: targetBubbleFrame.maxY + Layout.spacing,
                width: actionsSize.width,
                height: actionsSize.height
            )
        }
    }

    private static func spring(_ duration: TimeInterval, _ animations: @escaping () -> Void, completion: ((Bool) -> Void)? = nil) {
        UIView.animate(
            withDuration: duration,
            delay: 0,
            usingSpringWithDamping: 0.86,
            initialSpringVelocity: 0,
            options: [.beginFromCurrentState, .allowUserInteraction],
            animations: animations,
            completion: completion
        )
    }

    private func animateIn() {
        source.setSourceHidden(true)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        if fitScale < 1 {
            bubbleContainer.transform = transform(matching: source.frameInWindow, scale: source.pressedScale)
        } else {
            let startOffset = source.frameInWindow.minY - targetBubbleFrame.minY
            bubbleContainer.transform = Self.liftStartTransform(
                offsetY: startOffset,
                scale: source.pressedScale,
                contentHeight: source.frameInWindow.height,
                visibleHeight: targetBubbleFrame.height
            )
        }

        reactionPanel?.prepareForAppearance()
        actionsView.map { view in
            view.alpha = 0
            view.transform = Self.scaleTransform(0.6, for: view, anchorTop: true, trailing: source.isOutgoing)
        }

        UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseOut]) {
            self.backgroundBlurView.effect = UIBlurEffect(style: .systemUltraThinMaterial)
            self.dimmingView.alpha = 1
        }
        Self.spring(0.45) {
            self.bubbleContainer.transform = .identity
            self.actionsView?.alpha = 1
            self.actionsView?.transform = .identity
        }
        reactionPanel?.animateAppearance()
    }

    private static func liftStartTransform(
        offsetY: CGFloat,
        scale: CGFloat,
        contentHeight: CGFloat,
        visibleHeight: CGFloat
    ) -> CGAffineTransform {
        guard scale != 1 else { return CGAffineTransform(translationX: 0, y: offsetY) }
        let contentMidFromContainerMid = contentHeight / 2 - visibleHeight / 2
        return CGAffineTransform(translationX: 0, y: offsetY + contentMidFromContainerMid * (1 - scale))
            .scaledBy(x: scale, y: scale)
    }

    private func transform(matching frame: CGRect, scale: CGFloat) -> CGAffineTransform {
        let relative = scale / fitScale
        return CGAffineTransform(
            translationX: frame.midX - targetBubbleFrame.midX,
            y: frame.midY - targetBubbleFrame.midY
        )
        .scaledBy(x: relative, y: relative)
    }

    private static func scaleTransform(_ scale: CGFloat, for view: UIView, anchorTop: Bool, trailing: Bool) -> CGAffineTransform {
        let size = view.bounds.size
        let anchorX = trailing ? size.width / 2 : -size.width / 2
        let anchorY = anchorTop ? -size.height / 2 : size.height / 2
        return CGAffineTransform(translationX: anchorX * (1 - scale), y: anchorY * (1 - scale))
            .scaledBy(x: scale, y: scale)
    }

    func dismiss(then completion: (() -> Void)? = nil) {
        guard !isDismissing else { return }
        isDismissing = true

        let returnFrame = source.currentFrameInWindow()
        let returnOffset = (returnFrame ?? targetBubbleFrame).minY - targetBubbleFrame.minY
        UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState]) {
            self.backgroundBlurView.effect = nil
            self.dimmingView.alpha = 0
            self.reactionPanel?.alpha = 0
            self.reactionPanel?.transform = self.reactionPanel.map {
                Self.scaleTransform(0.8, for: $0, anchorTop: false, trailing: self.source.isOutgoing)
            } ?? .identity
            self.actionsView?.alpha = 0
            self.actionsView?.transform = self.actionsView.map {
                Self.scaleTransform(0.8, for: $0, anchorTop: true, trailing: self.source.isOutgoing)
            } ?? .identity
            self.bubbleContainer.contentOffset = .zero
            if self.fitScale < 1 {
                self.bubbleContainer.transform = self.transform(matching: returnFrame ?? self.targetBubbleFrame, scale: returnFrame == nil ? self.fitScale : 1)
            } else {
                self.bubbleContainer.transform = CGAffineTransform(translationX: 0, y: returnOffset)
            }
            if returnFrame == nil {
                self.bubbleContainer.alpha = 0
            }
        } completion: { _ in
            self.source.setSourceHidden(false)
            self.removeFromSuperview()
            self.onDismiss?()
            completion?()
        }
    }

    private func selectReaction(_ item: ChatContextReactionItemView) {
        guard !isDismissing else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        let emoji = item.emoji
        var flight: ChatReactionFlight?
        if let window {
            flight = ChatReactionFlight(
                emoji: emoji,
                font: item.emojiFont,
                frameInWindow: item.emojiFrame(in: window),
                window: window
            )
            item.setEmojiHidden(true)
            flight?.liftUp()
        }
        let onSelect = reactions?.onSelect
        dismiss {
            if let onSelect {
                onSelect(emoji, flight)
            } else {
                flight?.dissolve()
            }
        }
    }

    private func performAction(at index: Int) {
        guard actions.indices.contains(index) else { return }
        let handler = actions[index].handler
        dismiss(then: handler)
    }

    private func expandReactions() {
        guard let reactionPanel else { return }
        let maxWidth = bounds.width - Layout.screenMargin * 2
        let expanded = reactionPanel.expandedSize(maxWidth: maxWidth)
        let minY = safeAreaInsets.top + Layout.screenMargin
        let expandedY = max(minY, reactionPanel.frame.maxY - expanded.height)
        Self.spring(0.4) {
            reactionPanel.frame = CGRect(
                x: reactionPanel.frame.minX,
                y: expandedY,
                width: expanded.width,
                height: expanded.height
            )
            reactionPanel.setExpanded(true)
            reactionPanel.layoutIfNeeded()
            self.actionsView?.alpha = 0
        }
        actionsView?.isUserInteractionEnabled = false
    }

    func trackPress(at point: CGPoint) {
        guard !isDismissing else { return }
        guard let origin = pressOrigin else {
            pressOrigin = point
            return
        }
        if !isPressTracking {
            guard hypot(point.x - origin.x, point.y - origin.y) > 10 else { return }
            isPressTracking = true
        }
        let control = pressControl(at: point)
        guard control !== pressedControl else { return }
        pressedControl?.isHighlighted = false
        pressedControl = control
        if let control {
            control.isHighlighted = true
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    func endPress(at point: CGPoint) {
        if isPressTracking {
            trackPress(at: point)
        }
        let control = isPressTracking ? pressedControl : nil
        cancelPress()
        control?.sendActions(for: .touchUpInside)
    }

    func cancelPress() {
        pressedControl?.isHighlighted = false
        pressedControl = nil
        pressOrigin = nil
        isPressTracking = false
    }

    private func pressControl(at point: CGPoint) -> UIControl? {
        var candidate = hitTest(point, with: nil)
        while let view = candidate, view !== self {
            if let control = view as? UIControl, control.isEnabled {
                return control
            }
            candidate = view.superview
        }
        return nil
    }

    @objc
    private func handleBackgroundTap(_ recognizer: UITapGestureRecognizer) {
        let point = recognizer.location(in: self)
        if let reactionPanel, reactionPanel.frame.contains(point) { return }
        if let actionsView, actionsView.alpha > 0, actionsView.frame.contains(point) { return }
        dismiss()
    }

    override func accessibilityPerformEscape() -> Bool {
        dismiss()
        return true
    }
}

final class ChatContextReactionPanelView: UIView {
    private enum Layout {
        static let itemSide: CGFloat = 36
        static let itemSpacing: CGFloat = 8
        static let sideInset: CGFloat = 6
        static let verticalInset: CGFloat = 8
        static let expandSide: CGFloat = 30
        static let expandTrailingInset: CGFloat = 9
        static let columns = 8
        static let cornerRadius: CGFloat = 26
    }

    var onSelect: ((ChatContextReactionItemView) -> Void)?
    var onExpand: (() -> Void)?

    private let reactions: ChatContextMenuReactions
    private let alignsTrailing: Bool
    private let backgroundView = UIVisualEffectView(effect: GlassStyling.surfaceEffect())
    private let contentView = UIView()
    private var itemViews: [ChatContextReactionItemView] = []
    private let expandButton = UIButton(type: .system)
    private(set) var isExpanded = false
    private var itemSide = Layout.itemSide

    init(reactions: ChatContextMenuReactions, alignsTrailing: Bool) {
        self.reactions = reactions
        self.alignsTrailing = alignsTrailing
        super.init(frame: .zero)

        GlassStyling.applyLegacyShadow(to: self, radius: 16, opacity: 0.16, offsetY: 4)
        if #available(iOS 26.0, *) {
            backgroundView.cornerConfiguration = .corners(radius: .fixed(Layout.cornerRadius))
        } else {
            backgroundView.layer.cornerRadius = Layout.cornerRadius
            backgroundView.layer.cornerCurve = .continuous
            backgroundView.clipsToBounds = true
        }
        addSubview(backgroundView)

        contentView.layer.cornerRadius = Layout.cornerRadius
        contentView.layer.cornerCurve = .continuous
        contentView.clipsToBounds = true
        backgroundView.contentView.addSubview(contentView)

        let chosen = reactions.chosen.map { Self.canonical($0) }
        for emoji in reactions.quick + reactions.extra {
            let item = ChatContextReactionItemView(emoji: emoji, isChosen: Self.canonical(emoji) == chosen)
            item.addTarget(self, action: #selector(handleItem(_:)), for: .touchUpInside)
            contentView.addSubview(item)
            itemViews.append(item)
        }

        if !reactions.extra.isEmpty {
            let configuration = UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)
            expandButton.setImage(UIImage(systemName: "chevron.down", withConfiguration: configuration), for: .normal)
            expandButton.tintColor = .secondaryLabel
            expandButton.backgroundColor = .tertiarySystemFill
            expandButton.layer.cornerRadius = Layout.expandSide / 2
            expandButton.accessibilityLabel = "Все реакции"
            expandButton.addTarget(self, action: #selector(handleExpand), for: .touchUpInside)
            contentView.addSubview(expandButton)
        }

        updateAccessibilityElements()
    }

    private func updateAccessibilityElements() {
        let quick = Array(itemViews.prefix(reactions.quick.count))
        if isExpanded || reactions.extra.isEmpty {
            accessibilityElements = isExpanded ? itemViews : quick
        } else {
            accessibilityElements = quick + [expandButton]
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static func canonical(_ emoji: String) -> String {
        String(String.UnicodeScalarView(emoji.unicodeScalars.filter { $0.value != 0xFE0F && $0.value != 0xFE0E }))
    }

    func collapsedSize(maxWidth: CGFloat) -> CGSize {
        let count = CGFloat(reactions.quick.count)
        let expandBlock = reactions.extra.isEmpty ? Layout.sideInset : Layout.itemSpacing + Layout.expandSide + Layout.expandTrailingInset
        let natural = Layout.sideInset + count * Layout.itemSide + max(0, count - 1) * Layout.itemSpacing + expandBlock
        if natural > maxWidth {
            itemSide = floor((maxWidth - Layout.sideInset - expandBlock - max(0, count - 1) * Layout.itemSpacing) / max(1, count))
        } else {
            itemSide = Layout.itemSide
        }
        let width = min(natural, maxWidth)
        return CGSize(width: width, height: itemSide + Layout.verticalInset * 2)
    }

    func expandedSize(maxWidth: CGFloat) -> CGSize {
        let width = bounds.width > 0 ? bounds.width : collapsedSize(maxWidth: maxWidth).width
        let rows = CGFloat((itemViews.count + Layout.columns - 1) / Layout.columns)
        return CGSize(
            width: width,
            height: Layout.verticalInset * 2 + rows * itemSide + max(0, rows - 1) * Layout.itemSpacing
        )
    }

    func setExpanded(_ expanded: Bool) {
        isExpanded = expanded
        setNeedsLayout()
        updateAccessibilityElements()
        UIAccessibility.post(notification: .layoutChanged, argument: itemViews.first)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        backgroundView.frame = bounds
        contentView.frame = backgroundView.contentView.bounds

        let quickCount = reactions.quick.count
        if isExpanded {
            let columns = Layout.columns
            let spacing = (bounds.width - Layout.sideInset * 2 - CGFloat(columns) * itemSide) / CGFloat(columns - 1)
            for (index, item) in itemViews.enumerated() {
                let row = index / columns
                let column = index % columns
                item.frame = CGRect(
                    x: Layout.sideInset + CGFloat(column) * (itemSide + spacing),
                    y: Layout.verticalInset + CGFloat(row) * (itemSide + Layout.itemSpacing),
                    width: itemSide,
                    height: itemSide
                )
                item.alpha = 1
            }
            expandButton.alpha = 0
            expandButton.frame = CGRect(
                x: bounds.width - Layout.expandSide - Layout.expandTrailingInset,
                y: Layout.verticalInset + (itemSide - Layout.expandSide) / 2,
                width: Layout.expandSide,
                height: Layout.expandSide
            )
        } else {
            for (index, item) in itemViews.enumerated() {
                if index < quickCount {
                    item.frame = CGRect(
                        x: Layout.sideInset + CGFloat(index) * (itemSide + Layout.itemSpacing),
                        y: Layout.verticalInset,
                        width: itemSide,
                        height: itemSide
                    )
                    item.alpha = 1
                } else {
                    item.frame = CGRect(
                        x: bounds.width - Layout.expandSide - Layout.expandTrailingInset,
                        y: Layout.verticalInset,
                        width: itemSide,
                        height: itemSide
                    )
                    item.alpha = 0
                }
            }
            expandButton.alpha = 1
            expandButton.frame = CGRect(
                x: bounds.width - Layout.expandSide - Layout.expandTrailingInset,
                y: Layout.verticalInset + (itemSide - Layout.expandSide) / 2,
                width: Layout.expandSide,
                height: Layout.expandSide
            )
        }
    }

    func prepareForAppearance() {
        layoutIfNeeded()
        alpha = 0
        let anchorX = alignsTrailing ? bounds.width / 2 : -bounds.width / 2
        let scale: CGFloat = 0.3
        transform = CGAffineTransform(translationX: anchorX * (1 - scale), y: bounds.height / 2 * (1 - scale))
            .scaledBy(x: scale, y: scale)
        for item in itemViews {
            item.transform = CGAffineTransform(scaleX: 0.2, y: 0.2)
        }
        expandButton.transform = CGAffineTransform(scaleX: 0.2, y: 0.2)
    }

    func animateAppearance() {
        UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0, options: [.allowUserInteraction]) {
            self.alpha = 1
            self.transform = .identity
        }
        let visible = itemViews.prefix(reactions.quick.count)
        for (index, item) in visible.enumerated() {
            UIView.animate(
                withDuration: 0.4,
                delay: 0.04 + Double(index) * 0.02,
                usingSpringWithDamping: 0.62,
                initialSpringVelocity: 0,
                options: [.allowUserInteraction]
            ) {
                item.transform = .identity
            }
        }
        UIView.animate(
            withDuration: 0.4,
            delay: 0.04 + Double(visible.count) * 0.02,
            usingSpringWithDamping: 0.62,
            initialSpringVelocity: 0,
            options: [.allowUserInteraction]
        ) {
            self.expandButton.transform = .identity
            for item in self.itemViews.dropFirst(self.reactions.quick.count) {
                item.transform = .identity
            }
        }
    }

    @objc
    private func handleItem(_ sender: ChatContextReactionItemView) {
        onSelect?(sender)
    }

    @objc
    private func handleExpand() {
        onExpand?()
    }
}

final class ChatContextReactionItemView: UIControl {
    let emoji: String
    private let label = UILabel()
    private let selectionView = UIView()

    init(emoji: String, isChosen: Bool) {
        self.emoji = emoji
        super.init(frame: .zero)

        selectionView.backgroundColor = .tertiarySystemFill
        selectionView.isHidden = !isChosen
        selectionView.isUserInteractionEnabled = false
        addSubview(selectionView)

        label.text = emoji
        label.font = .systemFont(ofSize: 28)
        label.textAlignment = .center
        label.isUserInteractionEnabled = false
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        addSubview(label)

        isAccessibilityElement = true
        accessibilityLabel = emoji
        accessibilityTraits = isChosen ? [.button, .selected] : .button
        accessibilityHint = isChosen ? "Убрать реакцию" : nil
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        selectionView.frame = bounds
        selectionView.layer.cornerRadius = bounds.width / 2
        label.frame = bounds.insetBy(dx: -2, dy: -2)
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            UIView.animate(withDuration: 0.15, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.label.transform = self.isHighlighted ? CGAffineTransform(scaleX: 1.25, y: 1.25) : .identity
            }
        }
    }

    var emojiFont: UIFont { label.font }

    func emojiFrame(in view: UIView) -> CGRect {
        let presented = TimelineRowTransition.presentedFrame(of: label.layer)
        return convert(presented, to: view)
    }

    func setEmojiHidden(_ hidden: Bool) {
        label.alpha = hidden ? 0 : 1
    }
}

final class ChatContextActionsView: UIView {
    fileprivate enum Layout {
        static let rowHeight: CGFloat = 43
        static let verticalInset: CGFloat = 9
        static let iconSide: CGFloat = 22
        static let leadingIconInset: CGFloat = 30
        static let leadingTitleInset: CGFloat = 65
        static let trailingInset: CGFloat = 20
        static let legacyInset: CGFloat = 16
        static let legacyTitleIconSpacing: CGFloat = 12
        static let minimumWidth: CGFloat = 250
        static let cornerRadius: CGFloat = 30
        static let titleFont = UIFont.preferredFont(forTextStyle: .body)

        static var placesIconLeading: Bool {
            if #available(iOS 26.0, *) { return true }
            return false
        }
    }

    var onSelect: ((Int) -> Void)?

    private let actions: [ChatContextMenuAction]
    private let backgroundView = UIVisualEffectView(effect: GlassStyling.surfaceEffect())
    private let contentView = UIView()
    private var rows: [ChatContextActionRowView] = []

    init(actions: [ChatContextMenuAction]) {
        self.actions = actions
        super.init(frame: .zero)

        GlassStyling.applyLegacyShadow(to: self, radius: 20, opacity: 0.18, offsetY: 4)
        if #available(iOS 26.0, *) {
            backgroundView.cornerConfiguration = .corners(radius: .fixed(Layout.cornerRadius))
        } else {
            backgroundView.layer.cornerRadius = Layout.cornerRadius
            backgroundView.layer.cornerCurve = .continuous
            backgroundView.clipsToBounds = true
        }
        addSubview(backgroundView)

        contentView.layer.cornerRadius = Layout.cornerRadius
        contentView.layer.cornerCurve = .continuous
        contentView.clipsToBounds = true
        backgroundView.contentView.addSubview(contentView)

        for (index, action) in actions.enumerated() {
            let row = ChatContextActionRowView(action: action)
            row.tag = index
            row.addTarget(self, action: #selector(handleRow(_:)), for: .touchUpInside)
            contentView.addSubview(row)
            rows.append(row)
        }
        accessibilityElements = rows
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func preferredSize(maxWidth: CGFloat) -> CGSize {
        let longestTitle = actions
            .map { ceil(($0.title as NSString).size(withAttributes: [.font: Layout.titleFont]).width) }
            .max() ?? 0
        let natural = Layout.placesIconLeading
            ? Layout.leadingTitleInset + longestTitle + Layout.trailingInset
            : Layout.legacyInset * 2 + longestTitle + Layout.legacyTitleIconSpacing + Layout.iconSide
        let width = min(maxWidth, max(Layout.minimumWidth, natural))
        return CGSize(width: width, height: CGFloat(actions.count) * Layout.rowHeight + Layout.verticalInset * 2)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        backgroundView.frame = bounds
        contentView.frame = backgroundView.contentView.bounds
        for (index, row) in rows.enumerated() {
            row.frame = CGRect(
                x: 0,
                y: Layout.verticalInset + CGFloat(index) * Layout.rowHeight,
                width: bounds.width,
                height: Layout.rowHeight
            )
        }
    }

    @objc
    private func handleRow(_ sender: ChatContextActionRowView) {
        onSelect?(sender.tag)
    }
}

final class ChatContextActionRowView: UIControl {
    private let highlightView = UIView()
    private let titleLabel = UILabel()
    private let iconView = UIImageView()

    init(action: ChatContextMenuAction) {
        super.init(frame: .zero)

        highlightView.backgroundColor = .tertiarySystemFill
        highlightView.alpha = 0
        highlightView.layer.cornerRadius = 14
        highlightView.layer.cornerCurve = .continuous
        highlightView.isUserInteractionEnabled = false
        addSubview(highlightView)

        let color: UIColor = action.isDestructive ? .systemRed : .label
        titleLabel.text = action.title
        titleLabel.font = .preferredFont(forTextStyle: .body)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = color
        titleLabel.isUserInteractionEnabled = false
        addSubview(titleLabel)

        iconView.image = action.image?.withConfiguration(UIImage.SymbolConfiguration(textStyle: .body))
        iconView.tintColor = color
        iconView.contentMode = .center
        iconView.isUserInteractionEnabled = false
        addSubview(iconView)

        isAccessibilityElement = true
        accessibilityLabel = action.title
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        typealias Layout = ChatContextActionsView.Layout
        highlightView.frame = bounds.insetBy(dx: 8, dy: 1)
        let iconSide = Layout.iconSide
        if Layout.placesIconLeading {
            iconView.frame = CGRect(
                x: Layout.leadingIconInset,
                y: (bounds.height - iconSide) / 2,
                width: iconSide,
                height: iconSide
            )
            titleLabel.frame = CGRect(
                x: Layout.leadingTitleInset,
                y: 0,
                width: max(0, bounds.width - Layout.leadingTitleInset - Layout.trailingInset),
                height: bounds.height
            )
        } else {
            iconView.frame = CGRect(
                x: bounds.width - Layout.legacyInset - iconSide,
                y: (bounds.height - iconSide) / 2,
                width: iconSide,
                height: iconSide
            )
            titleLabel.frame = CGRect(
                x: Layout.legacyInset,
                y: 0,
                width: max(0, iconView.frame.minX - Layout.legacyTitleIconSpacing - Layout.legacyInset),
                height: bounds.height
            )
        }
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            UIView.animate(withDuration: isHighlighted ? 0.05 : 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.highlightView.alpha = self.isHighlighted ? 1 : 0
            }
        }
    }
}
