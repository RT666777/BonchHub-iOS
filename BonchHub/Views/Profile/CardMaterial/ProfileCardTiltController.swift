import Metal
import SwiftUI
import UIKit

@MainActor
final class ProfileCardTiltController: NSObject {
    let tiltView = UIView()
    private let liftShadowView = UIView()
    private let edgeView: ProfileCardEdgeView? = ProfileCardEdgeView.isAvailable ? ProfileCardEdgeView() : nil
    private let finishView: ProfileCardFinishView? = ProfileCardFinishView.isAvailable ? ProfileCardFinishView() : nil
    private var isActive = false
    private var observers: [any NSObjectProtocol] = []

    private weak var mountView: UIView?
    private var motion = ProfileCardTilt.Motion()
    private var touch: Touch = .none
    private(set) var strength: CGFloat = 1

    private var displayLink: CADisplayLink?
    private var lastTick: CFTimeInterval = 0

    private let touchRecognizer = TouchRecognizer()
    private let turnRecognizer = TurnIntentRecognizer()
    private var pausedPans: [UIPanGestureRecognizer] = []

    var pose: ProfileCardTilt.Pose { motion.pose.scaled(by: strength) }

    private enum Touch {
        case none
        case pressed(current: CGPoint)
    }

    init(mountView: UIView, content: UIView, interactive: Bool) {
        self.mountView = mountView
        super.init()

        liftShadowView.isUserInteractionEnabled = false
        liftShadowView.frame = mountView.bounds
        liftShadowView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        liftShadowView.layer.shadowColor = UIColor.black.cgColor
        liftShadowView.layer.shadowRadius = ProfileCardTilt.pressShadowRadius
        liftShadowView.layer.shadowOpacity = 0
        liftShadowView.isHidden = true
        liftShadowView.layer.zPosition = -500
        mountView.addSubview(liftShadowView)
        if let edgeView {
            edgeView.layer.zPosition = -400
            mountView.addSubview(edgeView)
            edgeView.registerForTraitChanges(
                [UITraitUserInterfaceStyle.self, UITraitDisplayScale.self]
            ) { [weak self] (view: ProfileCardEdgeView, _: UITraitCollection) in
                view.invalidate()
                self?.drawMetalNow()
            }
        }

        tiltView.frame = mountView.bounds
        tiltView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        mountView.addSubview(tiltView)
        content.frame = tiltView.bounds
        content.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        tiltView.addSubview(content)
        if let finishView {
            tiltView.addSubview(finishView)
            finishView.onNeedsRender = { [weak self] in self?.setNeedsMetal() }
            finishView.registerForTraitChanges(
                [UITraitUserInterfaceStyle.self, UITraitDisplayScale.self]
            ) { [weak self] (view: ProfileCardFinishView, _: UITraitCollection) in
                view.invalidate()
                self?.drawMetalNow()
                self?.onTraitsChange()
            }
        }
        observeSystemState()

        guard interactive else { return }
        touchRecognizer.addTarget(self, action: #selector(handleTouch))
        touchRecognizer.delegate = self
        mountView.addGestureRecognizer(touchRecognizer)
        turnRecognizer.delegate = self
        mountView.addGestureRecognizer(turnRecognizer)
    }

    deinit {
        displayLink?.invalidate()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    func setStrength(_ value: CGFloat) {
        let value = min(1, max(0, value))
        guard value != strength else { return }
        strength = value
        if value <= 0 {
            cancelTouch()
            motion.reset()
            stopTicking()
        }
        updateActivity()
        render()
        drawMetalNow()
    }

    func resetPose() {
        cancelTouch()
        motion.reset()
        stopTicking()
        render()
        drawMetalNow()
    }

    func boundsDidChange() {
        let card = UniversityCardView.cardFrame(in: tiltView.bounds)
        if liftShadowView.layer.shadowPath?.boundingBox != card {
            liftShadowView.layer.shadowPath = UIBezierPath(
                roundedRect: card,
                cornerRadius: UniversityCardView.cornerRadius
            ).cgPath
        }
        var moved = false
        if let finishView, finishView.frame != card {
            finishView.frame = card
            moved = true
        }
        let edgeFrame = card.insetBy(dx: -ProfileCardEdgeView.margin, dy: -ProfileCardEdgeView.margin)
        if let edgeView, edgeView.frame != edgeFrame {
            edgeView.frame = edgeFrame
            moved = true
        }
        if moved { drawMetalNow() }
    }

    func visibilityDidChange() {
        if mountView?.window == nil, motion.pose != .rest || !isTouchIdle {
            resetPose()
        }
        updateActivity()
    }

    private var isTouchIdle: Bool {
        if case .none = touch { return true }
        return false
    }

    func setMask(_ textures: ProfileCardFinishMaskTextures?, size: CGSize, fades: Bool = true) {
        finishView?.setMask(textures, size: size, fades: fades)
        drawMetalNow()
    }

    func settleSticker(at origin: CGPoint, reach: CGFloat) {
        finishView?.settleSticker(at: origin, reach: reach)
    }

    func setFinishSeed(_ seed: Float) {
        guard let finishView, finishView.seed != seed else { return }
        finishView.seed = seed
        drawMetalNow()
    }

    var onTraitsChange: () -> Void = {}

    func lightDidChange() {
        setNeedsMetal()
    }

    private func updateActivity() {
        let active = strength > 0
            && mountView.map { $0.window != nil && !$0.isHidden } == true
        finishView?.isHidden = strength <= 0
        guard active != isActive else { return }
        isActive = active
        if active {
            if !Self.isLightStatic { ProfileCardLightSource.shared.addListener(self) }
            drawMetalNow()
        } else {
            ProfileCardLightSource.shared.removeListener(self)
        }
    }

    private static var isLightStatic: Bool {
        UIAccessibility.isReduceMotionEnabled || ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    private func observeSystemState() {
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            UIAccessibility.reduceMotionStatusDidChangeNotification,
            .NSProcessInfoPowerStateDidChange,
        ]
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.systemStateDidChange() }
            })
        }
    }

    private func systemStateDidChange() {
        guard isActive else { return }
        if Self.isLightStatic {
            ProfileCardLightSource.shared.removeListener(self)
        } else {
            ProfileCardLightSource.shared.addListener(self)
        }
        drawMetalNow()
    }

    private var currentLight: ProfileCardTilt.Light {
        guard !Self.isLightStatic else { return .rest }
        let gain = Double(ProfileCardFinishTuning.current.gyro)
        let device = ProfileCardLightSource.shared.rotation * gain
        return ProfileCardTilt.light(rotation: ProfileCardTilt.combine(device: device, tilt: pose.tilt))
    }

    private func setNeedsMetal() {
        ProfileCardFrameScheduler.shared.setNeedsDraw(self)
    }

    private func drawMetalNow() {
        ProfileCardFrameScheduler.shared.drawNow(self)
    }

    private func renderEdge(light: ProfileCardTilt.Light, into frame: ProfileCardRenderer.Frame) {
        guard let edgeView else { return }
        let edgeFrame = edgeView.frame
        let center = tiltView.center
        let size = tiltView.bounds.size
        let anchor = CGPoint(x: center.x - edgeFrame.minX, y: center.y - edgeFrame.minY)
        let card = UniversityCardView.cardFrame(in: CGRect(origin: .zero, size: size))
            .offsetBy(dx: anchor.x - size.width / 2, dy: anchor.y - size.height / 2)
        edgeView.render(pose: pose, card: card, anchor: anchor, light: light, strength: strength, into: frame)
    }

    @objc private func handleTouch(_ recognizer: TouchRecognizer) {
        guard let mountView else { return }
        let location = recognizer.trackedLocation(in: mountView)
        switch recognizer.state {
        case .began:
            guard strength > 0, case .none = touch else { break }
            touch = .pressed(current: location)
            pauseScrolling()
            startTicking()
        case .changed:
            guard case .pressed = touch else { break }
            touch = .pressed(current: location)
            startTicking()
        case .ended, .cancelled, .failed:
            finishTouch()
            startTicking()
        default:
            break
        }
    }

    private func finishTouch() {
        touch = .none
        resumeScrolling()
    }

    private func cancelTouch() {
        finishTouch()
        for recognizer in [touchRecognizer, turnRecognizer] as [UIGestureRecognizer]
        where recognizer.state != .possible {
            recognizer.isEnabled = false
            recognizer.isEnabled = true
        }
    }

    private var ancestorScrollViews: [UIScrollView] {
        guard let mountView else { return [] }
        return sequence(first: mountView.superview, next: { $0?.superview })
            .compactMap { $0 as? UIScrollView }
    }

    private func pauseScrolling() {
        resumeScrolling()
        pausedPans = ancestorScrollViews
            .map(\.panGestureRecognizer)
            .filter(\.isEnabled)
        for pan in pausedPans { pan.isEnabled = false }
    }

    private func resumeScrolling() {
        for pan in pausedPans { pan.isEnabled = true }
        pausedPans = []
    }

    private var target: ProfileCardTilt.Pose {
        guard let bounds = mountView?.bounds else { return .rest }
        let card = UniversityCardView.cardFrame(in: bounds)
        let point: CGPoint
        switch touch {
        case .none:
            return .rest
        case let .pressed(current):
            point = current
        }
        return ProfileCardTilt.pressPose(
            touch: CGPoint(x: point.x - card.minX, y: point.y - card.minY),
            size: card.size,
            reduceMotion: UIAccessibility.isReduceMotionEnabled
        )
    }

    private var spring: Spring {
        if case .none = touch {
            return UIAccessibility.isReduceMotionEnabled
                ? ProfileCardTilt.calmReturnSpring
                : ProfileCardTilt.returnSpring
        }
        return ProfileCardTilt.pressSpring
    }

    private func startTicking() {
        guard displayLink == nil, let mountView else { return }
        lastTick = 0
        let link = CADisplayLink(target: WeakTarget(self), selector: #selector(WeakTarget.tick))
        let maximum = Float(mountView.window?.screen.maximumFramesPerSecond ?? 60)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: max(30, maximum / 2), maximum: maximum, preferred: maximum)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopTicking() {
        displayLink?.invalidate()
        displayLink = nil
    }

    fileprivate func tick(_ link: CADisplayLink) {
        guard mountView?.window != nil else { return stopTicking() }
        let now = link.targetTimestamp
        let delta = lastTick > 0 ? max(0, now - lastTick) : now - link.timestamp
        lastTick = now

        let isMoving = motion.step(toward: target, spring: spring, deltaTime: delta)
        render()
        if !isMoving { stopTicking() }
    }

    private func render() {
        let pose = self.pose
        UIView.performWithoutAnimation {
            tiltView.layer.transform = Self.transform(for: pose)

            let isTilted = pose.isTilted
            liftShadowView.isHidden = !isTilted
            if isTilted {
                liftShadowView.layer.shadowOpacity = Float(pose.shadowOpacity)
                liftShadowView.layer.shadowOffset = pose.shadowOffset
            }
        }
        setNeedsMetal()
    }

    static func transform(for pose: ProfileCardTilt.Pose) -> CATransform3D {
        guard pose != .rest else { return CATransform3DIdentity }
        var transform = CATransform3DIdentity
        transform.m34 = -1 / ProfileCardTilt.perspectiveDistance
        transform = CATransform3DTranslate(transform, 0, 0, -ProfileCardTilt.pressDepth * pose.press)
        transform = CATransform3DRotate(transform, pose.tilt.x * .pi / 180, 0, 1, 0)
        transform = CATransform3DRotate(transform, -pose.tilt.y * .pi / 180, 1, 0, 0)
        return transform
    }
}

extension ProfileCardTiltController: ProfileCardFrameDrawing {
    func drawMetal(into frame: ProfileCardRenderer.Frame) {
        guard isActive else {
            if let edgeView, !edgeView.isHidden { edgeView.isHidden = true }
            return
        }
        let light = currentLight
        finishView?.render(light: light, strength: strength, tuning: ProfileCardFinishTuning.current, into: frame)
        renderEdge(light: light, into: frame)
    }
}

extension ProfileCardTiltController: UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        true
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        strength >= 1
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer === turnRecognizer
            && other !== touchRecognizer
            && other.view?.isDescendant(of: tiltView) == true
    }
}

private extension ProfileCardTiltController {
    final class WeakTarget: NSObject {
        weak var owner: ProfileCardTiltController?
        init(_ owner: ProfileCardTiltController) { self.owner = owner }

        @objc func tick(_ link: CADisplayLink) {
            guard let owner else { return link.invalidate() }
            owner.tick(link)
        }
    }
}

fileprivate final class TouchRecognizer: UIGestureRecognizer {
    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    convenience init() {
        self.init(target: nil, action: nil)
    }

    private(set) weak var trackedTouch: UITouch?

    func trackedLocation(in view: UIView?) -> CGPoint {
        trackedTouch?.location(in: view) ?? location(in: view)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible, trackedTouch == nil else { return }
        trackedTouch = touches.first
        state = .began
    }

    override func reset() {
        super.reset()
        trackedTouch = nil
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .began || state == .changed,
              let trackedTouch, touches.contains(trackedTouch) else { return }
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .began || state == .changed,
              let trackedTouch, touches.contains(trackedTouch) else { return }
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .began || state == .changed,
              let trackedTouch, touches.contains(trackedTouch) else { return }
        state = .cancelled
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}

fileprivate final class TurnIntentRecognizer: UIGestureRecognizer {
    private weak var firstTouch: UITouch?
    private var start: CGPoint = .zero
    private var timeout: DispatchWorkItem?
    private var fingers = 0

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = true
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    convenience init() {
        self.init(target: nil, action: nil)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        fingers += touches.count
        switch state {
        case .possible where firstTouch == nil:
            firstTouch = touches.first
            start = touches.first?.location(in: view) ?? .zero
            if touches.count > 1 {
                state = .began
                return
            }
            let work = DispatchWorkItem { [weak self] in
                guard let self, state == .possible, firstTouch != nil else { return }
                state = .began
            }
            timeout = work
            DispatchQueue.main.asyncAfter(deadline: .now() + ProfileCardTilt.tapDuration, execute: work)
        case .possible:
            state = .began
        default:
            break
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        switch state {
        case .possible:
            guard let firstTouch, touches.contains(firstTouch) else { return }
            let point = firstTouch.location(in: view)
            if hypot(point.x - start.x, point.y - start.y) > ProfileCardTilt.tapSlop {
                state = .began
            }
        case .began, .changed:
            state = .changed
        default:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        finish(touches, as: .ended)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        finish(touches, as: .cancelled)
    }

    private func finish(_ touches: Set<UITouch>, as ending: UIGestureRecognizer.State) {
        fingers = max(0, fingers - touches.count)
        guard fingers == 0 else { return }
        switch state {
        case .possible: state = .failed
        case .began, .changed: state = ending
        default: break
        }
    }

    override func reset() {
        super.reset()
        timeout?.cancel()
        timeout = nil
        firstTouch = nil
        fingers = 0
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
