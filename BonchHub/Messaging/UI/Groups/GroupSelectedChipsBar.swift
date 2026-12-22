import SwiftUI
import UIKit

struct GroupSelectedChipsBar: View {
    let people: [GroupCandidate]
    let onRemove: (GroupCandidate) -> Void

    var body: some View {
        GroupChipsBarRepresentable(people: people, onRemove: onRemove)
    }
}

private struct GroupChipsBarRepresentable: UIViewRepresentable {
    let people: [GroupCandidate]
    let onRemove: (GroupCandidate) -> Void

    func makeUIView(context: Context) -> GroupChipsBarView {
        let view = GroupChipsBarView()
        view.onRemove = onRemove
        view.apply(people: people)
        return view
    }

    func updateUIView(_ view: GroupChipsBarView, context: Context) {
        view.onRemove = onRemove
        view.isUserInteractionEnabled = context.environment.isEnabled
        view.apply(people: people)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: GroupChipsBarView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? uiView.bounds.width, height: uiView.barHeight)
    }
}

private final class GroupChipsBarView: UIView {
    var onRemove: ((GroupCandidate) -> Void)?

    private let scrollView = ChipsScrollView()
    private var chips: [GroupMemberChip] = []
    private var leavingChips: [GroupMemberChip] = []
    private var people: [GroupCandidate] = []
    private let motion = ChipsMotion()
    private var laidOutWidth: CGFloat?
    private var targetContentWidth: CGFloat = 0

    private enum Metrics {
        static let spacing: CGFloat = 8
        static let chipHeight: CGFloat = 32
        static let topInset: CGFloat = 4
        static let bottomInset: CGFloat = 10
    }

    private let metrics = UIFontMetrics(forTextStyle: .subheadline)

    override init(frame: CGRect) {
        super.init(frame: frame)

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceVertical = false
        scrollView.clipsToBounds = false
        scrollView.delaysContentTouches = false
        addSubview(scrollView)
        clipsToBounds = true

        motion.host = self
        motion.onFrame = { [weak self] in self?.render() }
        motion.onFinish = { [weak self] in self?.finishMotion() }

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: GroupChipsBarView, _) in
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

    private var reveal: CGFloat = 0

    var barHeight: CGFloat {
        (fullHeight * reveal).rounded()
    }

    private var fullHeight: CGFloat {
        chipHeight + Metrics.topInset + Metrics.bottomInset
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: barHeight)
    }

    private var chipHeight: CGFloat {
        min(metrics.scaledValue(for: Metrics.chipHeight, compatibleWith: traitCollection), 44)
    }

    private var horizontalMargin: CGFloat {
        traitCollection.horizontalSizeClass == .regular ? 20 : 16
    }

    func apply(people newPeople: [GroupCandidate]) {
        guard newPeople != people else { return }

        let animated = window != nil && bounds.width > 0
        let oldIds = Set(people.map(\.userId))
        let added = newPeople.contains { !oldIds.contains($0.userId) }
        people = newPeople

        var reused: [String: GroupMemberChip] = [:]
        for chip in chips { reused[chip.person.userId] = chip }

        chips = newPeople.map { person in
            if let chip = reused.removeValue(forKey: person.userId) {
                chip.person = person
                return chip
            }
            let chip = GroupMemberChip(person: person)
            chip.addTarget(self, action: #selector(chipTapped(_:)), for: .touchUpInside)
            scrollView.addSubview(chip)
            return chip
        }
        let removed = reused.values.filter { $0.superview != nil }
        removed.forEach { scrollView.sendSubviewToBack($0) }
        leavingChips += removed

        guard animated else {
            leavingChips.forEach { $0.removeFromSuperview() }
            leavingChips = []
            setReveal(chips.isEmpty ? 0 : 1)
            laidOutWidth = nil
            setNeedsLayout()
            return
        }

        retarget(revealingEnd: added)
        motion.start(animated: !UIAccessibility.isReduceMotionEnabled)
    }

    @objc private func chipTapped(_ chip: GroupMemberChip) {
        let person = chip.person
        HapticManager.shared.selection()
        apply(people: people.filter { $0.userId != person.userId })
        onRemove?(person)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = CGRect(x: 0, y: bounds.height - fullHeight, width: bounds.width, height: fullHeight)
        guard bounds.width > 0, laidOutWidth != bounds.width else { return }
        laidOutWidth = bounds.width

        let wasRunning = motion.isRunning
        retarget(revealingEnd: false)
        motion.start(animated: wasRunning && !UIAccessibility.isReduceMotionEnabled)
    }

    private func retarget(revealingEnd: Bool) {
        let layout = targetLayout()
        var targets: [ObjectIdentifier: GroupChipPose] = [:]
        for (chip, frame) in zip(chips, layout.frames) {
            targets[ObjectIdentifier(chip)] = GroupChipPose(frame: frame, opacity: 1, scale: 1)
        }
        for chip in leavingChips {
            let current = motion.pose(for: chip) ?? GroupChipPose(frame: chip.bounds.offsetBy(
                dx: chip.center.x - chip.bounds.midX,
                dy: chip.center.y - chip.bounds.midY
            ), opacity: 1, scale: 1)
            targets[ObjectIdentifier(chip)] = GroupChipPose(frame: current.frame, opacity: 0, scale: GroupChipPose.hiddenScale)
        }

        let currentOffset = scrollView.contentOffset.x
        let maxOffset = max(layout.contentWidth - bounds.width, 0)
        targetContentWidth = layout.contentWidth
        let visibleWidth = max(layout.contentWidth, currentOffset + bounds.width)
        scrollView.contentSize = CGSize(width: visibleWidth, height: fullHeight)
        let offset = revealingEnd ? maxOffset : min(currentOffset, maxOffset)

        motion.retarget(
            chips: chips + leavingChips,
            poses: targets,
            reveal: chips.isEmpty ? 0 : 1,
            currentReveal: reveal,
            offset: offset,
            currentOffset: currentOffset
        )
    }

    private func targetLayout() -> (frames: [CGRect], contentWidth: CGFloat) {
        let margin = horizontalMargin
        let height = chipHeight
        let maxChipWidth = max(min(bounds.width - margin * 2, 180), 60)
        var x = margin
        var frames: [CGRect] = []
        for chip in chips {
            let width = min(chip.fittingWidth(height: height), maxChipWidth)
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

    private func render() {
        for chip in chips + leavingChips {
            guard let pose = motion.pose(for: chip) else { continue }
            chip.render(pose)
        }
        setReveal(motion.reveal)
        if let offset = motion.offset, !scrollView.isDragging, !scrollView.isDecelerating {
            scrollView.contentOffset.x = offset
        }
    }

    private func setReveal(_ value: CGFloat) {
        let oldHeight = barHeight
        reveal = value
        guard barHeight != oldHeight else { return }
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    private func finishMotion() {
        leavingChips.forEach { $0.removeFromSuperview() }
        leavingChips = []
        scrollView.contentSize = CGSize(width: targetContentWidth, height: fullHeight)
    }
}

private struct GroupChipPose {
    var frame: CGRect
    var opacity: CGFloat
    var scale: CGFloat

    static let hiddenScale: CGFloat = 0.6

    static func interpolate(_ from: GroupChipPose, _ to: GroupChipPose, _ progress: CGFloat) -> GroupChipPose {
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * progress }
        return GroupChipPose(
            frame: CGRect(
                x: mix(from.frame.minX, to.frame.minX),
                y: mix(from.frame.minY, to.frame.minY),
                width: mix(from.frame.width, to.frame.width),
                height: mix(from.frame.height, to.frame.height)
            ),
            opacity: mix(from.opacity, to.opacity),
            scale: mix(from.scale, to.scale)
        )
    }
}

@MainActor
private final class ChipsMotion: NSObject {
    var onFrame: (() -> Void)?
    var onFinish: (() -> Void)?

    weak var host: UIView?

    private let spring = Spring(duration: 0.38, bounce: 0.16)
    private let revealSpring = Spring(duration: 0.38, bounce: 0)
    private var from: [ObjectIdentifier: GroupChipPose] = [:]
    private var to: [ObjectIdentifier: GroupChipPose] = [:]
    private var current: [ObjectIdentifier: GroupChipPose] = [:]
    private var fromReveal: CGFloat = 0
    private var toReveal: CGFloat = 0
    private(set) var reveal: CGFloat = 0
    private var fromOffset: CGFloat?
    private var toOffset: CGFloat?
    private(set) var offset: CGFloat?
    private var startTime: CFTimeInterval = 0
    private var link: CADisplayLink?

    var isRunning: Bool { link != nil }

    func pose(for chip: UIView) -> GroupChipPose? {
        current[ObjectIdentifier(chip)]
    }

    func retarget(
        chips: [UIView],
        poses: [ObjectIdentifier: GroupChipPose],
        reveal target: CGFloat,
        currentReveal: CGFloat,
        offset: CGFloat,
        currentOffset: CGFloat
    ) {
        var start: [ObjectIdentifier: GroupChipPose] = [:]
        var lag: CGFloat = 0
        for chip in chips {
            let id = ObjectIdentifier(chip)
            guard let pose = poses[id] else { continue }
            if let now = current[id] {
                start[id] = now
                lag = now.frame.minX - pose.frame.minX
            } else {
                start[id] = GroupChipPose(
                    frame: pose.frame.offsetBy(dx: lag, dy: 0),
                    opacity: 0,
                    scale: GroupChipPose.hiddenScale
                )
            }
        }
        from = start
        to = poses
        current = current.filter { poses[$0.key] != nil }
        fromReveal = currentReveal
        toReveal = target
        fromOffset = isRunning ? (self.offset ?? currentOffset) : currentOffset
        toOffset = offset
    }

    func start(animated: Bool) {
        guard animated else {
            stop()
            current = to
            reveal = toReveal
            offset = toOffset
            onFrame?()
            offset = nil
            onFinish?()
            return
        }

        current = from
        reveal = fromReveal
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
        let finished = elapsed >= max(spring.settlingDuration, revealSpring.settlingDuration)
        let progress = finished ? 1 : CGFloat(spring.value(target: 1.0, time: elapsed))

        for (id, target) in to {
            let start = from[id] ?? target
            var pose = GroupChipPose.interpolate(start, target, progress)
            let fade = target.opacity < start.opacity ? min(progress * 2.2, 1) : progress
            pose.opacity = min(max(start.opacity + (target.opacity - start.opacity) * fade, 0), 1)
            current[id] = pose
        }
        let revealProgress = finished ? 1 : CGFloat(revealSpring.value(target: 1.0, time: elapsed))
        reveal = min(max(fromReveal + (toReveal - fromReveal) * revealProgress, 0), 1)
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
        fromReveal = toReveal
        fromOffset = toOffset
    }
}

private final class ChipsScrollView: UIScrollView {
    override func touchesShouldCancel(in view: UIView) -> Bool {
        view is UIControl ? true : super.touchesShouldCancel(in: view)
    }
}

private final class GroupMemberChip: UIControl {
    var person: GroupCandidate {
        didSet {
            guard person != oldValue else { return }
            applyPerson()
        }
    }

    private let content = UIView()
    private let avatar = ChatAvatarView(initialsFontSize: 11)
    private let nameLabel = UILabel()
    private let closeIcon = UIImageView()

    private static let avatarInset: CGFloat = 3
    private static let spacing: CGFloat = 6
    private static let trailingPadding: CGFloat = 10

    init(person: GroupCandidate) {
        self.person = person
        super.init(frame: .zero)

        content.isUserInteractionEnabled = false
        content.layer.cornerCurve = .continuous
        addSubview(content)

        content.addSubview(avatar)
        nameLabel.lineBreakMode = .byTruncatingTail
        content.addSubview(nameLabel)
        closeIcon.contentMode = .center
        content.addSubview(closeIcon)

        isAccessibilityElement = true
        accessibilityTraits = .button

        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) { (chip: GroupMemberChip, _) in
            chip.applyColors()
        }

        updateFonts()
        applyPerson()
        applyColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateFonts() {
        nameLabel.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(
            for: .systemFont(ofSize: 15, weight: .semibold),
            maximumPointSize: 20,
            compatibleWith: traitCollection
        )
        closeIcon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(
            pointSize: 10,
            weight: .bold
        )
        setNeedsLayout()
    }

    func fittingWidth(height: CGFloat) -> CGFloat {
        let avatarSide = height - Self.avatarInset * 2
        let width = Self.avatarInset + avatarSide + Self.spacing
            + nameLabel.intrinsicContentSize.width + Self.spacing
            + closeIcon.intrinsicContentSize.width + Self.trailingPadding
        return ceil(width)
    }

    func render(_ pose: GroupChipPose) {
        bounds = CGRect(origin: .zero, size: pose.frame.size)
        center = CGPoint(x: pose.frame.midX, y: pose.frame.midY)
        transform = CGAffineTransform(scaleX: pose.scale, y: pose.scale)
        alpha = pose.opacity
        isUserInteractionEnabled = pose.opacity > 0.5 && pose.scale > 0.8
        layoutIfNeeded()
    }

    private func applyPerson() {
        nameLabel.text = person.shortName
        avatar.configure(name: person.name, avatarURL: person.avatarURL, colorSeed: person.name)
        closeIcon.image = UIImage(systemName: "xmark")
        accessibilityLabel = "Убрать \(person.name)"
        setNeedsLayout()
    }

    private func applyColors() {
        let tint = tintColor.resolvedColor(with: traitCollection)
        let base = UIColor.secondarySystemGroupedBackground.resolvedColor(with: traitCollection)
        let isDark = traitCollection.userInterfaceStyle == .dark
        content.backgroundColor = Self.mix(base, tint, fraction: isDark ? 0.28 : 0.14)
        nameLabel.textColor = tint
        closeIcon.tintColor = tint.withAlphaComponent(0.75)
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        applyColors()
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
                self.content.transform = pressed ? CGAffineTransform(scaleX: 0.92, y: 0.92) : .identity
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        content.bounds = CGRect(origin: .zero, size: bounds.size)
        content.center = CGPoint(x: bounds.midX, y: bounds.midY)
        content.layer.cornerRadius = bounds.height / 2

        let height = bounds.height
        let side = height - Self.avatarInset * 2
        let iconSize = closeIcon.intrinsicContentSize
        let isRTL = effectiveUserInterfaceLayoutDirection == .rightToLeft

        var avatarFrame = CGRect(x: Self.avatarInset, y: Self.avatarInset, width: side, height: side)
        var iconFrame = CGRect(
            x: bounds.width - Self.trailingPadding - iconSize.width,
            y: (height - iconSize.height) / 2,
            width: iconSize.width,
            height: iconSize.height
        )
        let nameX = avatarFrame.maxX + Self.spacing
        let nameHeight = nameLabel.intrinsicContentSize.height
        var nameFrame = CGRect(
            x: nameX,
            y: (height - nameHeight) / 2,
            width: max(iconFrame.minX - Self.spacing - nameX, 0),
            height: nameHeight
        )
        if isRTL {
            func mirrored(_ frame: CGRect) -> CGRect {
                CGRect(x: bounds.width - frame.maxX, y: frame.minY, width: frame.width, height: frame.height)
            }
            avatarFrame = mirrored(avatarFrame)
            iconFrame = mirrored(iconFrame)
            nameFrame = mirrored(nameFrame)
        }
        avatar.frame = avatarFrame
        closeIcon.frame = iconFrame
        nameLabel.frame = nameFrame
    }

    private static func mix(_ a: UIColor, _ b: UIColor, fraction t: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        guard a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1),
              b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2) else { return b }
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1)
    }
}
