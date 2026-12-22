import SwiftUI
import UIKit

struct NotificationFilterBar: View {
    let categories: [NotificationCategory]
    @Binding var selection: NotificationCategory?
    let unreadByCategory: [NotificationCategory: Int]

    var body: some View {
        let items = [NotificationFilterItem.all(unread: unreadByCategory.values.reduce(0, +))]
            + categories.map { NotificationFilterItem.category($0, unread: unreadByCategory[$0] ?? 0) }

        NotificationFilterBarRepresentable(items: items, selection: selection) { category in
            withAnimation(.snappy(duration: 0.22)) { selection = category }
        }
    }
}

struct NotificationFilterItem: Equatable {
    let category: NotificationCategory?
    let title: String
    let icon: String
    let unread: Int

    static func all(unread: Int) -> NotificationFilterItem {
        NotificationFilterItem(category: nil, title: "Все", icon: "bell.fill", unread: unread)
    }

    static func category(_ category: NotificationCategory, unread: Int) -> NotificationFilterItem {
        NotificationFilterItem(category: category, title: category.title, icon: category.icon, unread: unread)
    }

    var tint: UIColor {
        switch category {
        case nil: return .tintColor
        case .schedule: return .systemOrange
        case .study: return .systemPurple
        case .messages: return .systemGreen
        case .app: return .systemPink
        }
    }
}

private struct NotificationFilterBarRepresentable: UIViewRepresentable {
    let items: [NotificationFilterItem]
    let selection: NotificationCategory?
    let onSelect: (NotificationCategory?) -> Void

    func makeUIView(context: Context) -> NotificationFilterBarView {
        let view = NotificationFilterBarView()
        view.onSelect = onSelect
        view.apply(items: items, selection: selection)
        return view
    }

    func updateUIView(_ view: NotificationFilterBarView, context: Context) {
        view.onSelect = onSelect
        view.apply(items: items, selection: selection)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: NotificationFilterBarView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? uiView.bounds.width, height: uiView.barHeight)
    }
}

final class NotificationFilterBarView: UIView {
    var onSelect: ((NotificationCategory?) -> Void)?

    private let scrollView = FilterScrollView()
    private var chips: [NotificationFilterChip] = []
    private var leavingChips: [NotificationFilterChip] = []
    private var items: [NotificationFilterItem] = []
    private var selection: NotificationCategory?
    private let motion = FilterBarMotion()
    private var laidOutWidth: CGFloat?

    private enum Metrics {
        static let spacing: CGFloat = 8
        static let chipHeight: CGFloat = 36
        static let compactWidth: CGFloat = 56
        static let minimumCompactWidth: CGFloat = 44
        static let topInset: CGFloat = 4
        static let bottomInset: CGFloat = 10
        static let maxRowWidth: CGFloat = 520
    }

    private let metrics = UIFontMetrics(forTextStyle: .subheadline)

    override init(frame: CGRect) {
        super.init(frame: frame)

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = false
        scrollView.alwaysBounceVertical = false
        scrollView.clipsToBounds = false
        scrollView.delaysContentTouches = false
        addSubview(scrollView)

        scrollView.addInteraction(UILargeContentViewerInteraction())

        accessibilityContainerType = .semanticGroup
        accessibilityLabel = "Категории"

        motion.host = self
        motion.onFrame = { [weak self] in self?.render() }
        motion.onFinish = { [weak self] in self?.finishMotion() }

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: NotificationFilterBarView, _) in
            view.chips.forEach { $0.updateFonts() }
            view.laidOutWidth = nil
            view.invalidateIntrinsicContentSize()
            view.setNeedsLayout()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var barHeight: CGFloat {
        chipHeight + Metrics.topInset + Metrics.bottomInset
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: barHeight)
    }

    private var chipHeight: CGFloat {
        min(metrics.scaledValue(for: Metrics.chipHeight, compatibleWith: traitCollection), 52)
    }

    private var compactWidth: CGFloat {
        min(metrics.scaledValue(for: Metrics.compactWidth, compatibleWith: traitCollection), 76)
    }

    private var minimumCompactWidth: CGFloat {
        min(metrics.scaledValue(for: Metrics.minimumCompactWidth, compatibleWith: traitCollection), 60)
    }

    private var horizontalMargin: CGFloat {
        traitCollection.horizontalSizeClass == .regular ? 20 : 16
    }

    func apply(items newItems: [NotificationFilterItem], selection newSelection: NotificationCategory?) {
        guard newItems != items || newSelection != selection else { return }

        let animated = window != nil && !chips.isEmpty && bounds.width > 0
        let selectionChanged = newSelection != selection
        items = newItems
        selection = newSelection

        var reused: [NotificationCategory?: NotificationFilterChip] = [:]
        for chip in chips { reused[chip.item.category] = chip }
        for chip in leavingChips where reused[chip.item.category] == nil {
            reused[chip.item.category] = chip
        }

        chips = newItems.map { item in
            if let chip = reused.removeValue(forKey: item.category) {
                chip.item = item
                return chip
            }
            let chip = NotificationFilterChip(item: item)
            chip.addTarget(self, action: #selector(chipTapped(_:)), for: .touchUpInside)
            scrollView.addSubview(chip)
            return chip
        }
        leavingChips = reused.values.filter { $0.superview != nil }

        guard animated else {
            leavingChips.forEach { $0.removeFromSuperview() }
            leavingChips = []
            laidOutWidth = nil
            setNeedsLayout()
            return
        }

        retarget(revealingSelection: selectionChanged)
        motion.start(animated: !UIAccessibility.isReduceMotionEnabled)
    }

    @objc private func chipTapped(_ chip: NotificationFilterChip) {
        let category = chip.item.category
        guard category != selection else {
            retarget(revealingSelection: true)
            motion.start(animated: !UIAccessibility.isReduceMotionEnabled)
            return
        }
        HapticManager.shared.selection()
        apply(items: items, selection: category)
        onSelect?(category)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
        guard bounds.width > 0, laidOutWidth != bounds.width else { return }
        laidOutWidth = bounds.width

        let wasRunning = motion.isRunning
        retarget(revealingSelection: false)
        motion.start(animated: wasRunning && !UIAccessibility.isReduceMotionEnabled)
    }

    private func retarget(revealingSelection: Bool) {
        let layout = targetLayout()
        var targets: [ObjectIdentifier: ChipPose] = [:]
        for (chip, frame) in zip(chips, layout.frames) {
            let isSelected = chip.item.category == selection
            targets[ObjectIdentifier(chip)] = ChipPose(frame: frame, expansion: isSelected ? 1 : 0, opacity: 1)
        }
        for chip in leavingChips {
            let current = motion.pose(for: chip) ?? ChipPose(frame: chip.frame, expansion: 0, opacity: 1)
            targets[ObjectIdentifier(chip)] = ChipPose(frame: current.frame, expansion: current.expansion, opacity: 0)
        }

        scrollView.contentSize = CGSize(width: layout.contentWidth, height: bounds.height)
        let maxOffset = max(layout.contentWidth - bounds.width, 0)
        var offset = min(scrollView.contentOffset.x, maxOffset)
        if revealingSelection, let index = chips.firstIndex(where: { $0.item.category == selection }) {
            offset = revealedOffset(for: layout.frames[index], from: offset, maxOffset: maxOffset)
        }

        motion.retarget(
            chips: chips + leavingChips,
            poses: targets,
            offset: offset,
            currentOffset: scrollView.contentOffset.x
        )
    }

    private func targetLayout() -> (frames: [CGRect], contentWidth: CGFloat) {
        let margin = horizontalMargin
        let height = chipHeight
        let available = min(bounds.width - margin * 2, Metrics.maxRowWidth)
        let others = CGFloat(max(chips.count - 1, 0))
        let selectedChip = chips.first { $0.item.category == selection }
        let selectedMinimum = selectedChip?.expandedWidth ?? 0

        let spacingTotal = others * Metrics.spacing
        let fitting = others > 0 ? (available - selectedMinimum - spacingTotal) / others : 0
        let compact = min(max(fitting, minimumCompactWidth), compactWidth)

        let remainder = available - others * compact - spacingTotal

        var x = margin
        var frames: [CGRect] = []
        for chip in chips {
            let width = chip === selectedChip ? max(selectedMinimum, remainder) : compact
            frames.append(CGRect(x: x, y: Metrics.topInset, width: width, height: height))
            x += width + Metrics.spacing
        }
        let contentWidth = chips.isEmpty ? 0 : x - Metrics.spacing + margin

        if effectiveUserInterfaceLayoutDirection == .rightToLeft {
            let canvasWidth = max(contentWidth, bounds.width)
            frames = frames.map { frame in
                var frame = frame
                frame.origin.x = canvasWidth - frame.maxX
                return frame
            }
        }
        return (frames, contentWidth)
    }

    private func revealedOffset(for frame: CGRect, from offset: CGFloat, maxOffset: CGFloat) -> CGFloat {
        let target = frame.insetBy(dx: -horizontalMargin, dy: 0)
        let width = scrollView.bounds.width
        let result: CGFloat
        if target.minX < offset {
            result = target.minX
        } else if target.maxX > offset + width {
            result = target.maxX - width
        } else {
            result = offset
        }
        return min(max(result, 0), maxOffset)
    }

    private func render() {
        for chip in chips + leavingChips {
            guard let pose = motion.pose(for: chip) else { continue }
            chip.render(pose)
        }
        if let offset = motion.offset, !scrollView.isDragging, !scrollView.isDecelerating {
            scrollView.contentOffset.x = offset
        }
    }

    private func finishMotion() {
        leavingChips.forEach { $0.removeFromSuperview() }
        leavingChips = []
    }
}

struct ChipPose {
    var frame: CGRect
    var expansion: CGFloat
    var opacity: CGFloat

    static func interpolate(_ from: ChipPose, _ to: ChipPose, _ progress: CGFloat) -> ChipPose {
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * progress }
        return ChipPose(
            frame: CGRect(
                x: mix(from.frame.minX, to.frame.minX),
                y: mix(from.frame.minY, to.frame.minY),
                width: mix(from.frame.width, to.frame.width),
                height: mix(from.frame.height, to.frame.height)
            ),
            expansion: mix(from.expansion, to.expansion),
            opacity: mix(from.opacity, to.opacity)
        )
    }
}

@MainActor
private final class FilterBarMotion: NSObject {
    var onFrame: (() -> Void)?
    var onFinish: (() -> Void)?

    weak var host: UIView?

    private let spring = Spring(duration: 0.4, bounce: 0.14)
    private var from: [ObjectIdentifier: ChipPose] = [:]
    private var to: [ObjectIdentifier: ChipPose] = [:]
    private var current: [ObjectIdentifier: ChipPose] = [:]
    private var fromOffset: CGFloat?
    private var toOffset: CGFloat?
    private(set) var offset: CGFloat?
    private var startTime: CFTimeInterval = 0
    private var link: CADisplayLink?

    var isRunning: Bool { link != nil }

    func pose(for chip: UIView) -> ChipPose? {
        current[ObjectIdentifier(chip)]
    }

    func retarget(chips: [UIView], poses: [ObjectIdentifier: ChipPose], offset: CGFloat, currentOffset: CGFloat) {
        var start: [ObjectIdentifier: ChipPose] = [:]
        for chip in chips {
            let id = ObjectIdentifier(chip)
            guard let target = poses[id] else { continue }
            start[id] = current[id] ?? ChipPose(frame: target.frame, expansion: target.expansion, opacity: 0)
        }
        from = start
        to = poses
        fromOffset = isRunning ? (self.offset ?? currentOffset) : currentOffset
        toOffset = offset
    }

    func start(animated: Bool) {
        guard animated else {
            stop()
            current = to
            offset = toOffset
            onFrame?()
            offset = nil
            onFinish?()
            return
        }

        current = from
        offset = fromOffset
        startTime = CACurrentMediaTime()
        if link == nil {
            let link = CADisplayLink(target: self, selector: #selector(tick))
            if let host, let range = ChatAnimationFrameRate.range(for: host) {
                link.preferredFrameRateRange = range
            }
            link.add(to: .main, forMode: .common)
            self.link = link
        }
        onFrame?()
    }

    @objc private func tick(_ link: CADisplayLink) {
        let elapsed = link.targetTimestamp - startTime
        let finished = elapsed >= spring.settlingDuration
        let progress = finished ? 1 : CGFloat(spring.value(target: 1.0, time: elapsed))

        for (id, target) in to {
            let start = from[id] ?? target
            var pose = ChipPose.interpolate(start, target, progress)
            pose.expansion = min(max(pose.expansion, 0), 1)
            pose.opacity = min(max(pose.opacity, 0), 1)
            current[id] = pose
        }
        if let fromOffset, let toOffset {
            offset = fromOffset + (toOffset - fromOffset) * progress
        }
        onFrame?()

        if finished {
            stop()
            offset = nil
            onFinish?()
        }
    }

    private func stop() {
        link?.invalidate()
        link = nil
        from = to
        fromOffset = toOffset
    }
}

private final class FilterScrollView: UIScrollView {
    override func touchesShouldCancel(in view: UIView) -> Bool {
        view is UIControl ? true : super.touchesShouldCancel(in: view)
    }
}

final class NotificationFilterChip: UIControl {
    var item: NotificationFilterItem {
        didSet {
            guard item != oldValue else { return }
            applyItem()
        }
    }

    private let plainIcon = UIImageView()
    private let selectedIcon = UIImageView()
    private let titleLabel = UILabel()
    private let dotRing = UIView()
    private let dot = UIView()

    private var expansion: CGFloat = 0

    private static let iconTitleSpacing: CGFloat = 6
    private static let horizontalPadding: CGFloat = 16
    private static let dotSize: CGFloat = 7
    private static let ringWidth: CGFloat = 2

    private static let restingFill = UIColor.secondarySystemGroupedBackground

    init(item: NotificationFilterItem) {
        self.item = item
        super.init(frame: .zero)

        clipsToBounds = true
        layer.cornerCurve = .continuous

        for icon in [plainIcon, selectedIcon] {
            icon.contentMode = .center
            icon.isUserInteractionEnabled = false
            addSubview(icon)
        }
        plainIcon.tintColor = .secondaryLabel
        selectedIcon.tintColor = .white

        titleLabel.textColor = .white
        titleLabel.isUserInteractionEnabled = false
        addSubview(titleLabel)

        dotRing.isUserInteractionEnabled = false
        dotRing.addSubview(dot)
        addSubview(dotRing)

        isAccessibilityElement = true
        showsLargeContentViewer = true
        scalesLargeContentImage = true

        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) { (chip: NotificationFilterChip, _) in
            chip.applyFill()
        }

        updateFonts()
        applyItem()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateFonts() {
        let base = UIFont.systemFont(ofSize: 15, weight: .semibold)
        titleLabel.font = UIFontMetrics(forTextStyle: .subheadline)
            .scaledFont(for: base, maximumPointSize: 22, compatibleWith: traitCollection)
        let symbol = UIImage.SymbolConfiguration(font: titleLabel.font, scale: .medium)
        plainIcon.preferredSymbolConfiguration = symbol
        selectedIcon.preferredSymbolConfiguration = symbol
        setNeedsLayout()
    }

    var expandedWidth: CGFloat {
        let content = iconSize.width + Self.iconTitleSpacing + titleSize.width
        return ceil(content + Self.horizontalPadding * 2)
    }

    private var iconSize: CGSize { plainIcon.intrinsicContentSize }
    private var titleSize: CGSize { titleLabel.intrinsicContentSize }

    func render(_ pose: ChipPose) {
        bounds = CGRect(origin: .zero, size: pose.frame.size)
        center = CGPoint(x: pose.frame.midX, y: pose.frame.midY)
        alpha = pose.opacity
        isUserInteractionEnabled = pose.opacity > 0.5
        if pose.expansion != expansion {
            expansion = pose.expansion
            applyExpansion()
        }
        layoutIfNeeded()
    }

    private func applyItem() {
        let image = UIImage(systemName: item.icon)
        plainIcon.image = image
        selectedIcon.image = image
        titleLabel.text = item.title
        dot.backgroundColor = item.tint

        largeContentTitle = item.title
        largeContentImage = image
        accessibilityLabel = item.title
        accessibilityValue = item.unread > 0 ? Self.unreadDescription(item.unread) : nil

        applyExpansion()
    }

    private func applyExpansion() {
        let e = expansion
        applyFill()
        plainIcon.alpha = 1 - e
        selectedIcon.alpha = e
        titleLabel.alpha = max(0, (e - 0.35) / 0.65)
        dotRing.alpha = item.unread > 0 ? 1 - e : 0
        accessibilityTraits = e > 0.5 ? [.button, .selected] : .button
        setNeedsLayout()
    }

    private func applyFill() {
        let resting = Self.restingFill.resolvedColor(with: traitCollection)
        let accent = (item.category == nil ? tintColor : item.tint)?.resolvedColor(with: traitCollection) ?? resting
        let fill = resting.mixed(with: accent, fraction: expansion)
        backgroundColor = fill
        dotRing.backgroundColor = fill
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        applyFill()
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            let pressed = isHighlighted
            UIView.animate(
                springDuration: pressed ? 0.2 : 0.35,
                bounce: pressed ? 0 : 0.3,
                initialSpringVelocity: 0,
                delay: 0,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                self.transform = pressed ? CGAffineTransform(scaleX: 0.94, y: 0.94) : .identity
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2

        let icon = iconSize
        let title = titleSize
        let groupWidth = icon.width + Self.iconTitleSpacing + title.width
        let compactX = (bounds.width - icon.width) / 2
        let expandedX = (bounds.width - groupWidth) / 2
        let iconFrame = CGRect(
            x: compactX + (expandedX - compactX) * expansion,
            y: (bounds.height - icon.height) / 2,
            width: icon.width,
            height: icon.height
        )
        plainIcon.frame = iconFrame
        selectedIcon.frame = iconFrame

        titleLabel.frame = CGRect(
            x: iconFrame.maxX + Self.iconTitleSpacing,
            y: (bounds.height - title.height) / 2,
            width: title.width,
            height: title.height
        )

        let ring = Self.dotSize + Self.ringWidth * 2
        dotRing.frame = CGRect(
            x: iconFrame.maxX - ring / 2,
            y: iconFrame.minY - ring / 3,
            width: ring,
            height: ring
        )
        dotRing.layer.cornerRadius = ring / 2
        dot.frame = CGRect(x: Self.ringWidth, y: Self.ringWidth, width: Self.dotSize, height: Self.dotSize)
        dot.layer.cornerRadius = Self.dotSize / 2

        if effectiveUserInterfaceLayoutDirection == .rightToLeft {
            for view in [plainIcon, selectedIcon, titleLabel, dotRing] {
                view.frame.origin.x = bounds.width - view.frame.maxX
            }
        }
    }

    private static func unreadDescription(_ count: Int) -> String {
        let isSingular = count % 10 == 1 && count % 100 != 11
        return "\(count) " + (isSingular ? "непрочитанное" : "непрочитанных")
    }
}

private extension UIColor {
    func mixed(with other: UIColor, fraction: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        guard getRed(&r1, green: &g1, blue: &b1, alpha: &a1),
              other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2) else {
            return fraction < 0.5 ? self : other
        }
        let t = min(max(fraction, 0), 1)
        return UIColor(
            red: r1 + (r2 - r1) * t,
            green: g1 + (g2 - g1) * t,
            blue: b1 + (b2 - b1) * t,
            alpha: a1 + (a2 - a1) * t
        )
    }
}
