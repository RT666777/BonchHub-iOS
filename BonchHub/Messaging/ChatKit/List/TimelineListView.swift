import os
import UIKit

protocol TimelineListSource<Item>: AnyObject {
    associatedtype Item: TimelineRowItem

    func timelineRowKind(for item: Item) -> String
    func timelineMakeRowView(kind: String) -> TimelineRowView
    func timelineConfigureRowView(_ view: TimelineRowView, item: Item, width: CGFloat)
    func timelineRowHeight(for item: Item, width: CGFloat) -> CGFloat

    func timelineAnimateRowAppearance(
        _ view: TimelineRowView,
        item: Item,
        remaining: CFTimeInterval
    )
}

extension TimelineListSource {
    func timelineAnimateRowAppearance(
        _ view: TimelineRowView,
        item: Item,
        remaining: CFTimeInterval
    ) {}
}

private final class TimelineScrollDriverProxy: NSObject, UIScrollViewDelegate {
    var onScroll: ((UIScrollView) -> Void)?
    var onBeginDragging: ((UIScrollView) -> Void)?
    var onWillEndDragging: ((UIScrollView, CGPoint, UnsafeMutablePointer<CGPoint>) -> Void)?
    var onEndDragging: ((UIScrollView, Bool) -> Void)?

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        onScroll?(scrollView)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        onBeginDragging?(scrollView)
    }

    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        onWillEndDragging?(scrollView, velocity, targetContentOffset)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        onEndDragging?(scrollView, decelerate)
    }
}

private final class TimelineFrameClockProxy: NSObject {
    var onTick: ((_ duration: CFTimeInterval, _ target: CFTimeInterval, _ frameStart: CFTimeInterval) -> Void)?

    private var lastTargetTimestamp: CFTimeInterval?

    func reset() {
        lastTargetTimestamp = nil
    }

    @objc
    func tick(_ link: CADisplayLink) {
        let duration = lastTargetTimestamp.map { link.targetTimestamp - $0 }
            ?? (link.targetTimestamp - link.timestamp)
        lastTargetTimestamp = link.targetTimestamp
        onTick?(duration, link.targetTimestamp, link.timestamp)
    }
}

enum TimelineTransition: Equatable {
    case immediate
    case animated
}

struct TimelineViewportMotion {
    let duration: CFTimeInterval
    let makeAnimation: (_ keyPath: String, _ from: CGFloat) -> CAAnimation
}

struct TimelineListTransaction<Item: TimelineRowItem> {
    var items: [Item]
    var anchor: TimelineAnchor
    var transition: TimelineTransition
    var contentInset: UIEdgeInsets?
    var headerHeight: CGFloat?

    init(
        items: [Item],
        anchor: TimelineAnchor = .auto,
        transition: TimelineTransition = .immediate,
        contentInset: UIEdgeInsets? = nil,
        headerHeight: CGFloat? = nil
    ) {
        self.items = items
        self.anchor = anchor
        self.transition = transition
        self.contentInset = contentInset
        self.headerHeight = headerHeight
    }
}

final class TimelineListView<Item: TimelineRowItem>: UIScrollView {
    weak var rowSource: (any TimelineListSource<Item>)?

    private(set) var items: [Item] = []

    var layoutTopPadding: CGFloat { layout.topPadding }

    func setOriginForChecks(_ originY: CGFloat) {
        driverTrack = nil
        applyOriginY(originY)
    }

    func driveForChecks(by delta: CGFloat) {
        scrollDriver.contentOffset.y -= delta
    }
    private(set) var layout = TimelineRowHeights<Item>()

    var headerView: UIView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let headerView {
                addSubview(headerView)
            }
            setNeedsLayout()
        }
    }

    private var headerHeight: CGFloat = 0

    private let scrollDriver = TimelineScrollDriverView()
    private let driverProxy = TimelineScrollDriverProxy()
    private let frameClockProxy = TimelineFrameClockProxy()

    private var isSyncingDriver = false

    private var isDriverMoving: Bool {
        scrollDriver.isDragging || scrollDriver.isDecelerating
    }

    private var driverTrack: TimelineFingerTrack?
    private let touchTimestamps = TimelineTouchTimestampRecognizer()

    private var driverVelocity: CGFloat? {
        guard let samples = driverTrack?.samples, samples.count >= 2 else { return nil }
        let last = samples[samples.count - 1]
        let previous = samples[samples.count - 2]
        let span = last.time - previous.time
        guard span > 0.0005, CACurrentMediaTime() - last.time < 0.1 else { return nil }
        return (last.position - previous.position) / CGFloat(span)
    }

    private var frameRateHoldView: UIView?

    private enum SpringEdge {
        case top
        case bottom
    }

    private var spring: TimelineScrollPhysics.Spring?
    private var springEdge: SpringEdge?
    private var frameLink: CADisplayLink?

    private var appearanceDeadlines: [String: CFTimeInterval] = [:]

    private var rowSlides: [String: TimelineScrollPhysics.Motion] = [:]

    private var mountedRows: [String: TimelineRowView] = [:]
    private var mountedItems: [String: Item] = [:]
    private var reusePool: [String: [TimelineRowView]] = [:]

    private var pendingAnchor: TimelineAnchor?

    private var isLayingOut = false

    private static var reusePoolLimitPerKind: Int { 8 }

    private var mountOverscan: CGFloat {
        let now = presentationTime
        let slideExtent = rowSlides.values.reduce(0) { max($0, abs($1.offset(at: now))) }
        return max(200, bounds.height * 0.5) + slideExtent
    }

    private var viewportMotions: [(key: String, travel: CGFloat, deadline: CFTimeInterval)] = []
    private var viewportMotionCounter = 0

    private var viewportMotionExtents: (above: CGFloat, below: CGFloat) {
        guard !viewportMotions.isEmpty || decayHandoff != nil else { return (0, 0) }
        let now = CACurrentMediaTime()
        var above: CGFloat = 0
        var below: CGFloat = 0
        if let handoff = decayHandoff, handoff.end + 0.05 > now {
            if handoff.travel > 0 {
                below += handoff.travel
            } else {
                above -= handoff.travel
            }
        }
        for motion in viewportMotions where motion.deadline > now {
            if motion.travel > 0 {
                below += motion.travel
            } else {
                above -= motion.travel
            }
        }
        return (above, below)
    }

    private func carryViewportChange(travel: CGFloat, motion: TimelineViewportMotion) {
        let now = CACurrentMediaTime()
        viewportMotions.removeAll { $0.deadline <= now }
        viewportMotionCounter += 1
        let key = "timeline.viewportMotion.\(viewportMotionCounter)"
        viewportMotions.append((key, travel, now + motion.duration + 0.2))
        layer.add(motion.makeAnimation("bounds.origin.y", travel), forKey: key)
    }

    func cancelViewportMotion() {
        guard !viewportMotions.isEmpty else { return }
        for motion in viewportMotions {
            layer.removeAnimation(forKey: motion.key)
        }
        viewportMotions.removeAll()
        setNeedsLayout()
    }

    private var mountWindow: Range<Int> {
        let overscan = mountOverscan
        let motion = viewportMotionExtents
        return TimelineMountWindow.rows(
            offsets: layout.offsets,
            from: contentOffset.y - overscan - motion.above,
            to: contentOffset.y + bounds.height + overscan + motion.below
        )
    }

    override init(frame: CGRect) {
        super.init(frame: frame)

        isScrollEnabled = false

        scrollDriver.isUserInteractionEnabled = false
        scrollDriver.showsVerticalScrollIndicator = false
        scrollDriver.showsHorizontalScrollIndicator = false
        scrollDriver.bounces = true
        scrollDriver.alwaysBounceVertical = true
        scrollDriver.scrollsToTop = false
        scrollDriver.contentInsetAdjustmentBehavior = .never
        scrollDriver.transform = CGAffineTransform(rotationAngle: .pi)
        scrollDriver.delegate = driverProxy
        addSubview(scrollDriver)

        addGestureRecognizer(scrollDriver.panGestureRecognizer)
        addGestureRecognizer(touchTimestamps)

        driverProxy.onScroll = { [weak self] driver in
            self?.driverDidScroll(driver)
        }
        driverProxy.onBeginDragging = { [weak self] _ in
            self?.userDidGrabTimeline()
        }
        driverProxy.onWillEndDragging = { [weak self] driver, _, target in
            guard let self, pendingReturnToBottom, contentOffset.y <= maxOriginY + 0.5 else { return }
            target.pointee = driver.contentOffset
        }
        driverProxy.onEndDragging = { [weak self] _, _ in
            guard let self, pendingReturnToBottom else { return }
            returnToBottom()
        }
        frameClockProxy.onTick = { [weak self] duration, targetTimestamp, frameStart in
            self?.advanceFrame(duration: duration, at: targetTimestamp, frameStart: frameStart)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        frameLink?.invalidate()
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let event, event.type == .touches, self.point(inside: point, with: event) else {
            return super.hitTest(point, with: event)
        }
        if scrollDriver.isDecelerating {
            catchingTouchTimestamp = event.timestamp
            return self
        }
        if catchingTouchTimestamp == event.timestamp {
            return self
        }
        return super.hitTest(point, with: event)
    }

    var isUserDrivingScroll: Bool {
        scrollDriver.isTracking || scrollDriver.isDragging
    }

    var keyboardDragDismissEnabled: Bool {
        get { scrollDriver.keyboardDismissMode == .interactive }
        set { scrollDriver.keyboardDismissMode = newValue ? .interactive : .none }
    }

    var viewport: TimelineViewport {
        TimelineViewport(
            height: bounds.height,
            insetTop: adjustedContentInset.top,
            insetBottom: adjustedContentInset.bottom
        )
    }

    var contentWidth: CGFloat {
        bounds.width - adjustedContentInset.left - adjustedContentInset.right
    }

    var distanceFromBottom: CGFloat {
        let viewport = viewport
        let maxOffsetY = viewport.maxOffsetY(contentHeight: layout.contentHeight)
        let clamped = viewport.clamp(contentOffset.y, contentHeight: layout.contentHeight)
        return maxOffsetY - clamped
    }

    func isNearBottom(tolerance: CGFloat = TimelineOffsetSolver.bottomProximity) -> Bool {
        TimelineOffsetSolver.isNearBottom(
            offsetY: contentOffset.y,
            viewport: viewport,
            contentHeight: layout.contentHeight,
            tolerance: tolerance
        )
    }

    func visibleAnchor() -> TimelineVisibleAnchor? {
        let window = TimelineMountWindow.rows(
            offsets: layout.offsets,
            from: contentOffset.y,
            to: contentOffset.y + bounds.height
        )
        guard let row = window.first, items.indices.contains(row) else { return nil }
        return TimelineVisibleAnchor(
            id: items[row].timelineRowID,
            contentDelta: layout.offsets[row] - contentOffset.y
        )
    }

    var visibleRowIDs: [String] {
        let window = TimelineMountWindow.rows(
            offsets: layout.offsets,
            from: contentOffset.y,
            to: contentOffset.y + bounds.height
        )
        return window.compactMap { row in
            items.indices.contains(row) ? items[row].timelineRowID : nil
        }
    }

    func rowFrame(forID id: String) -> CGRect? {
        guard let row = layout.row(forID: id) else { return nil }
        var frame = layout.rect(forRow: row, width: contentWidth)
        frame.origin.y += slideValue(forID: id, now: presentationTime)
        return frame
    }

    func rowFrame(forID id: String, in targetView: UIView) -> CGRect? {
        guard let frame = rowFrame(forID: id) else { return nil }
        return convert(frame, to: targetView)
    }

    func mountedRowView(forID id: String) -> TimelineRowView? {
        mountedRows[id]
    }

    func reconfigureMountedRows() {
        mountedItems.removeAll()
        mountRows(syncContent: true)
    }

    private var minOriginY: CGFloat {
        viewport.minOffsetY
    }

    private var uncoveredHeight: CGFloat {
        guard bounds.height > 1 else { return 0 }
        return bounds.height - adjustedContentInset.top - adjustedContentInset.bottom
    }

    private var maxOriginY: CGFloat {
        viewport.maxOffsetY(contentHeight: layout.contentHeight)
    }

    private var scrollDimension: CGFloat {
        max(bounds.height, 1)
    }

    private func keepingOrigin(_ body: () -> Void) {
        let originY = contentOffset.y
        body()
        guard abs(contentOffset.y - originY) > 0.001 else { return }
        writingGeometry {
            contentOffset = CGPoint(x: contentOffset.x, y: originY)
        }
    }

    private var intendedOriginY: CGFloat = 0

    private var lastReconciledViewport: TimelineViewport?

    private func recordReconciledBaseline() {
        lastReconciledViewport = viewport
        intendedOriginY = contentOffset.y
    }

    private func reconcileForeignOriginShift() {
        let previous = lastReconciledViewport
        let updated = viewport
        defer {
            lastReconciledViewport = updated
            intendedOriginY = contentOffset.y
        }

        guard let previous else { return }
        guard !isUserDrivingScroll, spring == nil, glide == nil else { return }
        guard abs(contentOffset.y - intendedOriginY) > 0.5 || previous != updated else { return }

        guard abs(previous.clamp(intendedOriginY, contentHeight: layout.contentHeight) - intendedOriginY) <= 0.5 else {
            return
        }

        let contentHeight = layout.contentHeight
        let wasAtBottom = TimelineOffsetSolver.isNearBottom(
            offsetY: intendedOriginY,
            viewport: previous,
            contentHeight: contentHeight
        )
        let target = wasAtBottom
            ? updated.maxOffsetY(contentHeight: contentHeight)
            : updated.clamp(intendedOriginY, contentHeight: contentHeight)
        guard abs(contentOffset.y - target) > 0.5 else { return }
        shiftPosition(by: target - contentOffset.y)
    }

    private func syncDriver() {
        let size = CGSize(
            width: scrollDriver.bounds.width,
            height: max(0, maxOriginY - minOriginY) + scrollDriver.bounds.height
        )
        let originY = driverTrack?.samples.last?.position ?? intendedOriginY
        let offsetY = maxOriginY - originY
        let sizeChanged = scrollDriver.contentSize != size
        let offsetChanged = abs(scrollDriver.contentOffset.y - offsetY) > 0.01
        guard sizeChanged || offsetChanged else { return }

        let wasSyncing = isSyncingDriver
        isSyncingDriver = true
        if sizeChanged {
            scrollDriver.contentSize = size
        }
        if abs(scrollDriver.contentOffset.y - offsetY) > 0.01 {
            scrollDriver.contentOffset = CGPoint(x: 0, y: offsetY)
        }
        isSyncingDriver = wasSyncing
    }

    private func userDidGrabTimeline() {
        cancelDecayHandoff()
        stopSpring()
        stopGlide()
        startFrameClock()
        grabbedAtBottom = isNearBottom(tolerance: Self.bottomOriginTolerance)
        gestureMovedContent = false
        pendingReturnToBottom = false
    }

    private static var bottomOriginTolerance: CGFloat { 10 }

    private var grabbedAtBottom = false

    private var gestureMovedContent = false

    private var pendingReturnToBottom = false

    private var pendingKeyboardTravel: CFTimeInterval = 0

    func keyboardDismissedByTimelineGesture(keyboardTravel: CFTimeInterval) {
        guard grabbedAtBottom, gestureMovedContent else { return }
        pendingKeyboardTravel = keyboardTravel

        if isUserDrivingScroll {
            pendingReturnToBottom = true
        } else {
            returnToBottom()
        }
    }

    private var residualVelocity: CGFloat = 0
    private var lastResidual: CGFloat = 0
    private var lastResidualTimestamp: CFTimeInterval = 0

    private func recordResidual() {
        let now = CACurrentMediaTime()
        let residual = maxOriginY - contentOffset.y
        let elapsed = now - lastResidualTimestamp
        if elapsed > 0, elapsed < 0.1 {
            residualVelocity = (residual - lastResidual) / CGFloat(elapsed)
        } else {
            residualVelocity = 0
        }
        lastResidual = residual
        lastResidualTimestamp = now
    }

    private var currentResidualVelocity: CGFloat {
        guard CACurrentMediaTime() - lastResidualTimestamp < 0.1 else { return 0 }
        return -residualVelocity
    }

    private func returnToBottom() {
        pendingReturnToBottom = false
        grabbedAtBottom = false
        guard contentOffset.y <= maxOriginY + 0.5 else { return }
        settleDriverAtDisplayed()
        let distance = maxOriginY - contentOffset.y
        guard distance > 0.5 else { return }
        springEdge = .bottom
        startSpring(
            to: maxOriginY,
            velocity: currentResidualVelocity,
            stiffness: TimelineScrollPhysics.keyboardReturnStiffness(
                forDistance: distance,
                keyboardTravel: pendingKeyboardTravel
            )
        )
    }

    private func driverDidScroll(_ driver: UIScrollView) {
        guard !isSyncingDriver else { return }

        stopSpring()
        stopGlide()
        let time: CFTimeInterval
        if driver.isTracking {
            gestureMovedContent = true
            cancelDecayHandoff()
            time = touchTimestamps.lastTouchTimestamp ?? CACurrentMediaTime()
        } else {
            time = CACurrentMediaTime()
        }
        let originY = maxOriginY - driver.contentOffset.y
        if driverTrack == nil {
            driverTrack = TimelineFingerTrack(time: time, position: originY)
        } else {
            driverTrack?.append(time: time, position: originY)
        }
        startFrameClock()
    }

    private func showDriver(frameStart: CFTimeInterval) {
        guard let track = driverTrack, let last = track.samples.last else { return }
        let position: CGFloat
        if isDriverMoving {
            position = track.position(at: frameStart - TimelineFingerTrack.resampleLatency)
        } else {
            position = last.position
            driverTrack = nil
        }
        recordResidual()
        applyOriginY(position, fromDriver: true)
    }

    private var catchingTouchTimestamp: TimeInterval?

    private func stopDriverMotion() {
        guard !scrollDriver.isTracking else { return }
        let wasSyncing = isSyncingDriver
        isSyncingDriver = true
        scrollDriver.setContentOffset(scrollDriver.contentOffset, animated: false)
        isSyncingDriver = wasSyncing
    }

    private func settleDriverAtDisplayed() {
        cancelDecayHandoff()
        stopDriverMotion()
        driverTrack = nil
        syncDriver()
    }

    private func holdFrameRate() {
        guard window != nil else { return }
        let view: UIView
        if let frameRateHoldView {
            view = frameRateHoldView
        } else {
            view = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
            view.backgroundColor = .black
            view.alpha = 0.0001
            view.isUserInteractionEnabled = false
            scrollDriver.addSubview(view)
            frameRateHoldView = view
        }
        let x: CGFloat = view.frame.origin.x == 0 ? 1 : 0
        view.frame = CGRect(x: x, y: scrollDriver.contentOffset.y, width: 1, height: 1)
    }

    private func releaseFrameRateHold() {
        frameRateHoldView?.removeFromSuperview()
        frameRateHoldView = nil
    }

    private struct DecayHandoff {
        let key: String
        let start: CFTimeInterval
        let end: CFTimeInterval
        let velocity: CGFloat
        let rate: CGFloat
        let travel: CGFloat

        func offset(at time: CFTimeInterval) -> CGFloat {
            let elapsed = min(max(time - start, 0), end - start)
            return travel + TimelineListView.decayDistance(velocity: velocity, rate: rate, over: elapsed)
        }
    }

    private var decayHandoff: DecayHandoff?
    private var decayHandoffCounter = 0

    static var decayHandoffDuration: CFTimeInterval { 0.35 }

    fileprivate static func decayDistance(velocity: CGFloat, rate: CGFloat, over time: CFTimeInterval) -> CGFloat {
        guard time > 0 else { return 0 }
        let remainingShare = pow(rate, CGFloat(time) * 1000)
        return velocity * (1 - remainingShare) / (-1000 * log(rate))
    }

    func handDecayToRenderServer() {
        if let stale = decayHandoff, CACurrentMediaTime() > stale.end {
            decayHandoff = nil
        }
        guard decayHandoff == nil, scrollDriver.isDecelerating, !scrollDriver.isTracking,
              let velocity = driverVelocity, abs(velocity) > 10 else { return }
        let originY = contentOffset.y
        guard originY > minOriginY, originY < maxOriginY else { return }

        let rate = scrollDriver.decelerationRate.rawValue
        guard rate > 0, rate < 1 else { return }
        let decayConstant = -1000 * log(rate)
        var duration = Self.decayHandoffDuration
        let room = velocity > 0 ? maxOriginY - originY : originY - minOriginY
        if abs(velocity) / decayConstant > room {
            let share = 1 - room * decayConstant / abs(velocity)
            guard share > 0 else { return }
            duration = min(duration, CFTimeInterval(log(share) / (1000 * log(rate))))
        }
        guard duration >= 0.03 else { return }

        let start = advancedFrameTime ?? CACurrentMediaTime()
        let distance = Self.decayDistance(velocity: velocity, rate: rate, over: duration)
        applyOriginY(originY + distance, fromDriver: true)
        let travel = originY - contentOffset.y

        decayHandoffCounter += 1
        let handoff = DecayHandoff(
            key: "timeline.decayHandoff.\(decayHandoffCounter)",
            start: start,
            end: start + duration,
            velocity: velocity,
            rate: rate,
            travel: travel
        )
        decayHandoff = handoff

        if window != nil {
            let steps = max(2, Int((duration * 120).rounded(.up)))
            let animation = CAKeyframeAnimation(keyPath: "bounds.origin.y")
            animation.values = (0...steps).map { step in
                handoff.offset(at: start + duration * Double(step) / Double(steps))
            }
            animation.keyTimes = (0...steps).map { NSNumber(value: Double($0) / Double(steps)) }
            animation.calculationMode = .linear
            animation.duration = duration
            animation.isAdditive = true
            animation.beginTime = layer.convertTime(start, from: nil)
            animation.fillMode = .backwards
            animation.isRemovedOnCompletion = true
            ChatAnimationFrameRate.request(animation, for: self)
            layer.add(animation, forKey: handoff.key)
        }

        setNeedsLayout()
        layoutIfNeeded()
        if window != nil {
            CATransaction.flush()
        }
    }

    private func cancelDecayHandoff() {
        guard let handoff = decayHandoff else { return }
        decayHandoff = nil
        let now = presentationTime
        guard now < handoff.end else { return }
        layer.removeAnimation(forKey: handoff.key)
        applyOriginY(contentOffset.y + handoff.offset(at: now), fromDriver: true)
        setNeedsLayout()
    }

    private func springTarget(for edge: SpringEdge) -> CGFloat {
        switch edge {
        case .top:
            return minOriginY
        case .bottom:
            return maxOriginY
        }
    }

    private func startSpring(
        to target: CGFloat,
        velocity: CGFloat,
        stiffness: CGFloat = TimelineScrollPhysics.systemSpringStiffness
    ) {
        stopGlide()
        settleDriverAtDisplayed()
        spring = TimelineScrollPhysics.Spring(
            position: contentOffset.y,
            velocity: velocity,
            target: target,
            stiffness: stiffness
        )
        startFrameClock()
    }

    private func stopSpring() {
        spring = nil
        springEdge = nil
        stopFrameClockIfIdle()
    }

    private struct Glide {
        var target: CGFloat
        var motion: TimelineScrollPhysics.Motion

        func position(at time: CFTimeInterval) -> CGFloat {
            target + motion.offset(at: time)
        }
    }

    private var glide: Glide?

    private var motionDestinationY: CGFloat {
        if let glide {
            return glide.target
        }
        if let springEdge {
            return springTarget(for: springEdge)
        }
        return contentOffset.y
    }

    private func startGlide(to target: CGFloat) {
        let now = presentationTime
        let position: CGFloat
        let velocity: CGFloat
        if let glide {
            position = glide.position(at: now)
            velocity = glide.motion.velocity(at: now)
        } else if let spring {
            position = spring.position
            velocity = spring.velocity
        } else {
            velocity = scrollDriver.isDecelerating ? (driverVelocity ?? 0) : 0
            settleDriverAtDisplayed()
            position = contentOffset.y
        }
        stopSpring()
        glide = Glide(
            target: target,
            motion: .init(offset: position - target, velocity: velocity, startedAt: now)
        )
        startFrameClock()
    }

    private func stopGlide() {
        glide = nil
        stopFrameClockIfIdle()
    }

    private var presentationTime: CFTimeInterval {
        let now = CACurrentMediaTime()
        guard let advancedFrameTime, advancedFrameTime > now else { return now }
        return advancedFrameTime
    }

    private var advancedFrameTime: CFTimeInterval?

    private var configureTransition: TimelineRowTransition?

    private var contentTransitionEnds: [String: CFTimeInterval] = [:]

    private func slideValue(forID id: String, now: CFTimeInterval) -> CGFloat {
        rowSlides[id]?.offset(at: now) ?? 0
    }

    private func registerRowSlides(
        previousLayout: TimelineRowHeights<Item>,
        transition: TimelineTransition,
        motion: OffsetMotion
    ) {
        guard motion != .jumped else {
            rowSlides.removeAll()
            return
        }
        guard !rowSlides.isEmpty || transition == .animated else { return }

        let now = presentationTime
        let limit = max(bounds.height, 1)
        let hugShift = previousLayout.count > 0
            ? previousLayout.topPadding - layout.topPadding
            : 0

        var ids = Set(rowSlides.keys)
        if transition == .animated {
            ids.formUnion(mountedRows.keys)
            if abs(hugShift) > 0.5 {
                for row in mountWindow where items.indices.contains(row) {
                    ids.insert(items[row].timelineRowID)
                }
            }
        }

        var updated: [String: TimelineScrollPhysics.Motion] = [:]
        updated.reserveCapacity(ids.count)

        for id in ids {
            var shift: CGFloat = 0
            if transition == .animated,
               let row = layout.row(forID: id),
               let top = layout.top(ofRow: row) {
                if let previousRow = previousLayout.row(forID: id),
                   let previousTop = previousLayout.top(ofRow: previousRow) {
                    shift = previousTop - top
                } else {
                    shift = hugShift
                }
            }

            if abs(shift) <= 0.5 {
                guard let running = rowSlides[id], !running.isSettled(at: now) else { continue }
                updated[id] = running
                continue
            }

            let slide = rowSlides[id]?.retargeted(at: now, adding: shift)
                ?? TimelineScrollPhysics.Motion(offset: shift, startedAt: now)
            guard !slide.isSettled(at: now), abs(slide.offset) <= limit else { continue }
            updated[id] = slide
        }

        rowSlides = updated
        if !rowSlides.isEmpty {
            startFrameClock()
        }
    }

    private func advanceRowSlides() {
        guard !rowSlides.isEmpty || !contentTransitionEnds.isEmpty else { return }
        let now = presentationTime
        rowSlides = rowSlides.filter { !$0.value.isSettled(at: now) }
        contentTransitionEnds = contentTransitionEnds.filter { now < $0.value }
        setNeedsLayout()
    }

    private func startFrameClock() {
        guard frameLink == nil else { return }
        let link = CADisplayLink(
            target: frameClockProxy,
            selector: #selector(TimelineFrameClockProxy.tick(_:))
        )
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        frameClockProxy.reset()
        link.add(to: .main, forMode: .common)
        frameLink = link
    }

    private var keyboardFrameStep: ((_ frameStart: CFTimeInterval) -> Void)?

    func setKeyboardFrameStep(_ step: ((_ frameStart: CFTimeInterval) -> Void)?) {
        keyboardFrameStep = step
        if step != nil {
            startFrameClock()
        } else {
            stopFrameClockIfIdle()
        }
    }

    private func stopFrameClockIfIdle() {
        guard keyboardFrameStep == nil, driverTrack == nil, !isDriverMoving, decayHandoff == nil,
              spring == nil, glide == nil, rowSlides.isEmpty, contentTransitionEnds.isEmpty else { return }
        releaseFrameRateHold()
        frameLink?.invalidate()
        frameLink = nil
    }

    func advanceFrame(
        duration: CFTimeInterval,
        at timestamp: CFTimeInterval = CACurrentMediaTime(),
        frameStart: CFTimeInterval? = nil
    ) {
        let signpost = ChatSignposts.signposter.beginInterval("advanceFrame")
        defer { ChatSignposts.signposter.endInterval("advanceFrame", signpost) }
        advancedFrameTime = timestamp
        let frameStart = frameStart ?? timestamp - duration
        keyboardFrameStep?(frameStart)
        if let handoff = decayHandoff, timestamp > handoff.end {
            decayHandoff = nil
        }
        if decayHandoff != nil {
        } else if driverTrack != nil {
            showDriver(frameStart: frameStart)
        } else if spring != nil {
            advanceSpring(duration: duration)
        } else if glide != nil {
            advanceGlide(at: timestamp)
        }
        if isDriverMoving {
            holdFrameRate()
        } else {
            releaseFrameRateHold()
        }
        advanceRowSlides()
        stopFrameClockIfIdle()
    }

    private func advanceSpring(duration: CFTimeInterval) {
        guard var current = spring, let edge = springEdge else {
            stopSpring()
            return
        }

        current.target = springTarget(for: edge)

        current.advance(by: duration)

        if current.isSettled {
            stopSpring()
            applyOriginY(current.target)
            return
        }

        spring = current
        applyOriginY(current.position)
    }

    private func advanceGlide(at timestamp: CFTimeInterval) {
        guard let current = glide else {
            stopGlide()
            return
        }

        guard !current.motion.isSettled(at: timestamp) else {
            stopGlide()
            applyOriginY(current.target)
            return
        }

        applyOriginY(current.position(at: timestamp))
    }

    private func applyOriginY(_ y: CGFloat, fromDriver: Bool = false) {
        intendedOriginY = y
        let displayedY = pixelAligned(y)
        if abs(contentOffset.y - displayedY) > 0.01 {
            updateScrollViewContentSize(coveringOriginY: displayedY)
            writingGeometry {
                contentOffset = CGPoint(x: contentOffset.x, y: displayedY)
            }
        }
        if !fromDriver {
            syncDriver()
        }
    }

    private func pixelAligned(_ value: CGFloat) -> CGFloat {
        guard window != nil else { return value }
        let scale = traitCollection.displayScale
        guard scale >= 1 else { return value }
        return (value * scale).rounded() / scale
    }

    private func writingGeometry(_ body: () -> Void) {
        UIView.performWithoutAnimation(body)
    }

    func apply(_ transaction: TimelineListTransaction<Item>) {
        performApply(
            items: transaction.items,
            anchor: transaction.anchor,
            transition: transaction.transition,
            contentInset: transaction.contentInset,
            headerHeight: transaction.headerHeight
        )
    }

    private func performApply(
        items newItems: [Item],
        anchor requestedAnchor: TimelineAnchor,
        transition: TimelineTransition,
        contentInset newContentInset: UIEdgeInsets?,
        headerHeight newHeaderHeight: CGFloat?
    ) {
        let previousOffsetY = contentOffset.y
        let capturedAnchor = visibleAnchor()
        let wasNearBottom = TimelineOffsetSolver.isNearBottom(
            offsetY: previousOffsetY,
            viewport: viewport,
            contentHeight: layout.contentHeight
        )
        let isFinger = isUserDrivingScroll

        if let newHeaderHeight {
            headerHeight = newHeaderHeight
        }
        if let newContentInset, newContentInset != contentInset {
            keepingOrigin {
                growContentSizeBeforeInsetChange(to: newContentInset)
                writingGeometry {
                    contentInset = newContentInset
                }
            }
        }

        let width = contentWidth
        guard width > 1, let rowSource else {
            items = newItems
            pendingAnchor = requestedAnchor
            if !isLayingOut {
                setNeedsLayout()
            }
            return
        }

        let environment = traitCollection.preferredContentSizeCategory.rawValue
        let layoutInvalidated = abs(layout.width - width) > 0.5 || layout.environment != environment

        let previousLayout = layout
        items = newItems
        layout = TimelineRowHeights.make(
            items: newItems,
            width: width,
            headerHeight: headerHeight,
            uncoveredHeight: uncoveredHeight,
            environment: environment,
            reusing: layout,
            measure: { rowSource.timelineRowHeight(for: $0, width: width) }
        )

        let anchor = isFinger
            ? TimelineOffsetSolver.demotedForUserDrivenScroll(requestedAnchor)
            : requestedAnchor
        let targetOffsetY = TimelineOffsetSolver.resolve(
            anchor: anchor,
            layout: layout,
            viewport: viewport,
            currentOffsetY: previousOffsetY,
            visibleAnchor: capturedAnchor,
            wasNearBottom: wasNearBottom
        )

        syncContentSize()
        let motion = setOffsetY(
            targetOffsetY,
            transition: transition,
            isUserDriving: isFinger
        )
        syncDriver()

        registerAppearances(
            previousLayout: previousLayout,
            newItems: newItems,
            transition: transition
        )
        registerRowSlides(
            previousLayout: previousLayout,
            transition: transition,
            motion: motion
        )

        if layoutInvalidated {
            mountedItems.removeAll()
            rowSlides.removeAll()
            contentTransitionEnds.removeAll()
        }
        pendingAnchor = nil
        updateHeaderFrame()
        configureTransition = transition == .animated && motion != .jumped && !layoutInvalidated
            ? TimelineRowTransition(beginTime: presentationTime)
            : nil
        mountRows(syncContent: true)
        configureTransition = nil
        if !contentTransitionEnds.isEmpty {
            startFrameClock()
        }
        recordReconciledBaseline()
    }

    private func syncContentSize() {
        updateScrollViewContentSize(coveringOriginY: contentOffset.y)
    }

    private func updateScrollViewContentSize(coveringOriginY originY: CGFloat) {
        var height = layout.contentHeight
        if originY > minOriginY {
            height = max(height, originY + bounds.height - adjustedContentInset.bottom)
        }
        let size = CGSize(width: contentWidth, height: height)
        guard contentSize != size else { return }
        writingGeometry {
            contentSize = size
        }
    }

    private func growContentSizeBeforeInsetChange(to newContentInset: UIEdgeInsets) {
        let originY = contentOffset.y
        guard originY > minOriginY else { return }

        let safeAreaPart = adjustedContentInset.bottom - contentInset.bottom
        let smallestBottomInset = min(adjustedContentInset.bottom, newContentInset.bottom + safeAreaPart)

        let required = originY + bounds.height - smallestBottomInset
        guard required > contentSize.height else { return }
        writingGeometry {
            contentSize = CGSize(width: contentWidth, height: required)
        }
    }

    private enum OffsetMotion: Equatable {
        case still
        case jumped
        case gliding
    }

    private func setOffsetY(
        _ y: CGFloat,
        transition: TimelineTransition,
        isUserDriving: Bool
    ) -> OffsetMotion {
        let delta = y - contentOffset.y
        guard abs(delta) > 0.5 else { return .still }

        if abs(y - motionDestinationY) <= 0.5 {
            return .still
        }

        if transition == .animated, !isUserDriving {
            startGlide(to: y)
            return .gliding
        }

        stopGlide()
        shiftPosition(by: delta)
        return .jumped
    }

    private func shiftPosition(by delta: CGFloat) {
        guard abs(delta) > 0.01 else { return }
        driverTrack?.shift(by: delta)
        spring?.position += delta
        glide?.target += delta
        applyOriginY(contentOffset.y + delta)
    }

    func applyViewport(contentInset newContentInset: UIEdgeInsets, motion: TimelineViewportMotion? = nil) {
        let signpost = ChatSignposts.signposter.beginInterval("applyViewport")
        defer { ChatSignposts.signposter.endInterval("applyViewport", signpost) }
        guard newContentInset != contentInset else { return }

        let previousViewport = viewport
        let destinationY = motionDestinationY
        let isFinger = isUserDrivingScroll
        let previousOffsetY = contentOffset.y

        keepingOrigin {
            growContentSizeBeforeInsetChange(to: newContentInset)
            writingGeometry {
                contentInset = newContentInset
            }
        }

        let paddingBefore = layout.topPadding
        keepingOrigin {
            rebuildLayoutForUncoveredHeightIfNeeded()
            syncContentSize()
        }
        let contentShift = layout.topPadding - paddingBefore

        guard contentWidth > 1 else { return }

        let targetY = TimelineOffsetSolver.offsetForViewportChange(
            offsetY: previousOffsetY,
            destinationY: destinationY,
            contentShift: contentShift,
            previous: previousViewport,
            updated: viewport,
            contentHeight: layout.contentHeight,
            isUserDriving: isFinger
        )
        shiftPosition(by: targetY - contentOffset.y)
        if let motion, window != nil {
            let travel = contentShift - (contentOffset.y - previousOffsetY)
            if abs(travel) > 0.5 {
                carryViewportChange(travel: travel, motion: motion)
            }
        }
        syncDriver()
        recordReconciledBaseline()
        setNeedsLayout()
    }

    private func rebuildLayoutForUncoveredHeightIfNeeded() {
        let width = contentWidth
        guard width > 1, let rowSource else { return }

        let bareHeight = layout.contentHeight - layout.topPadding
        let expectedPadding = uncoveredHeight > 0 ? max(0, uncoveredHeight - bareHeight) : 0
        guard abs(expectedPadding - layout.topPadding) > 0.5 else { return }

        layout = TimelineRowHeights.make(
            items: items,
            width: width,
            headerHeight: headerHeight,
            uncoveredHeight: uncoveredHeight,
            environment: traitCollection.preferredContentSizeCategory.rawValue,
            reusing: layout,
            measure: { rowSource.timelineRowHeight(for: $0, width: width) }
        )
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        isLayingOut = true
        defer { isLayingOut = false }

        let width = contentWidth
        guard width > 1 else { return }

        let environment = traitCollection.preferredContentSizeCategory.rawValue
        let needsRebuild = abs(layout.width - width) > 0.5
            || layout.environment != environment
            || layout.count != items.count

        if needsRebuild || pendingAnchor != nil {
            performApply(
                items: items,
                anchor: pendingAnchor ?? .keepVisibleContent,
                transition: .immediate,
                contentInset: nil,
                headerHeight: nil
            )
            return
        }

        keepingOrigin {
            syncContentSize()
            rebuildLayoutForUncoveredHeightIfNeeded()
        }
        reconcileForeignOriginShift()
        syncDriver()
        updateDriverFrame()
        updateHeaderFrame()
        mountRows(syncContent: false)
    }

    private func updateDriverFrame() {
        let size = bounds.size
        let center = CGPoint(
            x: contentOffset.x + size.width / 2,
            y: contentOffset.y + size.height / 2
        )
        if scrollDriver.bounds.size != size || scrollDriver.center != center {
            let wasSyncing = isSyncingDriver
            isSyncingDriver = true
            writingGeometry {
                if scrollDriver.bounds.size != size {
                    scrollDriver.bounds.size = size
                }
                scrollDriver.center = center
            }
            isSyncingDriver = wasSyncing
        }
        syncDriver()
    }

    private func updateHeaderFrame() {
        guard let headerView else { return }
        let frame = CGRect(x: 0, y: 0, width: contentWidth, height: headerHeight)
        writingGeometry {
            if headerView.frame != frame {
                headerView.frame = frame
            }
            headerView.isHidden = headerHeight <= 0
        }
    }

    private func registerAppearances(
        previousLayout: TimelineRowHeights<Item>,
        newItems: [Item],
        transition: TimelineTransition
    ) {
        let now = CACurrentMediaTime()
        appearanceDeadlines = appearanceDeadlines.filter { $0.value > now }

        guard transition == .animated, previousLayout.count > 0 else { return }

        let deadline = now + TimelineScrollPhysics.appearanceDuration

        for row in mountWindow {
            guard newItems.indices.contains(row) else { continue }
            let id = newItems[row].timelineRowID
            guard previousLayout.row(forID: id) == nil else { continue }
            appearanceDeadlines[id] = deadline
        }
    }

    private func mountRows(syncContent: Bool) {
        let signpost = ChatSignposts.signposter.beginInterval("mountRows")
        defer { ChatSignposts.signposter.endInterval("mountRows", signpost) }
        guard let rowSource else { return }
        let width = contentWidth
        guard width > 1 else { return }

        let window = mountWindow
        let now = CACurrentMediaTime()
        let motionTime = presentationTime
        var keptIDs = Set<String>(minimumCapacity: window.count)

        var appearances: [(view: TimelineRowView, item: Item, remaining: CFTimeInterval)] = []

        writingGeometry {
            for row in window {
                guard items.indices.contains(row) else { continue }
                let item = items[row]
                let id = item.timelineRowID
                keptIDs.insert(id)

                let view: TimelineRowView
                let isNewlyMounted: Bool
                if let mounted = mountedRows[id] {
                    view = mounted
                    isNewlyMounted = false
                } else {
                    view = dequeueRowView(kind: rowSource.timelineRowKind(for: item), source: rowSource)
                    view.rowID = id
                    mountedRows[id] = view
                    mountedItems[id] = nil
                    addSubview(view)
                    isNewlyMounted = true
                }

                if (isNewlyMounted || syncContent), mountedItems[id] != item {
                    let transition = isNewlyMounted ? nil : configureTransition
                    view.contentTransition = transition
                    rowSource.timelineConfigureRowView(view, item: item, width: width)
                    view.contentTransition = nil
                    mountedItems[id] = item
                    if let transition {
                        contentTransitionEnds[id] = transition.beginTime + TimelineScrollPhysics.motionSettlingBound * 2
                    }
                }

                let frame = CGRect(
                    x: 0,
                    y: pixelAligned(layout.offsets[row] + slideValue(forID: id, now: motionTime)),
                    width: width,
                    height: layout.height(atRow: row)
                )
                if view.frame != frame {
                    view.frame = frame
                }
                if contentTransitionEnds[id] != nil,
                   !view.advanceContentTransition(at: motionTime) {
                    contentTransitionEnds[id] = nil
                }

                if isNewlyMounted, let deadline = appearanceDeadlines[id] {
                    let remaining = deadline - now
                    if remaining > 0.03 {
                        appearances.append((view, item, remaining))
                    } else {
                        appearanceDeadlines[id] = nil
                    }
                }
            }

            if mountedRows.count > keptIDs.count {
                for (id, view) in mountedRows where !keptIDs.contains(id) {
                    if let deadline = appearanceDeadlines[id], deadline > now {
                        continue
                    }
                    if abs(slideValue(forID: id, now: motionTime)) > 0.5 {
                        continue
                    }
                    view.prepareForReuse()
                    view.removeFromSuperview()
                    mountedRows[id] = nil
                    mountedItems[id] = nil
                    contentTransitionEnds[id] = nil
                    recycle(view)
                }
            }
        }

        guard !appearances.isEmpty else { return }
        for appearance in appearances {
            appearance.view.layoutIfNeeded()
            rowSource.timelineAnimateRowAppearance(
                appearance.view,
                item: appearance.item,
                remaining: appearance.remaining
            )
        }
    }

    private func dequeueRowView(
        kind: String,
        source: any TimelineListSource<Item>
    ) -> TimelineRowView {
        if var free = reusePool[kind], let view = free.popLast() {
            reusePool[kind] = free
            return view
        }
        return source.timelineMakeRowView(kind: kind)
    }

    private func recycle(_ view: TimelineRowView) {
        var free = reusePool[view.reuseKind] ?? []
        guard free.count < Self.reusePoolLimitPerKind else { return }
        free.append(view)
        reusePool[view.reuseKind] = free
    }
}

private final class TimelineScrollDriverView: UIScrollView {
    override func touchesShouldCancel(in view: UIView) -> Bool {
        true
    }
}
