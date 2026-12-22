import UIKit

enum ChatMessageAvatarLane: Equatable {
    case empty
    case avatar(name: String, avatarURL: String?, colorSeed: String)

    static let side: CGFloat = 37
    static let leadingInset: CGFloat = 7
    static let bubbleShift: CGFloat = leadingInset + side + 3 - ChatLayout.bubbleOuterSpacing
}

final class ChatMessageRowView: TimelineRowView {
    static let kind = "message"

    private static let oppositeSideMinimumInset: CGFloat = 52

    static func maximumBubbleWidth(forAvailableWidth availableWidth: CGFloat) -> CGFloat {
        min(
            ChatLayout.maximumBubbleWidth(for: availableWidth),
            availableWidth - ChatLayout.bubbleOuterSpacing - oppositeSideMinimumInset
        )
    }

    static func maximumBubbleWidth(forAvailableWidth availableWidth: CGFloat, reservesAvatarLane: Bool) -> CGFloat {
        guard reservesAvatarLane else { return maximumBubbleWidth(forAvailableWidth: availableWidth) }
        return maximumBubbleWidth(forAvailableWidth: availableWidth - ChatMessageAvatarLane.bubbleShift)
    }

    private let bubbleView = ChatBubbleView()
    private var bubbleSize: CGSize = .zero
    private var isOutgoing = false
    private(set) var avatarLane: ChatMessageAvatarLane?
    private var senderAvatarView: ChatAvatarView?
    var onAvatarTap: (() -> Void)?
    private var isBubbleLent = false

    var canSwipeToReply = false
    var onSwipeToReply: (() -> Void)?
    var onReplyTap: (() -> Void)? {
        get { bubbleView.onReplyTap }
        set { bubbleView.onReplyTap = newValue }
    }

    var onMediaTap: ((Int) -> Void)? {
        get { bubbleView.onMediaTap }
        set { bubbleView.onMediaTap = newValue }
    }
    var onReactionTap: ((String) -> Void)? {
        get { bubbleView.onReactionTap }
        set { bubbleView.onReactionTap = newValue }
    }
    var mediaImageProvider: ChatMediaImageProviding? {
        get { bubbleView.mediaImageProvider }
        set { bubbleView.mediaImageProvider = newValue }
    }
    var onLongPress: (() -> Void)?
    var onDoubleTap: (() -> Void)?

    private lazy var doubleTapRecognizer: UITapGestureRecognizer = {
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        recognizer.numberOfTapsRequired = 2
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = self
        return recognizer
    }()

    private lazy var longPressRecognizer: UILongPressGestureRecognizer = {
        let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        recognizer.minimumPressDuration = 0.35
        return recognizer
    }()

    private lazy var swipeRecognizer = ChatSwipeToReplyRecognizer(target: self, action: #selector(handleSwipe(_:)))
    private var swipeIndicator: ChatSwipeToReplyIndicatorView?
    private var swipeTranslation: CGFloat = 0
    private var swipeFeedback: UIImpactFeedbackGenerator?
    private var playedSwipeHaptic = false

    private var swipeFingerTrack: TimelineFingerTrack?
    private var swipeFingerOrigin: CGFloat = 0
    private var swipeLink: CADisplayLink?

    private static let swipeReturnAnimationKey = "chat.swipeReturn"

    init() {
        super.init(reuseKind: Self.kind)
        backgroundColor = .clear
        addSubview(bubbleView)

        swipeRecognizer.shouldBegin = { [weak self] in
            guard let self else { return false }
            return canSwipeToReply && !isBubbleLent && !bubbleView.isSelectingText
        }
        addGestureRecognizer(swipeRecognizer)
        addGestureRecognizer(longPressRecognizer)
        addGestureRecognizer(doubleTapRecognizer)
    }

    static func height(for item: ChatBubbleViewModel, maxBubbleWidth: CGFloat) -> CGFloat {
        let bubbleHeight = ChatBubbleView.preferredSize(
            for: item,
            maxBubbleWidth: maxBubbleWidth
        ).height
        return bubbleHeight + ChatLayout.bubbleVerticalSpacing * 2
    }

    func configure(with item: ChatBubbleViewModel, maxBubbleWidth: CGFloat) {
        isOutgoing = item.isOutgoing
        bubbleSize = ChatBubbleView.preferredSize(for: item, maxBubbleWidth: maxBubbleWidth)
        bubbleView.configure(
            with: item,
            maxBubbleWidth: maxBubbleWidth,
            transition: isBubbleLent ? nil : contentTransition
        )
        setNeedsLayout()
    }

    override func advanceContentTransition(at time: CFTimeInterval) -> Bool {
        guard !isBubbleLent else { return false }
        layoutIfNeeded()
        return bubbleView.advanceTransition(at: time)
    }

    func setAvatarLane(_ lane: ChatMessageAvatarLane?) {
        avatarLane = lane
        guard case let .avatar(name, avatarURL, colorSeed)? = lane else {
            senderAvatarView?.isHidden = true
            setNeedsLayout()
            return
        }
        let avatarView = senderAvatarView ?? makeSenderAvatarView()
        avatarView.isHidden = false
        avatarView.configure(name: name, avatarURL: avatarURL, colorSeed: colorSeed)
        avatarView.accessibilityLabel = name
        setNeedsLayout()
    }

    private func makeSenderAvatarView() -> ChatAvatarView {
        let view = ChatAvatarView(initialsFontSize: 15)
        view.isAccessibilityElement = true
        view.accessibilityTraits = .button
        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleAvatarTap)))
        addSubview(view)
        senderAvatarView = view
        return view
    }

    @objc
    private func handleAvatarTap() {
        onAvatarTap?()
    }

    func reactionButton(forKey key: String) -> ChatReactionButtonView? {
        guard !isBubbleLent else { return nil }
        return bubbleView.reactionButton(forKey: key)
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        guard !isBubbleLent else { return }
        bubbleView.frame = bubbleFrameInRow.offsetBy(dx: swipeTranslation, dy: 0)
        swipeIndicator?.center = swipeIndicatorCenter
        if let senderAvatarView, !senderAvatarView.isHidden {
            let bubbleFrame = bubbleFrameInRow
            senderAvatarView.frame = CGRect(
                x: ChatMessageAvatarLane.leadingInset,
                y: bubbleFrame.maxY - ChatMessageAvatarLane.side,
                width: ChatMessageAvatarLane.side,
                height: ChatMessageAvatarLane.side
            )
        }
    }

    var bubbleFrameInRow: CGRect {
        let x = isOutgoing
            ? bounds.width - ChatLayout.bubbleOuterSpacing - bubbleSize.width
            : ChatLayout.bubbleOuterSpacing + (avatarLane != nil ? ChatMessageAvatarLane.bubbleShift : 0)

        return CGRect(
            x: x,
            y: ChatLayout.bubbleVerticalSpacing,
            width: bubbleSize.width,
            height: bubbleSize.height
        )
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(
            width: size.width,
            height: bubbleSize.height + ChatLayout.bubbleVerticalSpacing * 2
        )
    }

    func bubbleFrame(in targetView: UIView) -> CGRect {
        bubbleView.convert(bubbleView.bounds, to: targetView)
    }

    func makeBubbleSnapshot() -> UIView? {
        bubbleView.snapshotView(afterScreenUpdates: false)
    }

    func setBubbleHiddenForContextMenu(_ hidden: Bool) {
        bubbleView.alpha = hidden ? 0 : 1
    }

    var mediaSourceView: ChatBubbleMediaView? {
        bubbleView.mediaSourceView
    }

    func mediaSourceView(at index: Int) -> ChatBubbleMediaView? {
        bubbleView.mediaSourceView(at: index)
    }

    @discardableResult
    func beginTextSelection() -> Bool {
        guard !isBubbleLent else { return false }
        return bubbleView.beginTextSelection()
    }

    func endTextSelection() {
        bubbleView.endTextSelection()
    }

    var isSelectingText: Bool { bubbleView.isSelectingText }

    func setNavigationHighlight(_ highlighted: Bool, animated: Bool) {
        bubbleView.setNavigationHighlight(highlighted, animated: animated)
    }

    @objc
    private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        onLongPress?()
    }

    @objc
    private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        onDoubleTap?()
    }

    private var swipeThreshold: CGFloat { isOutgoing ? 60 : 45 }
    private var swipeIndicatorOffset: CGFloat { isOutgoing ? 10 : -24 }

    private var swipeIndicatorCenter: CGPoint {
        CGPoint(
            x: bounds.width + swipeIndicatorOffset + ChatSwipeToReplyIndicatorView.side / 2 + swipeTranslation,
            y: bubbleFrameInRow.midY
        )
    }

    private static func rubberBandedOffset(_ offset: CGFloat, bandingStart: CGFloat) -> CGFloat {
        guard offset >= bandingStart else { return offset }
        let range: CGFloat = 100
        let coefficient: CGFloat = 0.4
        let banded = offset - bandingStart
        return bandingStart + (1 - 1 / ((banded * coefficient / range) + 1)) * range
    }

    @objc
    private func handleSwipe(_ recognizer: ChatSwipeToReplyRecognizer) {
        switch recognizer.state {
        case .began:
            playedSwipeHaptic = false
            bubbleView.layer.removeAnimation(forKey: Self.swipeReturnAnimationKey)
            setSwipeTranslation(0)
            let feedback = UIImpactFeedbackGenerator(style: .heavy)
            feedback.prepare()
            swipeFeedback = feedback

            swipeFingerOrigin = recognizer.location(in: self).x - recognizer.translation(in: self).x
            let samples = recognizer.drainSamples()
            var track = TimelineFingerTrack(
                time: samples.first?.time ?? CACurrentMediaTime(),
                position: samples.first.map { $0.position - swipeFingerOrigin }
                    ?? recognizer.translation(in: self).x
            )
            for sample in samples.dropFirst() {
                track.append(time: sample.time, position: sample.position - swipeFingerOrigin)
            }
            swipeFingerTrack = track
            startSwipeClock()

        case .changed:
            for sample in recognizer.drainSamples() {
                swipeFingerTrack?.append(time: sample.time, position: sample.position - swipeFingerOrigin)
            }

        case .ended, .cancelled, .failed:
            stopSwipeClock()
            swipeFingerTrack = nil
            swipeFeedback = nil
            let recognized = recognizer.state == .ended
                && recognizer.translation(in: self).x < -swipeThreshold
            returnBubbleFromSwipe()
            if recognized {
                onSwipeToReply?()
            }

        default:
            break
        }
    }

    fileprivate func advanceSwipe(frameStart: CFTimeInterval) {
        guard let swipeFingerTrack, !isBubbleLent else { return }
        let raw = swipeFingerTrack.position(at: frameStart - TimelineFingerTrack.resampleLatency)
        let banded = raw < 0
            ? max(-180, -Self.rubberBandedOffset(abs(raw), bandingStart: swipeThreshold))
            : 0
        guard banded != swipeTranslation || swipeIndicator == nil else { return }

        if swipeIndicator == nil {
            let indicator = ChatSwipeToReplyIndicatorView(frame: .zero)
            insertSubview(indicator, at: 0)
            swipeIndicator = indicator
        }
        setSwipeTranslation(banded)

        let progress = abs(banded) / swipeThreshold
        swipeIndicator?.updateProgress(progress)
        if progress >= 1 - .ulpOfOne, !playedSwipeHaptic {
            playedSwipeHaptic = true
            swipeFeedback?.impactOccurred()
        }
    }

    private func startSwipeClock() {
        guard swipeLink == nil else { return }
        let link = CADisplayLink(
            target: ChatSwipeClockProxy(row: self),
            selector: #selector(ChatSwipeClockProxy.tick(_:))
        )
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        swipeLink = link
    }

    private func stopSwipeClock() {
        swipeLink?.invalidate()
        swipeLink = nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window == nil, swipeLink != nil else { return }
        stopSwipeClock()
    }

    private func setSwipeTranslation(_ translation: CGFloat) {
        swipeTranslation = translation
        guard !isBubbleLent else { return }
        UIView.performWithoutAnimation {
            bubbleView.frame = bubbleFrameInRow.offsetBy(dx: translation, dy: 0)
            swipeIndicator?.center = swipeIndicatorCenter
        }
    }

    private func returnBubbleFromSwipe() {
        let releasedX = bubbleView.layer.presentation()?.position.x ?? bubbleView.layer.position.x
        let indicator = swipeIndicator
        swipeIndicator = nil
        let indicatorReleasedX = indicator.map { $0.layer.presentation()?.position.x ?? $0.layer.position.x }

        setSwipeTranslation(0)

        let restX = bubbleView.layer.position.x
        if abs(releasedX - restX) > 0.5 {
            bubbleView.layer.add(
                makeSwipeReturnSpring(from: releasedX, to: restX),
                forKey: Self.swipeReturnAnimationKey
            )
        }

        guard let indicator, let indicatorReleasedX else { return }
        let indicatorRestX = swipeIndicatorCenter.x
        UIView.performWithoutAnimation {
            indicator.center = CGPoint(x: indicatorRestX, y: swipeIndicatorCenter.y)
        }
        if abs(indicatorReleasedX - indicatorRestX) > 0.5 {
            indicator.layer.add(
                makeSwipeReturnSpring(from: indicatorReleasedX, to: indicatorRestX),
                forKey: Self.swipeReturnAnimationKey
            )
        }
        indicator.dismiss()
    }

    private func makeSwipeReturnSpring(from: CGFloat, to: CGFloat) -> CASpringAnimation {
        let spring = CASpringAnimation(keyPath: "position.x")
        spring.mass = 1
        spring.stiffness = TimelineScrollPhysics.systemSpringStiffness
        spring.damping = 2 * sqrt(TimelineScrollPhysics.systemSpringStiffness)
        spring.initialVelocity = 0
        spring.fromValue = from
        spring.toValue = to
        spring.duration = spring.settlingDuration
        spring.isRemovedOnCompletion = true
        ChatAnimationFrameRate.request(spring, for: self)
        return spring
    }

    func animateAppearance(duration: CFTimeInterval) {
        let timing = CAMediaTimingFunction(controlPoints: 0.33, 0.0, 0.0, 1.0)

        func animation(_ keyPath: String, from: CGFloat, to: CGFloat) -> CABasicAnimation {
            let animation = CABasicAnimation(keyPath: keyPath)
            animation.fromValue = from
            animation.toValue = to
            animation.duration = duration
            animation.timingFunction = timing
            animation.fillMode = .backwards
            return animation
        }

        let group = CAAnimationGroup()
        group.animations = [
            animation("opacity", from: 0.0, to: 1.0),
            animation("transform.scale", from: 0.94, to: 1.0),
            animation("transform.translation.y", from: 6.0, to: 0.0)
        ]
        group.duration = duration
        group.fillMode = .backwards
        group.isRemovedOnCompletion = true
        ChatAnimationFrameRate.request(group, for: bubbleView)

        bubbleView.layer.allowsGroupOpacity = true
        bubbleView.layer.add(group, forKey: "appearance")
        if let senderAvatarView, !senderAvatarView.isHidden {
            senderAvatarView.layer.add(group, forKey: "appearance")
        }
    }

    func lendBubbleForFlight(to overlay: UIView) -> ChatBubbleView {
        isBubbleLent = true
        overlay.addSubview(bubbleView)
        return bubbleView
    }

    func takeBubbleBack() {
        guard isBubbleLent else { return }
        isBubbleLent = false
        bubbleView.layer.transform = CATransform3DIdentity
        bubbleView.setFlightTransforms(
            background: CATransform3DIdentity,
            content: CATransform3DIdentity
        )
        bubbleView.setTransitionPresentation(backgroundAlpha: 1, contentAlpha: 1)
        addSubview(bubbleView)
        setNeedsLayout()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        takeBubbleBack()
        bubbleView.layer.removeAnimation(forKey: Self.swipeReturnAnimationKey)
        stopSwipeClock()
        swipeFingerTrack = nil
        swipeTranslation = 0
        swipeIndicator = nil
        for case let indicator as ChatSwipeToReplyIndicatorView in subviews {
            indicator.removeFromSuperview()
        }
        swipeFeedback = nil
        canSwipeToReply = false
        onSwipeToReply = nil
        onReplyTap = nil
        onLongPress = nil
        onDoubleTap = nil
        onAvatarTap = nil
        setAvatarLane(nil)
        bubbleView.prepareForReuse()
        bubbleView.alpha = 1
        bubbleView.setNavigationHighlight(false, animated: false)
    }

}

extension ChatMessageRowView: UIGestureRecognizerDelegate {
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        let action: Any?
        if gestureRecognizer === longPressRecognizer {
            action = onLongPress
        } else if gestureRecognizer === doubleTapRecognizer {
            action = onDoubleTap
        } else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        guard action != nil, !isBubbleLent, swipeTranslation == 0, !bubbleView.isSelectingText else { return false }
        return bubbleFrameInRow.contains(gestureRecognizer.location(in: self))
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === doubleTapRecognizer, !isBubbleLent else { return true }
        return !bubbleView.claimsTouch(at: touch.location(in: bubbleView))
    }
}

private final class ChatSwipeClockProxy: NSObject {
    private weak var row: ChatMessageRowView?

    init(row: ChatMessageRowView) {
        self.row = row
    }

    @objc
    func tick(_ link: CADisplayLink) {
        guard let row else {
            link.invalidate()
            return
        }
        row.advanceSwipe(frameStart: link.timestamp)
    }
}
