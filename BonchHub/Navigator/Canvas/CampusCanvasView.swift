import UIKit

enum CanvasPin: Hashable {
    case origin
    case destination
    case selection
}

protocol CampusCanvasViewDelegate: AnyObject {
    func campusCanvasView(_ view: CampusCanvasView, didTapAt mapPoint: MapPoint)
    func campusCanvasViewDidChangeCamera(_ view: CampusCanvasView)
}

final class CampusCanvasView: UIView {
    weak var delegate: CampusCanvasViewDelegate?

    private var storedCamera: MapCamera = .default

    var camera: MapCamera { storedCamera }

    private(set) var viewportInsets: UIEdgeInsets = .zero

    func setViewportInsets(_ insets: UIEdgeInsets, animated: Bool) {
        guard viewportInsets != insets else { return }
        viewportInsets = insets
        invalidateConstraints(animated: animated)
    }

    var isRotationEnabled = true {
        didSet { rotationGesture?.isEnabled = isRotationEnabled }
    }

    var contentBounds: CGRect? {
        didSet {
            guard contentBounds != oldValue else { return }
            invalidateConstraints()
        }
    }

    private var cachedCameraConstraints: MapCameraConstraints?

    private var cameraConstraints: MapCameraConstraints? {
        if let cachedCameraConstraints { return cachedCameraConstraints }
        guard let contentBounds, bounds.width > 0, bounds.height > 0 else { return nil }
        let cameraConstraints = MapCameraConstraints(
            contentBounds: contentBounds,
            viewportSize: bounds.size,
            insets: viewportInsets
        )
        cachedCameraConstraints = cameraConstraints
        return cameraConstraints
    }

    private func invalidateConstraints(animated: Bool = false) {
        cachedCameraConstraints = nil
        guard let cameraConstraints, activeGestureCount == 0 else { return }
        let target: MapCamera
        if isHoldingEntirePlan {
            target = cameraConstraints.fitCamera(rotation: restingRotation)
        } else if let flightTarget = animator.flightTarget {
            target = cameraConstraints.settled(flightTarget)
        } else {
            guard !animator.isAnimating else { return }
            target = cameraConstraints.settled(storedCamera)
        }
        if animated, window != nil {
            if target != storedCamera || animator.isAnimating {
                animator.fly(from: storedCamera, to: target)
            }
        } else {
            animator.stop()
            commit(target)
        }
        renderPlanIfNeeded()
    }

    private var gestureIntent: MapCamera = .default
    private var gestureAllowance = MapCameraAllowance()
    private var manipulationAnchor: CGPoint?

    private var manipulationGestureCount = 0
    private var isManipulating = false

    private func commit(_ resolved: MapCamera) {
        publish(resolved)
    }

    private func commitRubberBanded(_ raw: MapCamera) {
        guard let cameraConstraints else {
            publish(raw)
            return
        }
        publish(cameraConstraints.rubberBanded(raw))
        feedback.update(stretch: cameraConstraints.stretch(of: raw))
    }

    private func publish(_ resolved: MapCamera) {
        guard resolved != storedCamera else { return }
        storedCamera = resolved
        planLayers.forEach { $0.apply(camera: resolved, viewportSize: bounds.size) }
        overlayLayer.camera = resolved
        layoutPins()
        renderPlanIfNeeded()
        delegate?.campusCanvasViewDidChangeCamera(self)
    }

    var renderers: [CanvasRenderer] {
        get { overlayLayer.renderers }
        set { overlayLayer.renderers = newValue }
    }

    private let planLayers = [FloorPlanLayer(), FloorPlanLayer()]
    private var activePlanIndex = 0
    private var activePlanLayer: FloorPlanLayer { planLayers[activePlanIndex] }

    private let overlayLayer = CanvasOverlayLayer()
    private var plan: FloorPlan?
    private var resolvedPlan: ResolvedFloorPlan?

    private let planRenderQueue = DispatchQueue(
        label: "navigator.floor-plan.render",
        qos: .userInitiated
    )
    private var isRenderingPlan = false
    private var isSwitchingFloor = false
    private var planGeneration = 0

    private var hasPositionedCamera = false
    private var isHoldingEntirePlan = false
    private var lastLaidOutSize: CGSize = .zero

    private var pins: [CanvasPin: MapPinView] = [:]

    private let animator = MapCameraAnimator()
    private let feedback = MapEdgeFeedback()

    private var pinchInitialScale: CGFloat = 1
    private var dragZoomInitialScale: CGFloat = 1
    private var isRotationEngaged = false
    private var rotationAnchor: CGPoint = .zero
    private var lastRotationTime: CFTimeInterval = 0
    private var activeGestureCount = 0
    private var panTouchCount = 0
    private var pendingFlingVelocity: CGPoint = .zero
    private var pendingSpin: (velocity: CGFloat, anchor: CGPoint)?

    private var panGesture: UIPanGestureRecognizer?
    private var pinchGesture: UIPinchGestureRecognizer?
    private var rotationGesture: UIRotationGestureRecognizer?
    private var dragZoomGesture: DoubleTapDragGestureRecognizer?
    private var tapGestures: [UITapGestureRecognizer] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        setUp()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setUp() {
        backgroundColor = FloorPlanPalette.background
        contentMode = .redraw
        isMultipleTouchEnabled = true

        animator.constraints = { [weak self] in self?.cameraConstraints }
        animator.onTrack = { [weak self] in self?.applyPendingGestureInput() }
        animator.onStep = { [weak self] camera in
            guard let self else { return }
            if self.animator.flightTarget != nil || self.animator.isTracking {
                self.commit(camera)
            } else {
                self.commitRubberBanded(camera)
            }
        }
        animator.onRest = { [weak self] in
            guard let self else { return }
            self.feedback.reset()
            self.renderPlanIfNeeded()
        }

        planLayers.forEach {
            layer.addSublayer($0)
            $0.updateContentsScale(displayScale)
        }
        planLayers.dropFirst().forEach { $0.opacity = 0 }
        layer.addSublayer(overlayLayer)
        overlayLayer.traits = traitCollection

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan))
        pan.maximumNumberOfTouches = 2
        addGestureRecognizer(pan)
        panGesture = pan

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch))
        addGestureRecognizer(pinch)
        pinchGesture = pinch

        let rotation = UIRotationGestureRecognizer(target: self, action: #selector(handleRotation))
        rotation.isEnabled = isRotationEnabled
        addGestureRecognizer(rotation)
        rotationGesture = rotation

        let dragZoom = DoubleTapDragGestureRecognizer(target: self, action: #selector(handleDragZoom))
        addGestureRecognizer(dragZoom)
        dragZoomGesture = dragZoom

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.require(toFail: dragZoom)
        addGestureRecognizer(doubleTap)

        let twoFingerTap = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerTap))
        twoFingerTap.numberOfTouchesRequired = 2
        addGestureRecognizer(twoFingerTap)

        let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap))
        singleTap.require(toFail: doubleTap)
        addGestureRecognizer(singleTap)

        tapGestures = [doubleTap, twoFingerTap, singleTap]

        observeAppearanceChanges()

        [pan, pinch, rotation, dragZoom, doubleTap, twoFingerTap, singleTap]
            .forEach { $0.delegate = self }
    }

    func setPlan(_ plan: FloorPlan, animated: Bool = false, completion: (() -> Void)? = nil) {
        let hadPlan = self.plan != nil
        self.plan = plan
        resolvedPlan = plan.resolved(for: traitCollection)
        contentBounds = plan.contentBounds

        guard let resolvedPlan else { return }
        let camera = storedCamera

        planGeneration += 1
        let generation = planGeneration
        isSwitchingFloor = true

        renderPlan(resolvedPlan, for: camera, includeBase: true) { [weak self] base, detail in
            guard let self else { return }
            defer { completion?() }
            guard generation == self.planGeneration else { return }
            self.isSwitchingFloor = false

            guard animated, hadPlan else {
                self.fill(self.activePlanLayer, base: base, detail: detail)
                self.activePlanLayer.opacity = 1
                self.planLayers[1 - self.activePlanIndex].opacity = 0
                return
            }
            self.crossfade(base: base, detail: detail)
        }
    }

    private func fill(_ layer: FloorPlanLayer, base: FloorPlanFrame?, detail: FloorPlanFrame?) {
        if let base { layer.setBase(base, camera: storedCamera, viewportSize: bounds.size) }
        if let detail { layer.setDetail(detail, camera: storedCamera, viewportSize: bounds.size) }
    }

    private func crossfade(base: FloorPlanFrame?, detail: FloorPlanFrame?) {
        let outgoing = activePlanLayer
        let incoming = planLayers[1 - activePlanIndex]
        activePlanIndex = 1 - activePlanIndex

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill(incoming, base: base, detail: detail)
        incoming.removeAnimation(forKey: crossfadeAnimationKey)
        incoming.opacity = 1
        layer.insertSublayer(incoming, below: overlayLayer)
        CATransaction.commit()

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = planCrossfadeDuration
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self, weak outgoing] in
            guard let self, let outgoing else { return }
            guard outgoing !== self.activePlanLayer else { return }
            outgoing.opacity = 0
            outgoing.clearContent()
        }
        incoming.add(fade, forKey: crossfadeAnimationKey)
        CATransaction.commit()
    }

    private let planCrossfadeDuration: CFTimeInterval = 0.22
    private let crossfadeAnimationKey = "floor-crossfade"

    private var planRenderPadding: CGFloat {
        isCameraMoving ? 0.3 : 0.1
    }

    private let basePlanPixelWidth: CGFloat = 1024

    private func renderRect(for camera: MapCamera, pixelScale: CGFloat) -> CGRect {
        let visible = camera.visibleMapRect(viewportSize: bounds.size)
        let pixels = visible.width * visible.height * pixelScale * pixelScale
        let budget = CGFloat(FloorPlanRasterizer.maximumPixels) * 0.98
        let affordablePadding = pixels > 0 ? (sqrt(budget / pixels) - 1) / 2 : planRenderPadding
        let padding = min(planRenderPadding, max(affordablePadding, 0))
        let padded = visible.insetBy(
            dx: -visible.width * padding,
            dy: -visible.height * padding
        )

        guard pixelScale > 0 else { return padded }
        let step = 1 / pixelScale
        let minX = (padded.minX / step).rounded(.down) * step
        let minY = (padded.minY / step).rounded(.down) * step
        let maxX = (padded.maxX / step).rounded(.up) * step
        let maxY = (padded.maxY / step).rounded(.up) * step
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private var displayScale: CGFloat {
        let scale = window?.screen.scale ?? traitCollection.displayScale
        return scale > 0 ? scale : UIScreen.main.scale
    }

    private func renderPlan(
        _ plan: ResolvedFloorPlan,
        for camera: MapCamera,
        includeBase: Bool,
        completion: @escaping (FloorPlanFrame?, FloorPlanFrame?) -> Void
    ) {
        guard bounds.width > 0, bounds.height > 0, let contentBounds else {
            completion(nil, nil)
            return
        }

        isRenderingPlan = true
        let detailPixelScale = camera.scale * displayScale
        let detailRect = renderRect(for: camera, pixelScale: detailPixelScale)
        let detailScale = camera.scale
        let labelOrientation = PlanLabelOrientation(
            rotation: camera.rotation,
            labelAngles: plan.labelAngles,
            current: activePlanLayer.detailContent?.labelOrientation
        )
        let baseScale = basePlanPixelWidth / max(contentBounds.width, 1)

        planRenderQueue.async { [weak self] in
            let base = includeBase
                ? FloorPlanRasterizer.render(
                    plan, mapRect: contentBounds, pixelScale: baseScale, cameraScale: baseScale, drawsLabels: false
                )
                : nil
            let detail = FloorPlanRasterizer.render(
                plan,
                mapRect: detailRect,
                pixelScale: detailPixelScale,
                cameraScale: detailScale,
                labelOrientation: labelOrientation
            )
            DispatchQueue.main.async {
                guard let self else { return }
                self.isRenderingPlan = false
                completion(base, detail)
                self.renderPlanIfNeeded()
            }
        }
    }

    private func needsPlanRender(for camera: MapCamera) -> Bool {
        guard !isSwitchingFloor, let plan = resolvedPlan else { return false }
        guard let content = activePlanLayer.detailContent else { return true }
        guard content.floor == plan.floor else { return false }
        if !content.mapRect.contains(camera.visibleMapRect(viewportSize: bounds.size)) { return true }
        let labelOrientation = PlanLabelOrientation(
            rotation: camera.rotation,
            labelAngles: plan.labelAngles,
            current: content.labelOrientation
        )
        if labelOrientation != content.labelOrientation { return true }
        let ratio = camera.scale / content.cameraScale
        let tolerance = isCameraMoving ? Self.movingScaleTolerance : 1.01
        return ratio > tolerance || ratio < 1 / tolerance
    }

    private static let movingScaleTolerance: CGFloat = 1.15

    private var isCameraMoving: Bool {
        animator.isAnimating || activeGestureCount > 0
    }

    private func renderPlanIfNeeded() {
        guard !isRenderingPlan,
              let resolvedPlan,
              needsPlanRender(for: storedCamera) else { return }

        let needsBase = activePlanLayer.baseContent?.floor != resolvedPlan.floor
        let generation = planGeneration

        renderPlan(resolvedPlan, for: storedCamera, includeBase: needsBase) { [weak self] base, detail in
            guard let self,
                  generation == self.planGeneration,
                  base?.floor ?? detail?.floor == self.resolvedPlan?.floor else { return }
            self.fill(self.activePlanLayer, base: base, detail: detail)
            self.activePlanLayer.opacity = 1
        }
    }

    func setCamera(_ newCamera: MapCamera, animated: Bool) {
        isHoldingEntirePlan = false
        let target = cameraConstraints?.settled(newCamera) ?? newCamera
        guard animated else {
            animator.stop()
            commit(target)
            renderPlanIfNeeded()
            return
        }
        animator.fly(from: storedCamera, to: target)
    }

    func showEntirePlan(animated: Bool) {
        guard let cameraConstraints else { return }
        setCamera(cameraConstraints.fitCamera(rotation: restingRotation), animated: animated)
        isHoldingEntirePlan = true
    }

    func resetCamera(toFit contentBounds: CGRect) {
        animator.stop()
        self.contentBounds = contentBounds
        guard let cameraConstraints else { return }
        setCamera(cameraConstraints.fitCamera(rotation: 0), animated: false)
        isHoldingEntirePlan = true
    }

    var restingRotation: CGFloat {
        animator.flightTarget?.rotation ?? storedCamera.rotation
    }

    func setRotation(_ rotation: CGFloat, animated: Bool) {
        guard activeGestureCount == 0, let cameraConstraints else { return }
        let holdsEntirePlan = isHoldingEntirePlan
        let target: MapCamera
        if holdsEntirePlan {
            target = cameraConstraints.fitCamera(rotation: rotation)
        } else {
            let base = animator.flightTarget ?? storedCamera
            target = base.rotated(
                by: rotation - base.rotation,
                anchor: cameraConstraints.focusPoint,
                viewportSize: bounds.size
            )
        }
        setCamera(target, animated: animated)
        isHoldingEntirePlan = holdsEntirePlan
    }

    func centerOnMapPoint(_ mapPoint: MapPoint, zoom: CGFloat? = nil, animated: Bool) {
        guard let cameraConstraints else { return }
        setCamera(
            cameraConstraints.camera(
                centeringMapPoint: mapPoint,
                scale: zoom ?? storedCamera.scale,
                rotation: restingRotation
            ),
            animated: animated
        )
    }

    func focus(onMapPoint mapPoint: MapPoint, animated: Bool) {
        guard let cameraConstraints else { return }
        centerOnMapPoint(
            mapPoint,
            zoom: max(storedCamera.scale, cameraConstraints.focusScale),
            animated: animated
        )
    }

    func fit(mapRect: CGRect, animated: Bool) {
        guard let cameraConstraints else { return }
        let corners = [
            MapPoint(x: mapRect.minX, y: mapRect.minY),
            MapPoint(x: mapRect.maxX, y: mapRect.minY),
            MapPoint(x: mapRect.minX, y: mapRect.maxY),
            MapPoint(x: mapRect.maxX, y: mapRect.maxY)
        ]
        guard let fitting = camera(fitting: corners) else { return }
        let comfortable = max(cameraConstraints.focusScale * Self.placeFocusFactor, storedCamera.scale)
        let target = cameraConstraints.settled(
            cameraConstraints.camera(
                centeringMapPoint: MapPoint(x: mapRect.midX, y: mapRect.midY),
                scale: min(fitting.scale, comfortable),
                rotation: restingRotation
            )
        )
        setCamera(target, animated: animated)
    }

    private static let placeFocusFactor: CGFloat = 0.5

    func fit(mapPoints: [MapPoint], padding: CGFloat = 48, animated: Bool) {
        guard let target = camera(fitting: mapPoints, padding: padding) else { return }
        setCamera(target, animated: animated)
    }

    private func camera(fitting mapPoints: [MapPoint], padding: CGFloat = 48) -> MapCamera? {
        guard !mapPoints.isEmpty, let cameraConstraints else { return nil }

        let free = cameraConstraints.freeRect
        guard free.width > padding * 2, free.height > padding * 2 else { return nil }

        let rotation = restingRotation
        let axes = MapCamera(center: .zero, scale: 1, rotation: rotation)
        let onScreen = mapPoints.map { axes.point(fromMap: $0, viewportSize: .zero) }

        let xs = onScreen.map(\.x)
        let ys = onScreen.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(),
              let minY = ys.min(), let maxY = ys.max() else { return nil }

        let boundingRect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        let boundingCenter = axes.mapPoint(
            fromViewPoint: CGPoint(x: boundingRect.midX, y: boundingRect.midY),
            viewportSize: .zero
        )

        let availableWidth = free.width - padding * 2
        let availableHeight = free.height - padding * 2
        let targetScale: CGFloat
        if boundingRect.width <= .ulpOfOne && boundingRect.height <= .ulpOfOne {
            targetScale = storedCamera.scale
        } else {
            let horizontal = boundingRect.width > .ulpOfOne
                ? availableWidth / boundingRect.width : .greatestFiniteMagnitude
            let vertical = boundingRect.height > .ulpOfOne
                ? availableHeight / boundingRect.height : .greatestFiniteMagnitude
            targetScale = min(horizontal, vertical)
        }

        return cameraConstraints.settled(
            cameraConstraints.camera(centeringMapPoint: boundingCenter, scale: targetScale, rotation: rotation)
        )
    }

    private struct PendingGestureInput {
        var translation: CGPoint = .zero
        var zoom: (scale: CGFloat, anchor: CGPoint)?
        var rotation: (angle: CGFloat, anchor: CGPoint)?

        var isEmpty: Bool { translation == .zero && zoom == nil && rotation == nil }
    }

    private var pendingGestureInput = PendingGestureInput()

    private func applyPendingGestureInput() -> MapCamera? {
        let camera = applyPendingInputUnderCurrentMode()
        updateGestureMode(from: camera ?? storedCamera)
        return camera
    }

    private func applyPendingInputUnderCurrentMode() -> MapCamera? {
        guard !pendingGestureInput.isEmpty else { return nil }
        let input = pendingGestureInput
        pendingGestureInput = PendingGestureInput()

        var intent = gestureIntent
        if input.translation != .zero {
            intent = intent.panned(byViewTranslation: input.translation)
        }
        if let zoom = input.zoom {
            intent = intent.zoomed(to: zoom.scale, anchor: zoom.anchor, viewportSize: bounds.size)
            manipulationAnchor = zoom.anchor
        }
        if let rotation = input.rotation {
            intent = intent.rotated(by: rotation.angle, anchor: rotation.anchor, viewportSize: bounds.size)
            manipulationAnchor = rotation.anchor
        }
        gestureIntent = intent

        guard let cameraConstraints else { return intent }
        let shown: MapCamera
        if isManipulating {
            shown = cameraConstraints.manipulated(
                intent,
                anchor: manipulationAnchor ?? CGPoint(x: bounds.midX, y: bounds.midY),
                allowance: &gestureAllowance
            )
        } else {
            shown = cameraConstraints.dragged(intent, allowance: &gestureAllowance)
        }
        feedback.update(stretch: cameraConstraints.stretch(
            of: intent,
            allowance: gestureAllowance,
            includesPosition: !isManipulating
        ))
        return shown
    }

    private func updateGestureMode(from shown: MapCamera) {
        let manipulating = manipulationGestureCount > 0
        guard manipulating != isManipulating else { return }
        isManipulating = manipulating
        pickUpGesture(from: shown)
    }

    private func pickUpGesture(from shown: MapCamera) {
        gestureIntent = shown
        gestureAllowance = cameraConstraints?.allowance(for: shown) ?? MapCameraAllowance()
    }

    private func beginGesture(manipulates: Bool = false) {
        let isFirst = activeGestureCount == 0
        activeGestureCount += 1
        isHoldingEntirePlan = false
        if isFirst {
            manipulationGestureCount = 0
            isManipulating = false
            manipulationAnchor = nil
            pendingGestureInput = PendingGestureInput()
            pickUpGesture(from: storedCamera)
        }
        animator.beginTracking(from: storedCamera)
        feedback.prepare()
        if manipulates { beginManipulation() }
    }

    private func beginManipulation() {
        manipulationGestureCount += 1
        if let shown = applyPendingInputUnderCurrentMode() { commit(shown) }
        updateGestureMode(from: storedCamera)
    }

    private func endGesture(
        manipulates: Bool = false,
        flingVelocity: CGPoint? = nil,
        spin: (velocity: CGFloat, anchor: CGPoint)? = nil
    ) {
        if let flingVelocity { pendingFlingVelocity = flingVelocity }
        if let spin { pendingSpin = spin }
        if manipulates { manipulationGestureCount = max(0, manipulationGestureCount - 1) }
        activeGestureCount = max(0, activeGestureCount - 1)
        guard activeGestureCount == 0 else { return }

        if let final = applyPendingGestureInput() { commit(final) }

        let shown = storedCamera
        let velocity = pendingFlingVelocity
        pendingFlingVelocity = .zero
        let spin = pendingSpin.map {
            MapCameraSpin(
                velocity: $0.velocity,
                pivot: shown.mapPoint(fromViewPoint: $0.anchor, viewportSize: bounds.size)
            )
        }
        pendingSpin = nil

        if cameraConstraints?.isBeyondBounds(shown) == true {
            animator.returnToBounds(from: shown, viewVelocity: velocity)
        } else {
            animator.decelerate(from: shown, viewVelocity: velocity, spin: spin)
        }
    }

    private var activeTouchCount = 0

    private var isHoldingCamera = false

    private var didCatchFlightWithTouch = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        if activeTouchCount == 0 { didCatchFlightWithTouch = false }
        activeTouchCount += touches.count
        catchCameraInFlight()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        releaseTouches(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        releaseTouches(touches)
    }

    private func catchCameraInFlight() {
        guard animator.isInFreeMotion else { return }
        animator.stop()
        isHoldingCamera = true
        didCatchFlightWithTouch = true
        discardTapSequence()
        feedback.prepare()
        renderPlanIfNeeded()
    }

    private func discardTapSequence() {
        dragZoomGesture?.discardPendingTap()
        for gesture in tapGestures {
            gesture.isEnabled = false
            gesture.isEnabled = true
        }
    }

    private func releaseTouches(_ touches: Set<UITouch>) {
        activeTouchCount = max(0, activeTouchCount - touches.count)
        guard activeTouchCount == 0 else { return }

        let wasHolding = isHoldingCamera
        isHoldingCamera = false

        guard wasHolding, activeGestureCount == 0 else { return }
        if cameraConstraints?.isBeyondBounds(storedCamera) == true {
            animator.returnToBounds(from: storedCamera)
        } else {
            animator.settle(from: storedCamera)
        }
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            panTouchCount = gesture.numberOfTouches
            beginGesture()

        case .changed:
            if gesture.numberOfTouches != panTouchCount {
                panTouchCount = gesture.numberOfTouches
                gesture.setTranslation(.zero, in: self)
                return
            }
            let translation = gesture.translation(in: self)
            pendingGestureInput.translation.x += translation.x
            pendingGestureInput.translation.y += translation.y
            gesture.setTranslation(.zero, in: self)

        case .ended:
            panTouchCount = 0
            endGesture(flingVelocity: gesture.velocity(in: self))

        case .cancelled, .failed:
            panTouchCount = 0
            endGesture()

        default:
            break
        }
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        switch gesture.state {
        case .began:
            beginGesture(manipulates: true)
            pinchInitialScale = gestureIntent.scale
            gesture.scale = 1

        case .changed:
            pendingGestureInput.zoom = (
                scale: pinchInitialScale * gesture.scale,
                anchor: gesture.location(in: self)
            )

        case .ended, .cancelled, .failed:
            endGesture(manipulates: true)

        default:
            break
        }
    }

    private static let rotationEngageAngle: CGFloat = .pi / 18

    private static let maximumSpinVelocity: CGFloat = 2 * .pi

    private static let spinFreshness: CFTimeInterval = 0.05

    @objc private func handleRotation(_ gesture: UIRotationGestureRecognizer) {
        switch gesture.state {
        case .began:
            beginGesture()
            isRotationEngaged = false

        case .changed:
            guard isRotationEngaged else {
                guard abs(gesture.rotation) >= Self.rotationEngageAngle else { return }
                isRotationEngaged = true
                beginManipulation()
                gesture.rotation = 0
                return
            }
            rotationAnchor = gesture.location(in: self)
            lastRotationTime = CACurrentMediaTime()
            pendingGestureInput.rotation = (
                angle: (pendingGestureInput.rotation?.angle ?? 0) + gesture.rotation,
                anchor: rotationAnchor
            )
            gesture.rotation = 0

        case .ended:
            let velocity = gesture.velocity
            let isFresh = CACurrentMediaTime() - lastRotationTime <= Self.spinFreshness
            let spin: (velocity: CGFloat, anchor: CGPoint)?
            if isRotationEngaged, isFresh, velocity.isFinite {
                let limit = Self.maximumSpinVelocity
                spin = (velocity: min(max(velocity, -limit), limit), anchor: rotationAnchor)
            } else {
                spin = nil
            }
            let wasEngaged = isRotationEngaged
            isRotationEngaged = false
            endGesture(manipulates: wasEngaged, spin: spin)

        case .cancelled, .failed:
            let wasEngaged = isRotationEngaged
            isRotationEngaged = false
            endGesture(manipulates: wasEngaged)

        default:
            break
        }
    }

    @objc private func handleDragZoom(_ gesture: DoubleTapDragGestureRecognizer) {
        switch gesture.state {
        case .began:
            beginGesture(manipulates: true)
            dragZoomInitialScale = gestureIntent.scale

        case .changed:
            let factor = exp(-gesture.verticalTranslation / 450)
            pendingGestureInput.zoom = (
                scale: dragZoomInitialScale * factor,
                anchor: gesture.anchor
            )

        case .ended, .cancelled, .failed:
            endGesture(manipulates: true)

        default:
            break
        }
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        zoom(by: 2, around: gesture.location(in: self))
    }

    @objc private func handleTwoFingerTap(_ gesture: UITapGestureRecognizer) {
        zoom(by: 0.5, around: gesture.location(in: self))
    }

    private func zoom(by factor: CGFloat, around anchor: CGPoint) {
        guard activeGestureCount == 0, let cameraConstraints else { return }
        let target = storedCamera.zoomed(
            to: storedCamera.scale * factor,
            anchor: anchor,
            viewportSize: bounds.size
        )
        isHoldingEntirePlan = false
        animator.fly(from: storedCamera, to: cameraConstraints.settled(target))
    }

    @objc private func handleSingleTap(_ gesture: UITapGestureRecognizer) {
        guard !didCatchFlightWithTouch else { return }

        let mapPoint = storedCamera.mapPoint(
            fromViewPoint: gesture.location(in: self),
            viewportSize: bounds.size
        )
        delegate?.campusCanvasView(self, didTapAt: mapPoint)
    }

    func yield(to gesture: UIGestureRecognizer) {
        addGestureRecognizer(gesture)
        panGesture?.require(toFail: gesture)
    }

    func setPin(_ key: CanvasPin, style: MapPinView.Style, at mapPoint: MapPoint) {
        if let existing = pins[key] {
            let moved = existing.mapPoint != mapPoint
            existing.mapPoint = mapPoint
            existing.style = style
            layoutPins()
            if moved { existing.playDropAnimation() }
            return
        }

        let pin = MapPinView(style: style, mapPoint: mapPoint)
        pins[key] = pin
        addSubview(pin)
        layoutPins()
        pin.playDropAnimation()
    }

    func removePin(_ key: CanvasPin) {
        guard let pin = pins[key] else { return }
        pins[key] = nil
        UIView.animate(withDuration: 0.2) {
            pin.alpha = 0
            pin.transform = CGAffineTransform(scaleX: 0.5, y: 0.5)
        } completion: { _ in
            pin.removeFromSuperview()
        }
    }

    private func layoutPins() {
        for pin in pins.values {
            pin.center = camera.point(fromMap: pin.mapPoint, viewportSize: bounds.size)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        planLayers.forEach { $0.updateContentsScale(displayScale) }

        if bounds.size != lastLaidOutSize {
            lastLaidOutSize = bounds.size
            invalidateConstraints()
        }

        if !hasPositionedCamera, contentBounds != nil, bounds.width > 0, bounds.height > 0 {
            hasPositionedCamera = true
            showEntirePlan(animated: false)
        }

        planLayers.forEach { $0.apply(camera: storedCamera, viewportSize: bounds.size) }
        renderPlanIfNeeded()

        if overlayLayer.frame != bounds {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            overlayLayer.frame = bounds
            CATransaction.commit()
        }

        layoutPins()
    }

    override func setNeedsDisplay() {
        super.setNeedsDisplay()
        overlayLayer.refresh()
    }

    private func observeAppearanceChanges() {
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: CampusCanvasView, _) in
            if let plan = view.plan {
                view.resolvedPlan = plan.resolved(for: view.traitCollection)
                view.activePlanLayer.clearContent()
                if let resolved = view.resolvedPlan {
                    view.renderPlan(resolved, for: view.storedCamera, includeBase: true) { base, detail in
                        view.fill(view.activePlanLayer, base: base, detail: detail)
                    }
                }
            }
            view.overlayLayer.traits = view.traitCollection
        }
    }
}

extension CampusCanvasView: UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        let candidates: [UIGestureRecognizer?] = [panGesture, pinchGesture, rotationGesture]
        let continuous = candidates.compactMap { $0 }
        return continuous.contains { $0 === gestureRecognizer }
            && continuous.contains { $0 === otherGestureRecognizer }
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer === panGesture && otherGestureRecognizer === dragZoomGesture
    }
}
