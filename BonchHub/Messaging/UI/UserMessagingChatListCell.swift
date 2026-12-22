import UIKit

enum ChatListPalette {
    static let highlight = UIColor.systemGray5
    static let accent = UIColor.systemBlue
    static let inactiveBadge = UIColor { traitCollection in
        traitCollection.userInterfaceStyle == .dark
            ? UIColor(rgb: 0x666666)
            : UIColor(rgb: 0xB6B6BB)
    }
    static let badgeText = UIColor.white
    static let mutedIcon = UIColor { traitCollection in
        traitCollection.userInterfaceStyle == .dark
            ? UIColor(rgb: 0x8D8E93)
            : UIColor(rgb: 0xA7A7AD)
    }
    static let reactionBadge = UIColor(rgb: 0xFF2D55)
    static let failedFill = UIColor { traitCollection in
        traitCollection.userInterfaceStyle == .dark
            ? UIColor(rgb: 0xEB5545)
            : UIColor(rgb: 0xFF3B30)
    }
    static let pending = ChatPalette.listSecondaryText
}

final class UserMessagingChatListCell: UITableViewCell {
    static let reuseIdentifier = "UserMessagingChatListCell"

    private enum Layout {
        static let touchHighlightDelay: TimeInterval = 0.08
        static let highlightFadeDuration: TimeInterval = 0.3
        static let avatarSide: CGFloat = 54
    }

    private let highlightView = UIView()
    private let avatarView = ChatAvatarView()
    private let presenceDotView = PresenceDotView(diameter: 15, ringColor: ChatPalette.chatBackground)
    private let titleLabel = UILabel()
    private let titleEmojiView = UserMessagingStatusEmojiBadgeView()
    private let mutedIconView = UIImageView()
    private let previewLabel = UILabel()
    private let previewThumbnailView = ChatThumbnailImageView()
    private let timestampLabel = UILabel()
    private let statusView = UserMessagingChatListStatusView()
    private let badgeView = UserMessagingChatListBadgeView()
    private let reactionBadgeView = UserMessagingChatListReactionBadgeView()
    private let titleSpacerView = UIView()

    private var configuredChatId: Int?
    private var isTouchHighlighted = false
    private var pendingTouchHighlight: DispatchWorkItem?

    private lazy var dateStack: TimeBaselineStackView = {
        let stack = TimeBaselineStackView(arrangedSubviews: [statusView, timestampLabel])
        stack.baselineView = timestampLabel
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 0
        return stack
    }()

    private lazy var titleStack: UIStackView = {
        let stack = UIStackView(arrangedSubviews: [titleLabel, titleEmojiView, mutedIconView, titleSpacerView, dateStack])
        stack.axis = .horizontal
        stack.alignment = .firstBaseline
        stack.spacing = 4
        stack.setCustomSpacing(8, after: titleSpacerView)
        return stack
    }()

    private lazy var previewStack: UIStackView = {
        let stack = UIStackView(arrangedSubviews: [previewThumbnailView, previewLabel, reactionBadgeView, badgeView])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 8
        stack.setCustomSpacing(5, after: previewThumbnailView)
        stack.setCustomSpacing(6, after: reactionBadgeView)
        return stack
    }()

    private lazy var labelsStack: UIStackView = {
        let stack = UIStackView(arrangedSubviews: [titleStack, previewStack])
        stack.axis = .vertical
        stack.spacing = 4
        return stack
    }()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)

        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none

        highlightView.backgroundColor = ChatListPalette.highlight
        highlightView.alpha = 0
        highlightView.isUserInteractionEnabled = false
        contentView.addSubview(highlightView)

        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.textColor = .label
        titleLabel.numberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

        titleEmojiView.setContentCompressionResistancePriority(.required, for: .horizontal)
        titleEmojiView.setContentHuggingPriority(.required, for: .horizontal)

        mutedIconView.image = UIImage(
            systemName: "speaker.slash.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        )
        mutedIconView.tintColor = ChatListPalette.mutedIcon
        mutedIconView.contentMode = .center
        mutedIconView.isHidden = true
        mutedIconView.setContentCompressionResistancePriority(.required, for: .horizontal)
        mutedIconView.setContentHuggingPriority(.required, for: .horizontal)

        timestampLabel.font = .systemFont(ofSize: 13, weight: .regular)
        timestampLabel.textColor = ChatPalette.listSecondaryText
        timestampLabel.numberOfLines = 1
        timestampLabel.lineBreakMode = .byClipping
        timestampLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        timestampLabel.setContentHuggingPriority(.required, for: .horizontal)

        statusView.setContentCompressionResistancePriority(.required, for: .horizontal)
        statusView.setContentHuggingPriority(.required, for: .horizontal)
        dateStack.setContentCompressionResistancePriority(.required, for: .horizontal)
        dateStack.setContentHuggingPriority(.required, for: .horizontal)

        previewThumbnailView.layer.cornerRadius = 2
        previewThumbnailView.isHidden = true
        previewThumbnailView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            previewThumbnailView.widthAnchor.constraint(equalToConstant: 18),
            previewThumbnailView.heightAnchor.constraint(equalToConstant: 18)
        ])

        previewLabel.font = .systemFont(ofSize: 15, weight: .regular)
        previewLabel.textColor = ChatPalette.listSecondaryText
        previewLabel.numberOfLines = 1
        previewLabel.lineBreakMode = .byTruncatingTail
        previewLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        badgeView.setContentCompressionResistancePriority(.required, for: .horizontal)
        badgeView.setContentHuggingPriority(.required, for: .horizontal)
        reactionBadgeView.setContentCompressionResistancePriority(.required, for: .horizontal)
        reactionBadgeView.setContentHuggingPriority(.required, for: .horizontal)

        titleSpacerView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleSpacerView.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let container = UIStackView(arrangedSubviews: [avatarView, labelsStack])
        container.axis = .horizontal
        container.alignment = .center
        container.spacing = 12

        contentView.addSubview(container)
        contentView.addSubview(presenceDotView)
        container.translatesAutoresizingMaskIntoConstraints = false
        avatarView.translatesAutoresizingMaskIntoConstraints = false
        presenceDotView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            avatarView.widthAnchor.constraint(equalToConstant: Layout.avatarSide),
            avatarView.heightAnchor.constraint(equalToConstant: Layout.avatarSide),
            presenceDotView.trailingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 1),
            presenceDotView.bottomAnchor.constraint(equalTo: avatarView.bottomAnchor, constant: 1),
            container.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            container.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            container.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            container.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        highlightView.frame = contentView.bounds
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        configuredChatId = nil
        avatarView.reset()
        presenceDotView.setUserId(nil)
        titleEmojiView.configure(emojiId: nil)
        applyTouchHighlight(false, animated: false)
    }

    func configure(with item: UserMessagingListItem) {
        let animated = configuredChatId == item.chatId && window != nil
        configuredChatId = item.chatId

        avatarView.configure(
            name: item.title,
            avatarURL: item.avatarURL,
            colorSeed: item.colorSeed,
            placeholder: item.avatarPlaceholder
        )
        presenceDotView.setUserId(item.isGroup ? nil : item.peerUserId)
        titleLabel.text = item.title
        titleEmojiView.configure(emojiId: item.emojiId)
        setArrangedSubview(mutedIconView, hidden: !item.isMuted, in: titleStack)
        timestampLabel.text = item.timestampText
        if let author = item.previewAuthor {
            let font = previewLabel.font ?? .systemFont(ofSize: 15)
            let text = NSMutableAttributedString(
                string: "\(author): ",
                attributes: [.font: font, .foregroundColor: UIColor.label]
            )
            text.append(NSAttributedString(
                string: item.previewText,
                attributes: [.font: font, .foregroundColor: ChatPalette.listSecondaryText]
            ))
            previewLabel.attributedText = text
        } else {
            previewLabel.text = item.previewText
            previewLabel.textColor = ChatPalette.listSecondaryText
        }
        previewThumbnailView.configure(item.previewThumbnail, imageProvider: ImageCacheService.shared)
        setArrangedSubview(previewThumbnailView, hidden: item.previewThumbnail == nil, in: previewStack)
        statusView.setStatus(item.outgoingStatus, animated: animated)
        badgeView.setContent(Self.badgeContent(for: item), isMuted: item.isMuted, animated: animated)
        reactionBadgeView.setVisible(item.hasUnseenReaction, isMuted: item.isMuted, animated: animated)
    }

    private func setArrangedSubview(_ view: UIView, hidden: Bool, in stack: UIStackView) {
        guard view.isHidden != hidden else { return }
        UIView.performWithoutAnimation {
            view.isHidden = hidden
            stack.layoutIfNeeded()
        }
    }

    private static func badgeContent(for item: UserMessagingListItem) -> UserMessagingChatListBadgeView.Content {
        if item.unreadCount > 0 {
            return .count(item.unreadCount)
        }
        return item.isMarkedUnread ? .blank : .none
    }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)

        pendingTouchHighlight?.cancel()
        pendingTouchHighlight = nil

        guard highlighted else {
            applyTouchHighlight(false, animated: true)
            return
        }
        guard !isTouchHighlighted else { return }

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isHighlighted else { return }
            self.pendingTouchHighlight = nil
            self.applyTouchHighlight(true, animated: false)
        }
        pendingTouchHighlight = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Layout.touchHighlightDelay, execute: work)
    }

    func cancelTouchHighlight() {
        pendingTouchHighlight?.cancel()
        pendingTouchHighlight = nil
        applyTouchHighlight(false, animated: false)
    }

    private func applyTouchHighlight(_ highlighted: Bool, animated: Bool) {
        isTouchHighlighted = highlighted
        let targetAlpha: CGFloat = highlighted ? 1 : 0
        let duration = animated && highlightView.alpha != targetAlpha ? Layout.highlightFadeDuration : 0

        highlightView.layer.removeAllAnimations()
        if duration > 0 {
            UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState, .allowUserInteraction]) {
                self.highlightView.alpha = targetAlpha
            }
        } else {
            highlightView.alpha = targetAlpha
        }
        presenceDotView.setRingColor(highlighted ? ChatListPalette.highlight : ChatPalette.chatBackground, duration: duration)
    }

    func transitionSnapshots() -> (normal: UIView, highlighted: UIView)? {
        pendingTouchHighlight?.cancel()
        pendingTouchHighlight = nil

        backgroundColor = ChatPalette.chatBackground
        defer { backgroundColor = .clear }

        applyTouchHighlight(true, animated: false)
        guard let highlighted = snapshotView(afterScreenUpdates: true) else {
            applyTouchHighlight(false, animated: false)
            return nil
        }
        applyTouchHighlight(false, animated: false)
        guard let normal = snapshotView(afterScreenUpdates: true) else { return nil }
        return (normal, highlighted)
    }
}

private final class TimeBaselineStackView: UIStackView {
    weak var baselineView: UIView?

    override var forFirstBaselineLayout: UIView {
        baselineView ?? super.forFirstBaselineLayout
    }

    override var forLastBaselineLayout: UIView {
        baselineView ?? super.forLastBaselineLayout
    }
}

final class UserMessagingChatListReactionBadgeView: UIView {
    private static let diameter: CGFloat = 20

    private let iconView = UIImageView()
    private var isVisible = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
        layer.cornerRadius = Self.diameter / 2
        layer.cornerCurve = .circular
        iconView.image = UIImage(
            systemName: "heart.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        )
        iconView.tintColor = ChatListPalette.badgeText
        iconView.contentMode = .center
        addSubview(iconView)
        isAccessibilityElement = true
        accessibilityLabel = "Новая реакция"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: Self.diameter, height: Self.diameter)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        iconView.frame = bounds.offsetBy(dx: 0, dy: 0.5)
    }

    func setVisible(_ visible: Bool, isMuted: Bool, animated: Bool) {
        backgroundColor = isMuted ? ChatListPalette.inactiveBadge : ChatListPalette.reactionBadge
        guard visible != isVisible else { return }
        isVisible = visible
        layer.removeAnimation(forKey: "badge")

        guard animated else {
            isHidden = !visible
            return
        }

        if visible {
            isHidden = false
            let grow = CAKeyframeAnimation(keyPath: "transform.scale")
            grow.values = [0.0001, 1.2, 1.15, 1.0]
            let peak = NSNumber(value: 0.2 / 0.32)
            grow.keyTimes = [0, peak, peak, 1]
            grow.duration = 0.32
            layer.add(grow, forKey: "badge")
        } else {
            let shrink = CABasicAnimation(keyPath: "transform.scale")
            shrink.fromValue = 1.0
            shrink.toValue = 0.0001
            shrink.duration = 0.12
            shrink.fillMode = .forwards
            shrink.isRemovedOnCompletion = false
            CATransaction.begin()
            CATransaction.setCompletionBlock { [weak self] in
                guard let self, !self.isVisible else { return }
                self.layer.removeAnimation(forKey: "badge")
                self.isHidden = true
            }
            layer.add(shrink, forKey: "badge")
            CATransaction.commit()
        }
    }
}

final class UserMessagingChatListBadgeView: UIView {
    enum Content: Equatable {
        case none
        case blank
        case count(Int)

        var text: String? {
            guard case let .count(value) = self else { return nil }
            return UserMessagingChatListBadgeView.compactText(for: value)
        }
    }

    private enum Layout {
        static let diameter: CGFloat = 20
        static let font = UIFont.monospacedDigitSystemFont(ofSize: 14, weight: .regular)
        static let textRollOffset: CGFloat = 8
        static let textRollDuration: TimeInterval = 0.15
    }

    private let backgroundView = UIView()
    private let label = UILabel()
    private(set) var content: Content = .none
    private var displayedContent: Content = .none

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true

        backgroundView.layer.cornerCurve = .circular
        backgroundView.layer.cornerRadius = Layout.diameter / 2
        addSubview(backgroundView)

        label.font = Layout.font
        label.textColor = ChatListPalette.badgeText
        label.textAlignment = .center
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: Self.width(for: displayedContent), height: Layout.diameter)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        backgroundView.frame = bounds
        label.frame = bounds.offsetBy(dx: 0, dy: 0.5)
    }

    func setContent(_ newContent: Content, isMuted: Bool, animated: Bool) {
        backgroundView.backgroundColor = isMuted ? ChatListPalette.inactiveBadge : ChatListPalette.accent
        guard newContent != content else { return }

        let previous = content
        content = newContent
        layer.removeAnimation(forKey: "badge")

        guard animated else {
            display(newContent)
            return
        }

        switch (previous, newContent) {
        case (_, .none):
            let shrink = CABasicAnimation(keyPath: "transform.scale")
            shrink.fromValue = 1.0
            shrink.toValue = 0.0001
            shrink.duration = 0.12
            shrink.fillMode = .forwards
            shrink.isRemovedOnCompletion = false
            CATransaction.begin()
            CATransaction.setCompletionBlock { [weak self] in
                guard let self, self.content == .none else { return }
                self.layer.removeAnimation(forKey: "badge")
                self.display(.none)
            }
            layer.add(shrink, forKey: "badge")
            CATransaction.commit()
        case (.none, _):
            display(newContent)
            let grow = CAKeyframeAnimation(keyPath: "transform.scale")
            grow.values = [0.0001, 1.2, 1.15, 1.0]
            let peak = NSNumber(value: 0.2 / 0.32)
            grow.keyTimes = [0, peak, peak, 1]
            grow.duration = 0.32
            layer.add(grow, forKey: "badge")
        default:
            let oldText = displayedContent.text
            display(newContent)
            if case let .count(old) = previous, case let .count(new) = newContent, new > old {
                let bounce = CAKeyframeAnimation(keyPath: "transform.scale")
                bounce.values = [1.0, 1.2, 1.0]
                bounce.duration = 0.24
                layer.add(bounce, forKey: "badge")
            }
            rollText(from: oldText)
        }
    }

    private func display(_ content: Content) {
        displayedContent = content
        isHidden = content == .none
        label.text = content.text
        label.alpha = content.text == nil ? 0 : 1
        invalidateIntrinsicContentSize()
    }

    private func rollText(from oldText: String?) {
        guard let oldText, label.text != nil else { return }

        let outgoing = UILabel(frame: label.frame)
        outgoing.font = label.font
        outgoing.textColor = label.textColor
        outgoing.textAlignment = .center
        outgoing.text = oldText
        addSubview(outgoing)

        let incomingOffset = CABasicAnimation(keyPath: "position.y")
        incomingOffset.fromValue = Layout.textRollOffset
        incomingOffset.toValue = 0
        incomingOffset.isAdditive = true
        incomingOffset.duration = Layout.textRollDuration
        incomingOffset.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        label.layer.add(incomingOffset, forKey: "roll")

        let incomingFade = CABasicAnimation(keyPath: "opacity")
        incomingFade.fromValue = 0
        incomingFade.toValue = 1
        incomingFade.duration = Layout.textRollDuration
        label.layer.add(incomingFade, forKey: "rollFade")

        UIView.animate(withDuration: Layout.textRollDuration, delay: 0, options: [.curveEaseInOut]) {
            outgoing.transform = CGAffineTransform(translationX: 0, y: -Layout.textRollOffset)
            outgoing.alpha = 0
        } completion: { _ in
            outgoing.removeFromSuperview()
        }
    }

    private static func width(for content: Content) -> CGFloat {
        switch content {
        case .none:
            return 0
        case .blank:
            return Layout.diameter
        case let .count(value):
            let text = compactText(for: value)
            let measured = String(text.dropLast()) + "8"
            let textWidth = (measured as NSString).size(withAttributes: [.font: Layout.font]).width
            return max(Layout.diameter, ceil(textWidth + Layout.diameter / 2))
        }
    }

    static func compactText(for value: Int) -> String {
        guard value >= 1000 else { return "\(value)" }
        let thousands = Double(value) / 1000
        if thousands < 10, value % 1000 >= 100 {
            return String(format: "%.1fK", floor(thousands * 10) / 10)
        }
        return "\(Int(thousands))K"
    }
}

final class UserMessagingChatListStatusView: UIView {
    private enum Layout {
        static let size = CGSize(width: 24, height: 20)
        static let verticalShift: CGFloat = -2
    }

    private let firstCheck = CAShapeLayer()
    private let secondCheck = CAShapeLayer()
    private let clockFrame = CAShapeLayer()
    private let clockHand = CAShapeLayer()
    private let failedView = UIView()
    private let failedLabel = UILabel()

    private(set) var status: UserMessagingListOutgoingStatus = .none

    override init(frame: CGRect) {
        super.init(frame: CGRect(origin: .zero, size: Layout.size))
        isUserInteractionEnabled = false
        isHidden = true

        for check in [firstCheck, secondCheck] {
            check.fillColor = nil
            check.lineCap = .round
            check.lineJoin = .round
            layer.addSublayer(check)
        }

        for part in [clockFrame, clockHand] {
            part.fillColor = nil
            part.lineCap = .butt
            layer.addSublayer(part)
        }

        failedView.layer.cornerRadius = 7
        failedView.isHidden = true
        failedLabel.text = "!"
        failedLabel.font = .systemFont(ofSize: 12, weight: .medium)
        failedLabel.textColor = .white
        failedLabel.textAlignment = .center
        failedView.addSubview(failedLabel)
        addSubview(failedView)

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: UserMessagingChatListStatusView, _) in
            view.applyColors()
        }
        applyColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize { Layout.size }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = window?.screen.scale ?? traitCollection.displayScale
        let lineWidth = 1 + 1 / max(scale, 1)

        for check in [firstCheck, secondCheck] {
            check.frame = bounds
            check.lineWidth = lineWidth
        }
        applyCheckPaths()

        let clockRect = CGRect(x: floor((bounds.width - 11) / 2), y: floor((bounds.height - 11) / 2), width: 11, height: 11)
        clockFrame.frame = clockRect
        clockFrame.lineWidth = 1
        let face = UIBezierPath(ovalIn: CGRect(x: 0.5, y: 0.5, width: 10, height: 10))
        face.move(to: CGPoint(x: 5.5, y: 3))
        face.addLine(to: CGPoint(x: 5.5, y: 5.5))
        clockFrame.path = face.cgPath
        clockHand.frame = clockRect
        clockHand.lineWidth = 1
        let hand = UIBezierPath()
        hand.move(to: CGPoint(x: 5.5, y: 5.5))
        hand.addLine(to: CGPoint(x: 9.5, y: 5.5))
        clockHand.path = hand.cgPath

        failedView.frame = CGRect(x: floor((bounds.width - 14) / 2) + 1, y: floor((bounds.height - 14) / 2), width: 14, height: 14)
        failedLabel.frame = failedView.bounds.offsetBy(dx: 0, dy: -0.5)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateClockRotation()
    }

    func setStatus(_ newStatus: UserMessagingListOutgoingStatus, animated: Bool) {
        guard newStatus != status else { return }
        let previous = status
        status = newStatus

        isHidden = newStatus == .none
        invalidateIntrinsicContentSize()

        let showsChecks = newStatus == .sent || newStatus == .read
        firstCheck.isHidden = !showsChecks
        secondCheck.isHidden = newStatus != .read
        clockFrame.isHidden = newStatus != .pending
        clockHand.isHidden = newStatus != .pending
        failedView.isHidden = newStatus != .failed

        let previousFrontPath = firstCheck.path
        applyCheckPaths()

        firstCheck.removeAnimation(forKey: "retract")
        secondCheck.removeAnimation(forKey: "draw")
        if animated, previous == .sent, newStatus == .read {
            let draw = CABasicAnimation(keyPath: "strokeEnd")
            draw.fromValue = 0
            draw.toValue = 1
            draw.duration = 0.2
            secondCheck.add(draw, forKey: "draw")

            if let previousFrontPath {
                let retract = CABasicAnimation(keyPath: "path")
                retract.fromValue = previousFrontPath
                retract.toValue = firstCheck.path
                retract.duration = 0.2
                firstCheck.add(retract, forKey: "retract")
            }
        }
        updateClockRotation()
    }

    private func applyColors() {
        let accent = ChatListPalette.accent.resolvedColor(with: traitCollection).cgColor
        firstCheck.strokeColor = accent
        secondCheck.strokeColor = accent
        let pending = ChatListPalette.pending.resolvedColor(with: traitCollection).cgColor
        clockFrame.strokeColor = pending
        clockHand.strokeColor = pending
        failedView.backgroundColor = ChatListPalette.failedFill
    }

    private func updateClockRotation() {
        let shouldRotate = status == .pending && window != nil
        for (part, duration) in [(clockFrame, 6.0), (clockHand, 1.0)] {
            if shouldRotate {
                guard part.animation(forKey: "rotation") == nil else { continue }
                let rotation = CABasicAnimation(keyPath: "transform.rotation.z")
                rotation.fromValue = 0
                rotation.toValue = Double.pi * 2
                rotation.duration = duration
                rotation.repeatCount = .infinity
                part.add(rotation, forKey: "rotation")
            } else {
                part.removeAnimation(forKey: "rotation")
            }
        }
    }

    private func applyCheckPaths() {
        firstCheck.path = Self.checkPath(startX: 9, keepsTail: status != .read)
        secondCheck.path = Self.checkPath(startX: 5, keepsTail: true)
    }

    private static func checkPath(startX: CGFloat, keepsTail: Bool) -> CGPath {
        let start = CGPoint(x: startX, y: 13 + Layout.verticalShift)
        let corner = CGPoint(x: start.x + 3.5, y: start.y + 3.5)
        let end = CGPoint(x: corner.x + 7.5, y: corner.y - 8)
        let tail = keepsTail ? start : corner
        let path = UIBezierPath()
        path.move(to: tail)
        path.addLine(to: corner)
        path.addLine(to: end)
        return path.cgPath
    }
}
