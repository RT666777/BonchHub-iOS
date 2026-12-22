import os
import UIKit

protocol ChatKeyboardTimeline: AnyObject {
    var isUserDrivingScroll: Bool { get }
    var keyboardDragDismissEnabled: Bool { get set }
    func keyboardDismissedByTimelineGesture(keyboardTravel: CFTimeInterval)
    func setKeyboardFrameStep(_ step: ((_ frameStart: CFTimeInterval) -> Void)?)
}

extension TimelineListView: ChatKeyboardTimeline {}

final class ChatKeyboardChoreographer {

    static let keyboardGap: CGFloat = 8
    static let collapsedPanelBottomGap: CGFloat = 0
    static let timelineToPanelGap: CGFloat = 8
    static let collapsedPanelHorizontalInset: CGFloat = 18

    private static let shortestVisibleKeyboardDuration: Double = 0.15
    static let draggedKeyboardTravelDuration: Double = 0.082
    private static let shortestVisiblePanelSettle: Double = 0.12

    private static let panelTravelKeyPrefix = "chat.panelTravel."
    private var panelTravelCounter = 0

    struct Panel {
        let container: UIView
        let leading: NSLayoutConstraint
        let trailing: NSLayoutConstraint
        let bottomToKeyboard: NSLayoutConstraint
        let bottomToSafeArea: NSLayoutConstraint

        init(
            container: UIView,
            leading: NSLayoutConstraint,
            trailing: NSLayoutConstraint,
            bottomToKeyboard: NSLayoutConstraint,
            bottomToSafeArea: NSLayoutConstraint
        ) {
            self.container = container
            self.leading = leading
            self.trailing = trailing
            self.bottomToKeyboard = bottomToKeyboard
            self.bottomToSafeArea = bottomToSafeArea
        }
    }

    enum EdgeTransition {
        case tracked
        case immediate
        case animated(ChatKeyboardMotion)
    }

    private enum KeyboardLayoutTransition {
        case immediate
        case animated(duration: Double, curve: UInt, scaledByTravel: Bool)
    }

    private unowned let hostView: UIView
    private let panel: Panel
    private weak var timeline: (any ChatKeyboardTimeline)?

    private let onPresenceChanged: (CGFloat) -> Void
    private let onPanelEdgeMoved: (EdgeTransition) -> Void

    private let keyboardWindowHost = ChatKeyboardWindowHost()
    private var keyboardDragRecognizer: ChatKeyboardDragRecognizer?
    private var keyboardDragOrigin: CGPoint?
    private var keyboardDragOffset: CGFloat = 0
    private var keyboardFingerTrack: TimelineFingerTrack?
    private var keyboardDragHeight: CGFloat = 0
    private var keyboardDragBarrier: CGFloat = 0
    private var isFinishingKeyboardDrag = false
    private var isReturningKeyboardFromDrag = false
    private var keyboardFinishToken = 0
    private var isAwaitingReturningKeyboard = false
    private var didOrderTimelineReturnFromOwnDrag = false

    private var keyboardTimingObservers: [NSObjectProtocol] = []
    private var composerEdgeFollower: ComposerEdgeFollower?

    private var heldTimelineBottomInset: CGFloat?

    private(set) var isKeyboardVisible = false
    private var lastPresentedKeyboardTop: CGFloat?
    private var appliedKeyboardVisible: Bool?
    private var isSettlingPanel = false
    private var panelSettleToken = 0
    private var lastRealKeyboardDuration: Double = 0.3832

    init(
        hostView: UIView,
        panel: Panel,
        timeline: any ChatKeyboardTimeline,
        onPresenceChanged: @escaping (CGFloat) -> Void,
        onPanelEdgeMoved: @escaping (EdgeTransition) -> Void
    ) {
        self.hostView = hostView
        self.panel = panel
        self.timeline = timeline
        self.onPresenceChanged = onPresenceChanged
        self.onPanelEdgeMoved = onPanelEdgeMoved

        composerEdgeFollower = ComposerEdgeFollower(
            panel: panel.container,
            travelAnimationKeyPrefix: Self.panelTravelKeyPrefix
        ) { [weak self] in
            self?.onPanelEdgeMoved(.tracked)
        }
    }

    deinit {
        for observer in keyboardTimingObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    var keyboardHandle: UIView {
        keyboardWindowHost.handle
    }

    func start() {
        timeline?.keyboardDragDismissEnabled = true
        installKeyboardDrag()
        observeKeyboardTiming()
        applyComposerKeyboardStyle(transition: .immediate)
    }

    func settleImmediately() {
        applyComposerKeyboardStyle(transition: .immediate)
    }

    func panelWillMove() {
        composerEdgeFollower?.panelWillMove()
    }

    var timelineBottomInset: CGFloat {
        if let heldTimelineBottomInset {
            return heldTimelineBottomInset
        }
        guard panel.container.bounds.height > 0.0,
              let panelTop = composerEdgeFollower?.topEdge,
              panelTop > 0.0 else {
            return ChatLayout.bottomContentInset
        }

        let obstruction = hostView.bounds.maxY - panelTop - hostView.safeAreaInsets.bottom
        return max(
            ChatLayout.bottomContentInset,
            obstruction + Self.timelineToPanelGap
        )
    }

    private func observeKeyboardTiming() {
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            UIResponder.keyboardWillShowNotification,
            UIResponder.keyboardWillChangeFrameNotification,
            UIResponder.keyboardWillHideNotification
        ]
        for name in names {
            let observer = center.addObserver(forName: name, object: nil, queue: nil) { [weak self] notification in
                guard let self else { return }
                self.updateKeyboardVisibility(from: notification, name: name)
                self.applyComposerKeyboardStyle(transition: self.keyboardTransition(from: notification))
                self.composerEdgeFollower?.panelWillMove()
            }
            keyboardTimingObservers.append(observer)
        }
    }

    private func updateKeyboardVisibility(from notification: Notification, name: Notification.Name) {
        let wasVisible = isKeyboardVisible

        switch name {
        case UIResponder.keyboardWillHideNotification:
            isKeyboardVisible = false

        case UIResponder.keyboardWillShowNotification:
            isKeyboardVisible = true
            rememberPresentedKeyboardTop(from: notification)

        default:
            guard let keyboardTop = keyboardTopInView(from: notification) else { return }
            isKeyboardVisible = keyboardTop < hostView.bounds.maxY - 0.5
            if isKeyboardVisible {
                rememberPresentedKeyboardTop(from: notification)
            }
        }

        if wasVisible, !isKeyboardVisible {
            if didOrderTimelineReturnFromOwnDrag {
                didOrderTimelineReturnFromOwnDrag = false
            } else if isKeyboardPushedDown {
                timeline?.keyboardDismissedByTimelineGesture(
                    keyboardTravel: Self.draggedKeyboardTravelDuration
                )
            }
        }
    }

    private func installKeyboardDrag() {
        guard keyboardDragRecognizer == nil else { return }

        let recognizer = ChatKeyboardDragRecognizer(target: nil, action: nil)
        recognizer.onBegan = { [weak self] point, time in
            self?.keyboardDragBegan(at: point, time: time)
        }
        recognizer.onMoved = { [weak self] point, time in
            self?.keyboardTouchMoved(to: point, time: time)
        }
        recognizer.onEnded = { [weak self] point, velocity in
            self?.keyboardDragEnded(at: point, velocity: velocity)
        }
        hostView.addGestureRecognizer(recognizer)
        keyboardDragRecognizer = recognizer
    }

    private func keyboardDragBegan(at point: CGPoint, time: CFTimeInterval) {
        keyboardDragOrigin = nil
        isAwaitingReturningKeyboard = false
        defer { syncKeyboardFingerTrack(at: point, time: time) }

        if isFinishingKeyboardDrag {
            timeline?.keyboardDragDismissEnabled = false
            guard isReturningKeyboardFromDrag, keyboardWindowHost.isAvailable else { return }
            keyboardDragOrigin = point
            isAwaitingReturningKeyboard = true
            return
        }

        let canDrive = isKeyboardVisible && keyboardWindowHost.isAvailable
        timeline?.keyboardDragDismissEnabled = !canDrive
        guard canDrive else { return }
        let height = keyboardWindowHost.keyboardHeight
        let barrier = panel.container.frame.minY
        guard height > 1, point.y < barrier else { return }

        keyboardDragOrigin = point
        keyboardDragHeight = height
        keyboardDragBarrier = barrier
    }

    private func syncKeyboardFingerTrack(at point: CGPoint, time: CFTimeInterval) {
        guard keyboardDragOrigin != nil else {
            stopKeyboardFingerTrack()
            return
        }
        keyboardFingerTrack = TimelineFingerTrack(time: time, position: point.y)
        timeline?.setKeyboardFrameStep { [weak self] frameStart in
            self?.keyboardFrameStep(frameStart: frameStart)
        }
    }

    private func stopKeyboardFingerTrack() {
        guard keyboardFingerTrack != nil else { return }
        keyboardFingerTrack = nil
        timeline?.setKeyboardFrameStep(nil)
    }

    private func keyboardTouchMoved(to point: CGPoint, time: CFTimeInterval) {
        guard keyboardDragOrigin != nil else { return }
        keyboardFingerTrack?.append(time: time, position: point.y)
    }

    private func keyboardFrameStep(frameStart: CFTimeInterval) {
        guard let origin = keyboardDragOrigin, let track = keyboardFingerTrack else {
            stopKeyboardFingerTrack()
            return
        }
        let y = track.position(at: frameStart - TimelineFingerTrack.resampleLatency)
        keyboardDragMoved(to: CGPoint(x: origin.x, y: y))
        if keyboardDragOrigin == nil {
            stopKeyboardFingerTrack()
        }
    }

    private func keyboardDragMoved(to point: CGPoint) {
        guard let origin = keyboardDragOrigin else { return }
        if isAwaitingReturningKeyboard {
            catchReturningKeyboard(at: point, origin: origin)
            return
        }
        let travelled = point.y - origin.y
        guard travelled * travelled >= 9 || keyboardDragOffset > 0 else { return }

        let offset = min(keyboardDragHeight, max(0, point.y - keyboardDragBarrier))
        guard abs(offset - keyboardDragOffset) > 0.01 else { return }
        applyKeyboardDragOffset(offset)
    }

    private func catchReturningKeyboard(at point: CGPoint, origin: CGPoint) {
        let height = keyboardWindowHost.keyboardHeight
        guard isKeyboardVisible, height > 1 else {
            isAwaitingReturningKeyboard = false
            keyboardDragOrigin = nil
            return
        }
        let dockedTop = panel.container.frame.minY - panel.container.transform.ty

        if isFinishingKeyboardDrag {
            let drawnOffset = keyboardWindowHost.presentedInteractiveOffset
            let drawnTop = dockedTop + min(drawnOffset, fullPanelTravel ?? height)
            guard point.y >= drawnTop else { return }
            keyboardFinishToken += 1
            isFinishingKeyboardDrag = false
            isReturningKeyboardFromDrag = false
        } else if origin.y >= dockedTop {
            isAwaitingReturningKeyboard = false
            keyboardDragOrigin = nil
            return
        }

        isAwaitingReturningKeyboard = false
        keyboardDragHeight = height
        keyboardDragBarrier = dockedTop
        applyKeyboardDragOffset(min(height, max(0, point.y - dockedTop)))
    }

    private func applyKeyboardDragOffset(_ offset: CGFloat) {
        let signpost = ChatSignposts.signposter.beginInterval("keyboardDragOffset")
        defer { ChatSignposts.signposter.endInterval("keyboardDragOffset", signpost) }
        keyboardDragOffset = offset
        keyboardWindowHost.setInteractiveOffset(offset)

        let travel = fullPanelTravel ?? keyboardDragHeight
        let panelOffset = min(offset, travel)
        UIView.performWithoutAnimation {
            removePanelTravelAnimations()
            panel.container.transform = CGAffineTransform(translationX: 0, y: panelOffset)
            let presence = travel > 0.5 ? 1 - panelOffset / travel : 0
            if !isPanelPresenceApplied(presence) {
                applyPanelPresence(presence)
            }
        }
        onPanelEdgeMoved(.immediate)
    }

    private func isPanelPresenceApplied(_ presence: CGFloat) -> Bool {
        let inset = Self.panelHorizontalInset(forPresence: presence)
        return abs(panel.leading.constant - inset) < 0.001
            && abs(panel.trailing.constant + inset) < 0.001
    }

    private static func panelHorizontalInset(forPresence presence: CGFloat) -> CGFloat {
        collapsedPanelHorizontalInset * (1 - max(0.0, min(1.0, presence)))
    }

    private func applyPanelPresence(_ presence: CGFloat) {
        let clamped = max(0.0, min(1.0, presence))
        let inset = Self.panelHorizontalInset(forPresence: clamped)
        panel.leading.constant = inset
        panel.trailing.constant = -inset
        onPresenceChanged(clamped)
        hostView.layoutIfNeeded()
    }

    private func keyboardDragEnded(at point: CGPoint, velocity: CGFloat?) {
        guard let origin = keyboardDragOrigin else { return }
        keyboardDragOrigin = nil
        stopKeyboardFingerTrack()
        if isAwaitingReturningKeyboard {
            isAwaitingReturningKeyboard = false
            return
        }
        let travelled = point.y - origin.y
        let isLatched = travelled * travelled >= 9 || keyboardDragOffset > 0
        let releaseOffset = isLatched
            ? min(keyboardDragHeight, max(0, point.y - keyboardDragBarrier))
            : 0
        guard keyboardDragOffset > 0 || releaseOffset > 0 else { return }

        let reachedBottom = releaseOffset >= keyboardDragHeight - 0.5
        let thrownDown = (velocity ?? 0) > 100
        if reachedBottom || thrownDown {
            finishKeyboardDragDismissal()
        } else if keyboardDragOffset > 0 {
            returnKeyboardFromDrag()
        }
    }

    private func finishKeyboardDragDismissal() {
        isFinishingKeyboardDrag = true
        isReturningKeyboardFromDrag = false
        keyboardFinishToken += 1
        let remaining = keyboardDragHeight - keyboardDragOffset
        let duration = remaining > 0.5 ? lastRealKeyboardDuration : 0

        didOrderTimelineReturnFromOwnDrag = true
        timeline?.keyboardDismissedByTimelineGesture(
            keyboardTravel: lastRealKeyboardDuration
        )

        composerEdgeFollower?.panelWillMove()
        animatePanelOffset(to: fullPanelTravel ?? keyboardDragHeight, duration: duration)
        animatePanelPresence(to: 0, duration: duration)
        keyboardWindowHost.animateInteractiveOffset(
            to: keyboardDragHeight,
            duration: duration
        ) { [weak self] in
            guard let self else { return }
            self.keyboardDragOffset = 0
            self.isFinishingKeyboardDrag = false
            self.restPanelAfterDragDismissal()
            UIView.performWithoutAnimation {
                self.hostView.endEditing(true)
            }
            self.keyboardWindowHost.setInteractiveOffset(0)
        }
    }

    private func restPanelAfterDragDismissal() {
        heldTimelineBottomInset = timelineBottomInset
        UIView.performWithoutAnimation {
            removePanelTravelAnimations()
            panel.container.transform = .identity
            panel.bottomToKeyboard.isActive = false
            panel.bottomToSafeArea.isActive = true
            applyPanelPresence(0)
        }
        heldTimelineBottomInset = nil
        appliedKeyboardVisible = false
        onPanelEdgeMoved(.tracked)
    }

    private func returnKeyboardFromDrag() {
        isFinishingKeyboardDrag = true
        isReturningKeyboardFromDrag = true
        keyboardFinishToken += 1
        let token = keyboardFinishToken
        let duration = lastRealKeyboardDuration

        composerEdgeFollower?.panelWillMove()
        animatePanelOffset(to: 0, duration: duration)
        animatePanelPresence(to: 1, duration: duration)
        keyboardWindowHost.animateInteractiveOffset(to: 0, duration: duration) { [weak self] in
            guard let self, self.keyboardFinishToken == token else { return }
            self.keyboardDragOffset = 0
            self.isFinishingKeyboardDrag = false
            self.isReturningKeyboardFromDrag = false
        }
    }

    private func animatePanelPresence(to presence: CGFloat, duration: Double) {
        guard hostView.window != nil else {
            applyPanelPresence(presence)
            return
        }
        animatePresenceAlongKeyboard(
            presence,
            duration: max(duration, Self.shortestVisiblePanelSettle),
            curve: 7,
            delay: 0,
            completion: nil
        )
    }

    private func animatePresenceAlongKeyboard(
        _ presence: CGFloat,
        duration: Double,
        curve: UInt,
        delay: Double,
        completion: ((Bool) -> Void)?
    ) {
        var options: UIView.AnimationOptions = [
            .beginFromCurrentState,
            .allowUserInteraction,
            .overrideInheritedDuration,
            .overrideInheritedCurve
        ]
        if curve == 7 {
            UIView.animate(
                springDuration: ChatKeyboardSpring.perceptualDuration(settlingIn: duration),
                bounce: 0,
                initialSpringVelocity: 0,
                delay: delay,
                options: options,
                animations: { self.applyPanelPresence(presence) },
                completion: completion
            )
        } else {
            options.insert(UIView.AnimationOptions(rawValue: UInt(curve << 16)))
            UIView.animate(
                withDuration: duration,
                delay: delay,
                options: options,
                animations: { self.applyPanelPresence(presence) },
                completion: completion
            )
        }
    }

    private func animatePanelOffset(to offset: CGFloat, duration: Double) {
        let current = panel.container.transform.ty
        UIView.performWithoutAnimation {
            panel.container.transform = offset == 0
                ? .identity
                : CGAffineTransform(translationX: 0, y: offset)
        }
        carryPanelEdge(travel: current - offset, motion: .spring(duration: duration))
    }

    private func carryPanelEdge(travel: CGFloat, motion: ChatKeyboardMotion) {
        guard abs(travel) > 0.01, motion.duration > 0, hostView.window != nil else {
            onPanelEdgeMoved(.tracked)
            return
        }
        panelTravelCounter += 1
        panel.container.layer.add(
            motion.additiveAnimation(keyPath: "transform.translation.y", from: travel, for: panel.container),
            forKey: Self.panelTravelKeyPrefix + String(panelTravelCounter)
        )
        onPanelEdgeMoved(.animated(motion))
    }

    private func removePanelTravelAnimations() {
        let layer = panel.container.layer
        for key in layer.animationKeys() ?? [] where key.hasPrefix(Self.panelTravelKeyPrefix) {
            layer.removeAnimation(forKey: key)
        }
    }

    private func removeForeignPanelAnimations() {
        let layer = panel.container.layer
        for key in layer.animationKeys() ?? [] where !key.hasPrefix(Self.panelTravelKeyPrefix) {
            layer.removeAnimation(forKey: key)
        }
    }

    private var isKeyboardPushedDown: Bool {
        guard let keyboardTop = lastPresentedKeyboardTop,
              let drawnTop = composerEdgeFollower?.topEdge,
              panel.container.bounds.height > 0 else {
            return false
        }
        let dockedTop = keyboardTop - Self.keyboardGap - panel.container.bounds.height
        return drawnTop > dockedTop + 1
    }

    private func rememberPresentedKeyboardTop(from notification: Notification) {
        guard timeline?.isUserDrivingScroll != true,
              let keyboardTop = keyboardTopInView(from: notification) else {
            return
        }
        lastPresentedKeyboardTop = keyboardTop
    }

    private func keyboardTopInView(from notification: Notification) -> CGFloat? {
        guard let screen = hostView.window?.windowScene?.screen,
              let endFrame = (notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue else {
            return nil
        }
        return hostView.convert(endFrame, from: screen.coordinateSpace).minY
    }

    private func keyboardTransition(from notification: Notification) -> KeyboardLayoutTransition {
        let userInfo = notification.userInfo
        let duration = (userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0.0
        let curve = (userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? NSNumber)?.uintValue ?? 7

        guard duration > Double.ulpOfOne else { return .immediate }

        guard duration >= Self.shortestVisibleKeyboardDuration else {
            return .animated(
                duration: Self.draggedKeyboardTravelDuration,
                curve: curve,
                scaledByTravel: true
            )
        }
        lastRealKeyboardDuration = duration
        return .animated(duration: duration, curve: curve, scaledByTravel: false)
    }

    private func settleDuration(announced: Double, travel: CGFloat) -> Double {
        guard let fullTravel = fullPanelTravel, fullTravel > 1.0 else { return announced }
        return announced * Double(min(1.0, max(0.0, abs(travel) / fullTravel)))
    }

    private var fullPanelTravel: CGFloat? {
        guard let keyboardTop = lastPresentedKeyboardTop else { return nil }
        let restingBottom = hostView.safeAreaLayoutGuide.layoutFrame.maxY - Self.collapsedPanelBottomGap
        let dockedBottom = keyboardTop - Self.keyboardGap
        return restingBottom - dockedBottom
    }

    private func applyComposerKeyboardStyle(transition: KeyboardLayoutTransition) {
        guard keyboardDragOrigin == nil else { return }
        guard !(isFinishingKeyboardDrag && isKeyboardVisible) else { return }

        let isEditing = isKeyboardVisible
        let isLookChanging = appliedKeyboardVisible != isEditing
        switch transition {
        case .immediate:
            break
        case .animated:
            guard isLookChanging || !isSettlingPanel else { return }
        }
        appliedKeyboardVisible = isEditing
        let presence: CGFloat = isEditing ? 1 : 0

        let settle = {
            if isEditing {
                self.panel.bottomToSafeArea.isActive = false
                self.panel.bottomToKeyboard.isActive = true
            } else {
                self.panel.bottomToKeyboard.isActive = false
                self.panel.bottomToSafeArea.isActive = true
            }
            self.hostView.layoutIfNeeded()
        }

        switch transition {
        case .immediate:
            applyPanelImmediately(settle: settle, presence: presence)

        case let .animated(announcedDuration, curve, scaledByTravel):
            guard hostView.window != nil else {
                applyPanelImmediately(settle: settle, presence: presence)
                return
            }

            let previousTop = composerEdgeFollower?.topEdge ?? panel.container.frame.minY

            heldTimelineBottomInset = timelineBottomInset
            UIView.performWithoutAnimation {
                removeForeignPanelAnimations()
                panel.container.transform = .identity
                settle()
            }
            composerEdgeFollower?.adoptModelLayout()
            heldTimelineBottomInset = nil
            let travel = previousTop - panel.container.frame.minY

            guard abs(travel) > 0.5 || isLookChanging else {
                onPanelEdgeMoved(.tracked)
                return
            }

            let duration = scaledByTravel
                ? settleDuration(announced: announcedDuration, travel: travel)
                : announcedDuration
            let lookDuration = isLookChanging
                ? max(duration, Self.shortestVisiblePanelSettle)
                : duration

            let startDelay = scaledByTravel ? 0 : ChatKeyboardMotion.systemKeyboardLatency
            let motion: ChatKeyboardMotion = curve == 7
                ? .spring(duration: duration, startDelay: startDelay)
                : .curve(curve, duration: duration, startDelay: startDelay)
            carryPanelEdge(travel: travel, motion: motion)

            panelSettleToken += 1
            let token = panelSettleToken
            isSettlingPanel = true

            animatePresenceAlongKeyboard(
                presence,
                duration: lookDuration,
                curve: curve,
                delay: startDelay,
                completion: { [weak self] _ in
                    guard let self, self.panelSettleToken == token else { return }
                    self.isSettlingPanel = false
                }
            )
        }
    }

    private func applyPanelImmediately(settle: () -> Void, presence: CGFloat) {
        removePanelTravelAnimations()
        panel.container.transform = .identity
        settle()
        applyPanelPresence(presence)
        onPanelEdgeMoved(.immediate)
    }
}
