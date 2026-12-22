import UIKit

final class ChatBubbleView: UIView {
    private let backgroundView = ChatBubbleBackgroundView()
    private let contentContainerView = UIView()
    private let replyHeaderView = ChatBubbleReplyHeaderView()
    private let authorLabel = UILabel()
    private let textLabel = UILabel()
    private let footerLabel = UILabel()
    private var attachmentViews: [ChatAttachmentView] = []
    private var mediaViews: [ChatBubbleMediaView] = []
    private var footerBackgroundView: UIView?
    private var reactionButtons: [ChatReactionButtonView] = []
    private var spareReactionButtons: [ChatReactionButtonView] = []
    private var disappearingReactionButtons: [ChatReactionButtonView] = []
    private var pendingTransition: PendingTransition?
    private var partMotions: [ObjectIdentifier: PartMotion] = [:]
    private var partMotionTime: CFTimeInterval = 0

    private var highlightView: ChatBubbleBackgroundView?
    private var isHighlightedByNavigation = false

    private var selectionTextView: ChatBubbleSelectionTextView?

    private var metrics: ChatBubbleMetrics?
    private var isIncoming = true
    private var bubblePosition: ChatBubblePosition = .single

    var onReplyTap: (() -> Void)?
    var onMediaTap: ((Int) -> Void)?
    var onReactionTap: ((String) -> Void)?
    weak var mediaImageProvider: ChatMediaImageProviding?

    override init(frame: CGRect) {
        super.init(frame: frame)

        backgroundColor = .clear

        textLabel.numberOfLines = 0
        textLabel.lineBreakMode = .byWordWrapping
        textLabel.addGestureRecognizer(
            UITapGestureRecognizer(target: self, action: #selector(handleTextTap(_:)))
        )

        footerLabel.font = ChatBubbleLayoutEngine.footerFont
        footerLabel.numberOfLines = 1

        authorLabel.font = ChatBubbleLayoutEngine.authorFont
        authorLabel.numberOfLines = 1
        authorLabel.lineBreakMode = .byTruncatingTail

        replyHeaderView.addTarget(self, action: #selector(handleReplyTap), for: .touchUpInside)

        addSubview(backgroundView)
        addSubview(contentContainerView)
        contentContainerView.addSubview(replyHeaderView)
        contentContainerView.addSubview(authorLabel)
        contentContainerView.addSubview(textLabel)
        contentContainerView.addSubview(footerLabel)
    }

    @objc
    private func handleReplyTap() {
        onReplyTap?()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    static func preferredWidth(for item: ChatBubbleViewModel, maxBubbleWidth: CGFloat) -> CGFloat {
        ChatBubbleLayoutEngine.metrics(for: item, maxBubbleWidth: maxBubbleWidth).size.width
    }

    static func preferredSize(for item: ChatBubbleViewModel, maxBubbleWidth: CGFloat) -> CGSize {
        ChatBubbleLayoutEngine.metrics(for: item, maxBubbleWidth: maxBubbleWidth).size
    }

    func configure(with item: ChatBubbleViewModel, maxBubbleWidth: CGFloat, transition: TimelineRowTransition? = nil) {
        let metrics = ChatBubbleLayoutEngine.metrics(for: item, maxBubbleWidth: maxBubbleWidth)
        let transition = self.metrics != nil && window != nil ? transition : nil
        if let transition {
            if pendingTransition == nil {
                capturePendingTransition(transition)
            }
        } else {
            cancelTransitionAnimations()
        }
        self.metrics = metrics

        let isIncoming = item.isIncoming
        self.isIncoming = isIncoming
        bubblePosition = item.bubblePosition
        let secondaryTextColor = isIncoming ? ChatPalette.incomingSecondaryText : ChatPalette.outgoingSecondaryText

        backgroundView.configure(
            isIncoming: isIncoming,
            bubblePosition: item.bubblePosition,
            fillColor: isIncoming ? ChatPalette.incomingFill : ChatPalette.outgoingFill
        )
        highlightView?.configure(
            isIncoming: isIncoming,
            bubblePosition: item.bubblePosition,
            fillColor: isIncoming ? ChatPalette.incomingHighlightFill : ChatPalette.outgoingHighlightFill
        )

        if let reply = item.reply, let replyMetrics = metrics.reply {
            replyHeaderView.configure(
                reply: reply,
                metrics: replyMetrics,
                accentColor: isIncoming ? ChatPalette.incomingReplyAccent : ChatPalette.outgoingReplyAccent,
                primaryTextColor: isIncoming ? ChatPalette.incomingPrimaryText : ChatPalette.outgoingPrimaryText,
                secondaryTextColor: secondaryTextColor,
                imageProvider: mediaImageProvider
            )
        }
        replyHeaderView.isHidden = item.reply == nil || metrics.reply == nil

        while attachmentViews.count < item.attachments.count {
            let view = ChatAttachmentView()
            attachmentViews.append(view)
            contentContainerView.addSubview(view)
        }
        for (index, view) in attachmentViews.enumerated() {
            view.isHidden = index >= item.attachments.count
            if !view.isHidden {
                view.configure(attachment: item.attachments[index], isIncoming: isIncoming)
            }
        }

        configureMedia(item.media, metrics: metrics)
        configureReactions(item.reactions, isIncoming: isIncoming, animated: transition != nil)

        footerLabel.text = item.timestampText
        footerLabel.textColor = metrics.isFooterOverMedia ? ChatPalette.mediaFooterText : secondaryTextColor
        if metrics.isFooterOverMedia {
            let background = footerBackgroundView ?? makeFooterBackgroundView()
            background.isHidden = false
        } else {
            footerBackgroundView?.isHidden = true
        }

        authorLabel.text = item.authorName
        authorLabel.textColor = item.authorColor
            ?? (isIncoming ? ChatPalette.incomingAuthorText : ChatPalette.outgoingAuthorText)
        authorLabel.isHidden = metrics.authorFrame == nil

        if let selectionTextView, !selectionTextView.attributedText.isEqual(to: item.attributedText) {
            endTextSelection()
        }

        textLabel.attributedText = item.attributedText
        textLabel.isHidden = metrics.textFrame == nil || selectionTextView != nil
        textLabel.isUserInteractionEnabled = metrics.hasLinks

        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        backgroundView.bounds = CGRect(origin: .zero, size: bounds.size)
        backgroundView.center = CGPoint(x: bounds.midX, y: bounds.midY)
        contentContainerView.bounds = CGRect(origin: .zero, size: bounds.size)
        contentContainerView.center = CGPoint(x: bounds.midX, y: bounds.midY)

        if let highlightView {
            highlightView.bounds = CGRect(origin: .zero, size: bounds.size)
            highlightView.center = CGPoint(x: bounds.midX, y: bounds.midY)
        }

        guard let metrics else { return }

        if let replyMetrics = metrics.reply {
            replyHeaderView.frame = replyMetrics.frame
        }
        if let authorFrame = metrics.authorFrame {
            authorLabel.frame = authorFrame
        }
        if let textFrame = metrics.textFrame {
            textLabel.frame = textFrame
            selectionTextView?.frame = textFrame
        }
        for (view, frame) in zip(attachmentViews, metrics.attachmentFrames) {
            view.frame = frame
        }
        for (view, frame) in zip(mediaViews, metrics.mediaItemFrames) {
            view.frame = frame
        }
        for (button, frame) in zip(reactionButtons, metrics.reactionFrames) {
            button.bounds = CGRect(origin: .zero, size: frame.size)
            button.center = CGPoint(x: frame.midX, y: frame.midY)
        }
        if let background = metrics.footerBackgroundFrame, let footerBackgroundView {
            footerBackgroundView.frame = background
            footerBackgroundView.layer.cornerRadius = background.height / 2
        }
        footerLabel.frame = metrics.footerFrame

        if let pending = pendingTransition {
            pendingTransition = nil
            playTransition(pending)
        } else if !partMotions.isEmpty {
            applyPartMotions(at: partMotionTime)
        }
    }

    private struct PartMotion {
        let view: UIView
        var motion: TimelineFrameMotion
        let resizes: Bool

        func frame(at time: CFTimeInterval) -> CGRect {
            let frame = motion.frame(at: time)
            return resizes ? frame : CGRect(origin: frame.origin, size: motion.target.size)
        }
    }

    private struct PartState {
        let frame: CGRect
        let velocity: TimelineFrameMotion.Velocity
    }

    private struct PendingTransition {
        let transition: TimelineRowTransition
        let origin: CGPoint
        var parts: [ObjectIdentifier: PartState]
        var appearing: [ChatReactionButtonView] = []
        var disappearing: [ChatReactionButtonView] = []
        var revived: [(button: ChatReactionButtonView, transform: CATransform3D, opacity: Float)] = []
    }

    private func capturePendingTransition(_ transition: TimelineRowTransition) {
        let time = transition.beginTime
        let views: [UIView] = [backgroundView, footerLabel, replyHeaderView, authorLabel, textLabel]
            + (highlightView.map { [$0] } ?? [])
            + attachmentViews + mediaViews + reactionButtons + disappearingReactionButtons
        var parts: [ObjectIdentifier: PartState] = [:]
        for view in views where !view.isHidden {
            parts[ObjectIdentifier(view)] = currentState(of: view, at: time)
        }
        pendingTransition = PendingTransition(transition: transition, origin: frame.origin, parts: parts)
    }

    private func currentState(of view: UIView, at time: CFTimeInterval) -> PartState {
        if let part = partMotions[ObjectIdentifier(view)] {
            var velocity = part.motion.velocity(at: time)
            if !part.resizes {
                velocity.width = 0
                velocity.height = 0
            }
            return PartState(frame: part.frame(at: time), velocity: velocity)
        }
        return PartState(frame: TimelineRowTransition.presentedFrame(of: view.layer), velocity: .zero)
    }

    private func playTransition(_ pending: PendingTransition) {
        let time = pending.transition.beginTime
        let dx = pending.origin.x - frame.origin.x
        let dy = pending.origin.y - frame.origin.y
        func shifted(_ state: PartState) -> CGRect { state.frame.offsetBy(dx: dx, dy: dy) }

        var motions: [ObjectIdentifier: PartMotion] = [:]
        func move(_ view: UIView, resizes: Bool) {
            let id = ObjectIdentifier(view)
            guard !view.isHidden, let state = pending.parts[id] else { return }
            let target = view.frame
            var from = shifted(state)
            var velocity = state.velocity
            if !resizes {
                from.size = target.size
                velocity.width = 0
                velocity.height = 0
            }
            motions[id] = PartMotion(
                view: view,
                motion: TimelineFrameMotion(from: from, velocity: velocity, to: target, at: time),
                resizes: resizes
            )
        }

        move(backgroundView, resizes: true)
        move(footerLabel, resizes: false)
        if let highlightView {
            move(highlightView, resizes: true)
        }
        for view in [replyHeaderView] + attachmentViews as [UIView] {
            move(view, resizes: true)
        }
        for view in [authorLabel, textLabel] + mediaViews as [UIView] {
            move(view, resizes: false)
        }
        for button in reactionButtons {
            move(button, resizes: true)
        }

        let background = motions[ObjectIdentifier(backgroundView)]
        let bottomTarget = backgroundView.frame.maxY
        let bottomNow = background?.frame(at: time).maxY ?? bottomTarget
        let bottomVelocity = background.map { $0.motion.velocity(at: time) }.map { $0.y + $0.height } ?? 0
        for button in disappearingReactionButtons {
            let id = ObjectIdentifier(button)
            let from = pending.parts[id].map(shifted) ?? button.frame
            motions[id] = PartMotion(
                view: button,
                motion: TimelineFrameMotion(
                    from: from,
                    velocity: .init(y: bottomVelocity),
                    to: from.offsetBy(dx: 0, dy: bottomTarget - bottomNow),
                    at: time
                ),
                resizes: false
            )
        }
        for button in pending.disappearing where disappearingReactionButtons.contains(where: { $0 === button }) {
            animateReactionDisappearance(button, beginTime: time)
        }
        for button in pending.appearing where reactionButtons.contains(where: { $0 === button }) {
            Self.animateReactionAppearance(button, beginTime: time)
        }
        for revived in pending.revived where reactionButtons.contains(where: { $0 === revived.button }) {
            Self.animateReactionRevival(revived.button, from: revived.transform, opacity: revived.opacity, beginTime: time)
        }

        partMotions = motions
        applyPartMotions(at: time)
    }

    func advanceTransition(at time: CFTimeInterval) -> Bool {
        guard !partMotions.isEmpty else { return false }
        applyPartMotions(at: time)
        partMotions = partMotions.filter { !$0.value.motion.isSettled(at: time) }
        return !partMotions.isEmpty
    }

    private func applyPartMotions(at time: CFTimeInterval) {
        partMotionTime = time
        for part in partMotions.values {
            let frame = part.motion.isSettled(at: time) ? part.motion.target : part.frame(at: time)
            part.view.bounds = CGRect(origin: part.view.bounds.origin, size: frame.size)
            part.view.center = CGPoint(x: frame.midX, y: frame.midY)
        }
        for part in partMotions.values where part.resizes {
            part.view.layoutIfNeeded()
        }
    }

    private static func animateReactionAppearance(_ button: ChatReactionButtonView, beginTime: CFTimeInterval) {
        let grow = CABasicAnimation(keyPath: "transform")
        grow.fromValue = NSValue(caTransform3D: collapsedReactionTransform(size: button.bounds.size))
        grow.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        grow.duration = 0.35
        grow.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)

        let opacity = CABasicAnimation(keyPath: "opacity")
        opacity.fromValue = 0
        opacity.toValue = 1
        opacity.duration = 0.25
        opacity.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

        for animation in [grow, opacity] as [CAAnimation] {
            animation.beginTime = button.layer.convertTime(beginTime, from: nil)
            animation.fillMode = .backwards
            button.layer.add(animation, forKey: "appear.\((animation as? CAPropertyAnimation)?.keyPath ?? "")")
        }
    }

    private static func animateReactionRevival(
        _ button: ChatReactionButtonView,
        from transform: CATransform3D,
        opacity: Float,
        beginTime: CFTimeInterval
    ) {
        let isAtRest = CATransform3DIsIdentity(transform) && opacity >= 1
        guard !isAtRest else { return }

        let grow = TimelineScrollPhysics.makeMotionAnimation(keyPath: "transform")
        grow.fromValue = NSValue(caTransform3D: transform)
        grow.toValue = NSValue(caTransform3D: CATransform3DIdentity)

        let fade = TimelineScrollPhysics.makeMotionAnimation(keyPath: "opacity")
        fade.fromValue = opacity
        fade.toValue = 1

        let group = CAAnimationGroup()
        group.animations = [grow, fade]
        group.duration = TimelineScrollPhysics.motionSettlingBound
        group.beginTime = button.layer.convertTime(beginTime, from: nil)
        group.fillMode = .backwards
        button.layer.add(group, forKey: "revive")
    }

    private static func collapsedReactionTransform(size: CGSize) -> CATransform3D {
        let scale: CGFloat = 0.2
        let anchor = ChatReactionButtonView.emojiCenter(inButtonOfSize: size)
        let transform = CATransform3DMakeTranslation(
            (anchor.x - size.width / 2) * (1 - scale),
            (anchor.y - size.height / 2) * (1 - scale),
            0
        )
        return CATransform3DScale(transform, scale, scale, 1)
    }

    private func animateReactionDisappearance(_ button: ChatReactionButtonView, beginTime: CFTimeInterval) {
        let collapse = TimelineScrollPhysics.makeMotionAnimation(keyPath: "transform")
        collapse.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
        collapse.toValue = NSValue(caTransform3D: CATransform3DMakeScale(0.3, 0.3, 1))

        let opacity = CABasicAnimation(keyPath: "opacity")
        opacity.fromValue = 1
        opacity.toValue = 0
        opacity.duration = 0.12
        opacity.timingFunction = CAMediaTimingFunction(name: .easeOut)
        opacity.fillMode = .forwards

        let group = CAAnimationGroup()
        group.animations = [collapse, opacity]
        group.duration = TimelineScrollPhysics.motionSettlingBound
        group.beginTime = button.layer.convertTime(beginTime, from: nil)
        group.fillMode = .both
        group.isRemovedOnCompletion = false
        group.delegate = ChatAnimationCompletion { [weak self, weak button] in
            guard let self, let button,
                  let index = self.disappearingReactionButtons.firstIndex(where: { $0 === button }) else { return }
            self.disappearingReactionButtons.remove(at: index)
            self.parkReactionButton(button)
        }
        button.isUserInteractionEnabled = false
        button.layer.add(group, forKey: "disappear")
    }

    private func configureMedia(_ media: [ChatBubbleMedia], metrics: ChatBubbleMetrics) {
        let count = min(media.count, metrics.mediaCornerRadii.count)
        while mediaViews.count < count {
            mediaViews.append(makeMediaView())
        }
        for (index, view) in mediaViews.enumerated() {
            guard index < count else {
                if !view.isHidden {
                    view.prepareForReuse()
                    view.isHidden = true
                }
                continue
            }
            view.isHidden = false
            view.configure(media: media[index], cornerRadii: metrics.mediaCornerRadii[index], imageProvider: mediaImageProvider)
            view.onTap = { [weak self] in self?.onMediaTap?(index) }
            view.accessibilityLabel = count > 1 ? "Фото \(index + 1) из \(count)" : "Фото"
        }
    }

    private func makeMediaView() -> ChatBubbleMediaView {
        let view = ChatBubbleMediaView()
        contentContainerView.insertSubview(view, at: mediaViews.count)
        return view
    }

    private func makeFooterBackgroundView() -> UIView {
        let view = UIView()
        view.backgroundColor = ChatPalette.mediaFooterFill
        view.isUserInteractionEnabled = false
        contentContainerView.insertSubview(view, belowSubview: footerLabel)
        footerBackgroundView = view
        return view
    }

    private func configureReactions(_ reactions: ChatBubbleReactions?, isIncoming: Bool, animated: Bool) {
        let items = reactions?.items ?? []
        let isInteractive = reactions?.isInteractive ?? false

        guard animated else {
            let disappearing = disappearingReactionButtons
            disappearingReactionButtons.removeAll()
            for button in disappearing {
                parkReactionButton(button)
            }
            while reactionButtons.count > items.count {
                parkReactionButton(reactionButtons.removeLast())
            }
            while reactionButtons.count < items.count {
                reactionButtons.append(dequeueReactionButton())
            }
            for (button, item) in zip(reactionButtons, items) {
                button.prepareForReuse()
                button.imageProvider = mediaImageProvider
                button.configure(reaction: item, isIncoming: isIncoming, isInteractive: isInteractive)
            }
            return
        }

        var existing: [String: ChatReactionButtonView] = [:]
        for button in reactionButtons {
            if let key = button.reaction?.key {
                existing[key] = button
            }
        }
        var next: [ChatReactionButtonView] = []
        next.reserveCapacity(items.count)
        for item in items {
            if let button = existing.removeValue(forKey: item.key) {
                button.imageProvider = mediaImageProvider
                button.configure(reaction: item, isIncoming: isIncoming, isInteractive: isInteractive, animated: true)
                next.append(button)
            } else if let button = reviveDisappearingReactionButton(forKey: item.key) {
                button.imageProvider = mediaImageProvider
                button.configure(reaction: item, isIncoming: isIncoming, isInteractive: isInteractive, animated: true)
                next.append(button)
            } else {
                let button = dequeueReactionButton()
                button.prepareForReuse()
                button.imageProvider = mediaImageProvider
                button.configure(reaction: item, isIncoming: isIncoming, isInteractive: isInteractive)
                pendingTransition?.appearing.append(button)
                next.append(button)
            }
        }
        for button in reactionButtons where existing.values.contains(where: { $0 === button }) {
            disappearingReactionButtons.append(button)
            pendingTransition?.disappearing.append(button)
        }
        reactionButtons = next
    }

    private func reviveDisappearingReactionButton(forKey key: String) -> ChatReactionButtonView? {
        guard pendingTransition != nil,
              let index = disappearingReactionButtons.firstIndex(where: { $0.reaction?.key == key }) else {
            return nil
        }
        let button = disappearingReactionButtons.remove(at: index)
        pendingTransition?.disappearing.removeAll { $0 === button }

        let presented = button.layer.presentation()
        let transform = presented?.transform ?? CATransform3DIdentity
        let opacity = presented?.opacity ?? 1
        for key in ["disappear", "revive", "appear.transform", "appear.opacity"] {
            button.layer.removeAnimation(forKey: key)
        }
        button.isUserInteractionEnabled = true

        let id = ObjectIdentifier(button)
        if let beginTime = pendingTransition?.transition.beginTime, pendingTransition?.parts[id] == nil {
            let state = currentState(of: button, at: beginTime)
            pendingTransition?.parts[id] = state
        }
        pendingTransition?.revived.append((button, transform, opacity))
        return button
    }

    private func dequeueReactionButton() -> ChatReactionButtonView {
        let button = spareReactionButtons.popLast() ?? {
            let button = ChatReactionButtonView()
            button.addTarget(self, action: #selector(handleReactionButton(_:)), for: .touchUpInside)
            return button
        }()
        button.isUserInteractionEnabled = true
        contentContainerView.addSubview(button)
        return button
    }

    private func parkReactionButton(_ button: ChatReactionButtonView) {
        guard !spareReactionButtons.contains(where: { $0 === button }) else { return }
        partMotions[ObjectIdentifier(button)] = nil
        button.layer.removeAllAnimations()
        button.prepareForReuse()
        button.removeFromSuperview()
        spareReactionButtons.append(button)
    }

    func reactionButton(forKey key: String) -> ChatReactionButtonView? {
        reactionButtons.first { $0.reaction?.key == key }
    }

    @objc
    private func handleReactionButton(_ sender: ChatReactionButtonView) {
        guard let key = sender.reaction?.key else { return }
        onReactionTap?(key)
    }

    var mediaSourceView: ChatBubbleMediaView? {
        mediaSourceView(at: 0)
    }

    func mediaSourceView(at index: Int) -> ChatBubbleMediaView? {
        guard mediaViews.indices.contains(index), !mediaViews[index].isHidden else { return nil }
        return mediaViews[index]
    }

    var isSelectingText: Bool { selectionTextView != nil }

    @discardableResult
    func beginTextSelection() -> Bool {
        guard selectionTextView == nil,
              metrics?.textFrame != nil,
              let text = textLabel.attributedText, text.length > 0 else {
            return false
        }

        let textView = ChatBubbleSelectionTextView.make()
        textView.attributedText = text
        textView.tintColor = isIncoming ? .systemBlue : .white
        textView.frame = textLabel.frame
        textView.onInPlaceSelectionEnd = { [weak self] in
            self?.endTextSelection()
        }
        contentContainerView.insertSubview(textView, aboveSubview: textLabel)
        textLabel.isHidden = true
        selectionTextView = textView
        textView.beginInPlaceSelection()
        return true
    }

    func endTextSelection() {
        guard let textView = selectionTextView else { return }
        selectionTextView = nil
        textView.onInPlaceSelectionEnd = nil
        textView.endInPlaceSelection()
        textView.removeFromSuperview()
        textLabel.isHidden = metrics?.textFrame == nil
    }

    func prepareForReuse() {
        endTextSelection()
        for view in mediaViews {
            view.prepareForReuse()
        }
        onMediaTap = nil
        onReactionTap = nil
        cancelTransitionAnimations()
        let disappearing = disappearingReactionButtons
        disappearingReactionButtons.removeAll()
        for button in disappearing {
            parkReactionButton(button)
        }
    }

    private func cancelTransitionAnimations() {
        pendingTransition = nil
        let motions = partMotions
        partMotions.removeAll()
        for part in motions.values {
            let target = part.motion.target
            part.view.bounds = CGRect(origin: part.view.bounds.origin, size: target.size)
            part.view.center = CGPoint(x: target.midX, y: target.midY)
        }
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        metrics?.size ?? .zero
    }

    func claimsTouch(at point: CGPoint) -> Bool {
        let controls: [UIView] = [replyHeaderView] + reactionButtons + mediaViews
        for view in controls where !view.isHidden && view.superview != nil {
            if view.convert(view.bounds, to: self).contains(point) {
                return true
            }
        }
        return textLabel.isUserInteractionEnabled && link(at: convert(point, to: textLabel)) != nil
    }

    @objc
    private func handleTextTap(_ gesture: UITapGestureRecognizer) {
        guard let url = link(at: gesture.location(in: textLabel)) else { return }

        if let link = DeepLink(url: url) {
            if case let .user(username) = link.destination {
                UserProfilePresenter.shared.open(username: username)
            }
            return
        }

        UIApplication.shared.open(url)
    }

    private func link(at point: CGPoint) -> URL? {
        guard let attributedText = textLabel.attributedText,
              attributedText.length > 0,
              let metrics else {
            return nil
        }

        let layoutManager = NSLayoutManager()
        let textStorage = NSTextStorage(attributedString: attributedText)
        let textContainer = NSTextContainer(
            size: CGSize(width: metrics.textLayoutWidth, height: .greatestFiniteMagnitude)
        )
        textContainer.lineFragmentPadding = 0
        textContainer.lineBreakMode = textLabel.lineBreakMode
        textContainer.maximumNumberOfLines = textLabel.numberOfLines
        layoutManager.addTextContainer(textContainer)
        textStorage.addLayoutManager(layoutManager)

        let index = layoutManager.characterIndex(
            for: point,
            in: textContainer,
            fractionOfDistanceBetweenInsertionPoints: nil
        )

        guard index < attributedText.length else { return nil }
        return attributedText.attribute(.chatBubbleLink, at: index, effectiveRange: nil) as? URL
    }

    func setNavigationHighlight(_ highlighted: Bool, animated: Bool) {
        guard highlighted != isHighlightedByNavigation else { return }
        isHighlightedByNavigation = highlighted

        if highlighted {
            let view = highlightView ?? makeHighlightView()
            view.alpha = 0
            UIView.animate(withDuration: animated ? 0.2 : 0, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                view.alpha = 1
            }
            return
        }

        guard let view = highlightView else { return }
        UIView.animate(withDuration: animated ? 0.3 : 0, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            view.alpha = 0
        }
    }

    private func makeHighlightView() -> ChatBubbleBackgroundView {
        let view = ChatBubbleBackgroundView()
        view.isUserInteractionEnabled = false
        view.configure(
            isIncoming: isIncoming,
            bubblePosition: bubblePosition,
            fillColor: isIncoming ? ChatPalette.incomingHighlightFill : ChatPalette.outgoingHighlightFill
        )
        insertSubview(view, aboveSubview: backgroundView)
        highlightView = view
        setNeedsLayout()
        return view
    }

    func setFlightTransforms(background: CATransform3D, content: CATransform3D) {
        backgroundView.layer.transform = background
        contentContainerView.layer.transform = content
    }

    func setTransitionPresentation(backgroundAlpha: CGFloat, contentAlpha: CGFloat) {
        backgroundView.alpha = backgroundAlpha
        contentContainerView.alpha = contentAlpha
    }
}

private final class ChatBubbleSelectionTextView: InPlaceSelectableTextView, UITextViewDelegate {
    static func make() -> ChatBubbleSelectionTextView {
        let textView = ChatBubbleSelectionTextView(usingTextLayoutManager: false)
        textView.delegate = textView
        textView.isEditable = false
        textView.isSelectable = true
        textView.isScrollEnabled = false
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.dataDetectorTypes = []
        return textView
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        inPlaceSelectionDidChange()
    }
}
