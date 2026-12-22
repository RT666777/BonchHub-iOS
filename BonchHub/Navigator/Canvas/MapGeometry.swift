import CoreGraphics
#if canImport(UIKit)
import UIKit
#endif

typealias MapPoint = CGPoint

struct MapCamera: Equatable {
    var center: MapPoint
    var scale: CGFloat
    var rotation: CGFloat

    static let `default` = MapCamera(center: .zero, scale: 1)

    init(center: MapPoint, scale: CGFloat, rotation: CGFloat = 0) {
        self.center = center
        self.scale = min(max(scale, 0.001), 64)
        self.rotation = rotation.isFinite ? rotation : 0
    }

    init(
        placing mapPoint: MapPoint,
        at viewPoint: CGPoint,
        viewportSize: CGSize,
        scale: CGFloat,
        rotation: CGFloat
    ) {
        self.init(center: mapPoint, scale: scale, rotation: rotation)
        let offset = mapOffset(fromViewOffset: CGVector(
            dx: viewPoint.x - viewportSize.width / 2,
            dy: viewPoint.y - viewportSize.height / 2
        ))
        center = MapPoint(x: mapPoint.x - offset.dx, y: mapPoint.y - offset.dy)
    }

    var logScale: CGFloat {
        get { log(scale) }
        set { scale = exp(newValue) }
    }

    init(center: MapPoint, logScale: CGFloat, rotation: CGFloat) {
        self.init(center: center, scale: exp(logScale), rotation: rotation)
    }

    private var rotationComponents: (cos: CGFloat, sin: CGFloat) {
        guard rotation != 0 else { return (1, 0) }
        func exact(_ value: CGFloat) -> CGFloat {
            if abs(value) < Self.uprightTolerance { return 0 }
            if abs(abs(value) - 1) < Self.uprightTolerance { return value > 0 ? 1 : -1 }
            return value
        }
        return (exact(cos(rotation)), exact(sin(rotation)))
    }

    var rotationTransform: CGAffineTransform {
        let components = rotationComponents
        return CGAffineTransform(
            a: components.cos,
            b: components.sin,
            c: -components.sin,
            d: components.cos,
            tx: 0,
            ty: 0
        )
    }

    var isAxisAligned: Bool {
        let components = rotationComponents
        return components.cos == 0 || components.sin == 0
    }

    var isUpright: Bool { Self.isUpright(rotation) }

    var normalizedRotation: CGFloat { Self.normalizedRotation(rotation) }

    static let uprightTolerance: CGFloat = 1e-9

    static func normalizedRotation(_ rotation: CGFloat) -> CGFloat {
        let wrapped = rotation.remainder(dividingBy: 2 * .pi)
        return wrapped <= -.pi ? wrapped + 2 * .pi : wrapped
    }

    static func isUpright(_ rotation: CGFloat) -> Bool {
        abs(normalizedRotation(rotation)) < uprightTolerance
    }

    static func uprightRotation(nearest rotation: CGFloat) -> CGFloat {
        let deviation = normalizedRotation(rotation)
        if deviation > .pi - 1e-3 { return rotation - deviation + 2 * .pi }
        return rotation - deviation
    }

    func point(fromMap mapPoint: MapPoint, viewportSize: CGSize) -> CGPoint {
        let offset = viewOffset(fromMapOffset: CGVector(dx: mapPoint.x - center.x, dy: mapPoint.y - center.y))
        return CGPoint(
            x: offset.dx + viewportSize.width / 2,
            y: offset.dy + viewportSize.height / 2
        )
    }

    func mapPoint(fromViewPoint viewPoint: CGPoint, viewportSize: CGSize) -> MapPoint {
        let offset = mapOffset(fromViewOffset: CGVector(
            dx: viewPoint.x - viewportSize.width / 2,
            dy: viewPoint.y - viewportSize.height / 2
        ))
        return MapPoint(x: offset.dx + center.x, y: offset.dy + center.y)
    }

    func viewOffset(fromMapOffset offset: CGVector) -> CGVector {
        let components = rotationComponents
        let dx = offset.dx * scale
        let dy = offset.dy * scale
        return CGVector(
            dx: dx * components.cos - dy * components.sin,
            dy: dx * components.sin + dy * components.cos
        )
    }

    func mapOffset(fromViewOffset offset: CGVector) -> CGVector {
        let components = rotationComponents
        return CGVector(
            dx: (offset.dx * components.cos + offset.dy * components.sin) / scale,
            dy: (offset.dy * components.cos - offset.dx * components.sin) / scale
        )
    }

    func mapExtent(ofViewSize size: CGSize) -> CGSize {
        let components = rotationComponents
        let cos = abs(components.cos)
        let sin = abs(components.sin)
        return CGSize(
            width: (cos * size.width + sin * size.height) / scale,
            height: (sin * size.width + cos * size.height) / scale
        )
    }

    func viewExtent(ofMapSize size: CGSize) -> CGSize {
        let components = rotationComponents
        let cos = abs(components.cos)
        let sin = abs(components.sin)
        return CGSize(
            width: (cos * size.width + sin * size.height) * scale,
            height: (sin * size.width + cos * size.height) * scale
        )
    }

    func visibleMapRect(viewportSize: CGSize) -> CGRect {
        let extent = mapExtent(ofViewSize: viewportSize)
        return CGRect(
            x: center.x - extent.width / 2,
            y: center.y - extent.height / 2,
            width: extent.width,
            height: extent.height
        )
    }

    func zoomed(to newScale: CGFloat, anchor: CGPoint, viewportSize: CGSize) -> MapCamera {
        MapCamera(
            placing: mapPoint(fromViewPoint: anchor, viewportSize: viewportSize),
            at: anchor,
            viewportSize: viewportSize,
            scale: newScale,
            rotation: rotation
        )
    }

    func panned(byViewTranslation translation: CGPoint) -> MapCamera {
        let offset = mapOffset(fromViewOffset: CGVector(dx: translation.x, dy: translation.y))
        return MapCamera(
            center: MapPoint(x: center.x - offset.dx, y: center.y - offset.dy),
            scale: scale,
            rotation: rotation
        )
    }

    func rotated(by angle: CGFloat, around pivot: MapPoint) -> MapCamera {
        let turnCos = cos(-angle)
        let turnSin = sin(-angle)
        let dx = center.x - pivot.x
        let dy = center.y - pivot.y
        return MapCamera(
            center: MapPoint(
                x: pivot.x + dx * turnCos - dy * turnSin,
                y: pivot.y + dx * turnSin + dy * turnCos
            ),
            scale: scale,
            rotation: rotation + angle
        )
    }

    func rotated(by angle: CGFloat, anchor: CGPoint, viewportSize: CGSize) -> MapCamera {
        rotated(by: angle, around: mapPoint(fromViewPoint: anchor, viewportSize: viewportSize))
    }
}

struct MapCameraConstraints: Equatable {
    let contentBounds: CGRect
    let viewportSize: CGSize
    let insets: UIEdgeInsets

    let freeRect: CGRect

    let centeringRect: CGRect

    let fitScale: CGFloat

    static let maximumScale: CGFloat = 12

    private static let fitPadding: CGFloat = 16

    init(contentBounds: CGRect, viewportSize: CGSize, insets: UIEdgeInsets) {
        self.contentBounds = contentBounds
        self.viewportSize = viewportSize
        self.insets = insets

        let inset = CGRect(origin: .zero, size: viewportSize).inset(by: insets)
        let free = (inset.width > 1 && inset.height > 1)
            ? inset
            : CGRect(origin: .zero, size: viewportSize)
        freeRect = free

        let sideInset = min(insets.left, insets.right)
        let symmetric = CGRect(origin: .zero, size: viewportSize)
            .inset(by: UIEdgeInsets(top: 0, left: sideInset, bottom: 0, right: sideInset))
        centeringRect = symmetric.width > 1
            ? CGRect(x: symmetric.minX, y: free.minY, width: symmetric.width, height: free.height)
            : free

        if contentBounds.width > 0, contentBounds.height > 0, free.width > 0, free.height > 0 {
            let padding = Self.fitPadding
            let availableWidth = max(free.width - padding * 2, 1)
            let availableHeight = max(free.height - padding * 2, 1)
            fitScale = min(
                min(availableWidth / contentBounds.width, availableHeight / contentBounds.height),
                Self.maximumScale
            )
        } else {
            fitScale = 1
        }
    }

    var scaleRange: ClosedRange<CGFloat> {
        fitScale...max(fitScale, Self.maximumScale)
    }

    var logScaleRange: ClosedRange<CGFloat> {
        log(scaleRange.lowerBound)...log(scaleRange.upperBound)
    }

    private static let focusSpanMeters: CGFloat = 20

    var focusScale: CGFloat {
        let span = MapMetrics.units(fromMeters: Self.focusSpanMeters)
        guard span > 0, freeRect.width > 0, freeRect.height > 0 else { return scaleRange.upperBound }
        let scale = min(freeRect.width, freeRect.height) / span
        return min(max(scale, scaleRange.lowerBound), scaleRange.upperBound)
    }

    var focusPoint: CGPoint {
        CGPoint(x: centeringRect.midX, y: centeringRect.midY)
    }

    func fitCamera(rotation: CGFloat) -> MapCamera {
        camera(
            centeringMapPoint: MapPoint(x: contentBounds.midX, y: contentBounds.midY),
            scale: fitScale,
            rotation: rotation
        )
    }

    func camera(centeringMapPoint mapPoint: MapPoint, scale: CGFloat, rotation: CGFloat) -> MapCamera {
        let resolved = min(max(scale, scaleRange.lowerBound), scaleRange.upperBound)
        return MapCamera(
            placing: mapPoint,
            at: focusPoint,
            viewportSize: viewportSize,
            scale: resolved,
            rotation: rotation
        )
    }

    func centerLimits(atScale scale: CGFloat, rotation: CGFloat) -> CGRect {
        guard contentBounds.width > 0, contentBounds.height > 0, scale > 0 else {
            return CGRect(origin: contentBounds.origin, size: .zero)
        }

        let probe = MapCamera(center: .zero, scale: scale, rotation: rotation)
        let freeExtent = probe.mapExtent(ofViewSize: freeRect.size)
        let halfWidth = freeExtent.width / 2
        let halfHeight = freeExtent.height / 2

        func range(half: CGFloat, minimum: CGFloat, maximum: CGFloat) -> (lower: CGFloat, upper: CGFloat, slack: CGFloat) {
            let lower = minimum + half
            let upper = maximum - half
            guard lower > upper else { return (lower, upper, upper - lower) }
            let middle = (minimum + maximum) / 2
            return (middle, middle, 0)
        }

        let x = range(half: halfWidth, minimum: contentBounds.minX, maximum: contentBounds.maxX)
        let y = range(half: halfHeight, minimum: contentBounds.minY, maximum: contentBounds.maxY)

        let slack = probe.viewExtent(ofMapSize: CGSize(width: x.slack, height: y.slack))
        let reference = CGPoint(
            x: Self.referenceCenter(collapsed: centeringRect.midX, free: freeRect.midX, slack: slack.width),
            y: Self.referenceCenter(collapsed: centeringRect.midY, free: freeRect.midY, slack: slack.height)
        )

        let offset = probe.mapOffset(fromViewOffset: CGVector(
            dx: reference.x - viewportSize.width / 2,
            dy: reference.y - viewportSize.height / 2
        ))

        return CGRect(
            x: x.lower - offset.dx,
            y: y.lower - offset.dy,
            width: x.upper - x.lower,
            height: y.upper - y.lower
        )
    }

    private static func referenceCenter(collapsed: CGFloat, free: CGFloat, slack: CGFloat) -> CGFloat {
        let distance = free - collapsed
        guard distance != 0 else { return free }

        let transition = abs(distance) * 4
        let progress = min(max(slack / transition, 0), 1)
        let eased = progress * progress * (3 - 2 * progress)
        return collapsed + distance * eased
    }

    static let uprightSnapAngle: CGFloat = .pi / 30

    func clamped(_ camera: MapCamera) -> MapCamera {
        let scale = min(max(camera.scale, scaleRange.lowerBound), scaleRange.upperBound)
        let limits = centerLimits(atScale: scale, rotation: camera.rotation)
        return MapCamera(
            center: MapPoint(
                x: min(max(camera.center.x, limits.minX), limits.maxX),
                y: min(max(camera.center.y, limits.minY), limits.maxY)
            ),
            scale: scale,
            rotation: camera.rotation
        )
    }

    func settled(_ camera: MapCamera) -> MapCamera {
        guard let deviation = Self.snappableDeviation(of: camera) else { return clamped(camera) }
        return clamped(camera.rotated(by: -deviation, anchor: focusPoint, viewportSize: viewportSize))
    }

    func needsSettling(_ camera: MapCamera) -> Bool {
        isBeyondBounds(camera) || Self.snappableDeviation(of: camera) != nil
    }

    private static func snappableDeviation(of camera: MapCamera) -> CGFloat? {
        let deviation = camera.normalizedRotation
        guard abs(deviation) >= MapCamera.uprightTolerance, abs(deviation) < uprightSnapAngle else { return nil }
        return deviation
    }

    func rubberBanded(_ camera: MapCamera) -> MapCamera {
        let scale = shownScale(of: camera)
        let limits = shownCenterLimits(for: camera)
        let freeExtent = MapCamera(center: .zero, scale: scale, rotation: camera.rotation)
            .mapExtent(ofViewSize: freeRect.size)

        return MapCamera(
            center: MapPoint(
                x: Self.rubberBand(
                    camera.center.x,
                    lower: limits.minX,
                    upper: limits.maxX,
                    dimension: freeExtent.width
                ),
                y: Self.rubberBand(
                    camera.center.y,
                    lower: limits.minY,
                    upper: limits.maxY,
                    dimension: freeExtent.height
                )
            ),
            scale: scale,
            rotation: camera.rotation
        )
    }

    private func shownScale(of camera: MapCamera) -> CGFloat {
        let logRange = logScaleRange
        return exp(Self.rubberBand(
            camera.logScale,
            lower: logRange.lowerBound,
            upper: logRange.upperBound,
            dimension: Self.scaleRubberBandDimension
        ))
    }

    private static let scaleRubberBandDimension: CGFloat = log(2) * 2

    private func shownCenterLimits(for camera: MapCamera) -> CGRect {
        let scale = shownScale(of: camera)
        return centerLimits(
            atScale: min(max(scale, scaleRange.lowerBound), scaleRange.upperBound),
            rotation: camera.rotation
        )
    }

    private func centerLimits(forShown camera: MapCamera) -> CGRect {
        centerLimits(
            atScale: min(max(camera.scale, scaleRange.lowerBound), scaleRange.upperBound),
            rotation: camera.rotation
        )
    }

    func allowance(for shown: MapCamera) -> MapCameraAllowance {
        let limits = centerLimits(forShown: shown)
        let logRange = logScaleRange
        return MapCameraAllowance(
            position: CGVector(
                dx: (shown.center.x - min(max(shown.center.x, limits.minX), limits.maxX)) * shown.scale,
                dy: (shown.center.y - min(max(shown.center.y, limits.minY), limits.maxY)) * shown.scale
            ),
            logScale: shown.logScale - min(max(shown.logScale, logRange.lowerBound), logRange.upperBound)
        )
    }

    func dragged(_ intent: MapCamera, allowance: inout MapCameraAllowance) -> MapCamera {
        let logScale = shownLogScale(of: intent, allowance: &allowance.logScale)
        let scale = exp(logScale)
        let limits = centerLimits(
            atScale: min(max(scale, scaleRange.lowerBound), scaleRange.upperBound),
            rotation: intent.rotation
        )
        let freeExtent = MapCamera(center: .zero, scale: scale, rotation: intent.rotation)
            .mapExtent(ofViewSize: freeRect.size)
        func band(_ value: CGFloat, lower: CGFloat, upper: CGFloat, dimension: CGFloat, allowance: inout CGFloat) -> CGFloat {
            let range = Self.extended(lower: lower, upper: upper, value: value, allowance: &allowance, unit: scale)
            return Self.rubberBand(value, lower: range.lower, upper: range.upper, dimension: dimension)
        }
        return MapCamera(
            center: MapPoint(
                x: band(intent.center.x, lower: limits.minX, upper: limits.maxX,
                        dimension: freeExtent.width, allowance: &allowance.position.dx),
                y: band(intent.center.y, lower: limits.minY, upper: limits.maxY,
                        dimension: freeExtent.height, allowance: &allowance.position.dy)
            ),
            scale: scale,
            rotation: intent.rotation
        )
    }

    func manipulated(_ intent: MapCamera, anchor: CGPoint, allowance: inout MapCameraAllowance) -> MapCamera {
        let logScale = shownLogScale(of: intent, allowance: &allowance.logScale)
        guard logScale != intent.logScale else { return intent }
        return intent.zoomed(to: exp(logScale), anchor: anchor, viewportSize: viewportSize)
    }

    func stretch(
        of intent: MapCamera,
        allowance: MapCameraAllowance = MapCameraAllowance(),
        includesPosition: Bool = true
    ) -> (position: CGFloat, zoom: CGFloat) {
        var allowance = allowance
        let logRange = Self.extended(
            lower: logScaleRange.lowerBound,
            upper: logScaleRange.upperBound,
            value: intent.logScale,
            allowance: &allowance.logScale,
            unit: 1
        )
        let zoom = max(logRange.lower - intent.logScale, intent.logScale - logRange.upper, 0)
        guard includesPosition else { return (0, zoom) }

        let limits = shownCenterLimits(for: intent)
        func beyond(_ value: CGFloat, lower: CGFloat, upper: CGFloat, allowance: inout CGFloat) -> CGFloat {
            let range = Self.extended(lower: lower, upper: upper, value: value, allowance: &allowance, unit: intent.scale)
            return max(range.lower - value, value - range.upper, 0) * intent.scale
        }
        let position = hypot(
            beyond(intent.center.x, lower: limits.minX, upper: limits.maxX, allowance: &allowance.position.dx),
            beyond(intent.center.y, lower: limits.minY, upper: limits.maxY, allowance: &allowance.position.dy)
        )
        return (position, zoom)
    }

    private func shownLogScale(of intent: MapCamera, allowance: inout CGFloat) -> CGFloat {
        let range = Self.extended(
            lower: logScaleRange.lowerBound,
            upper: logScaleRange.upperBound,
            value: intent.logScale,
            allowance: &allowance,
            unit: 1
        )
        return Self.rubberBand(
            intent.logScale,
            lower: range.lower,
            upper: range.upper,
            dimension: Self.scaleRubberBandDimension
        )
    }

    private static func extended(
        lower: CGFloat,
        upper: CGFloat,
        value: CGFloat,
        allowance: inout CGFloat,
        unit: CGFloat
    ) -> (lower: CGFloat, upper: CGFloat) {
        if allowance > 0 {
            allowance = min(allowance, max((value - upper) * unit, 0))
        } else if allowance < 0 {
            allowance = max(allowance, min((value - lower) * unit, 0))
        }
        return (lower + min(allowance, 0) / unit, upper + max(allowance, 0) / unit)
    }

    func overshoot(_ camera: MapCamera) -> CGVector {
        let target = clamped(camera)
        return camera.viewOffset(fromMapOffset: CGVector(
            dx: camera.center.x - target.center.x,
            dy: camera.center.y - target.center.y
        ))
    }

    func isBeyondBounds(_ camera: MapCamera) -> Bool {
        let overshoot = overshoot(camera)
        if abs(overshoot.dx) > 0.5 || abs(overshoot.dy) > 0.5 { return true }
        let logRange = logScaleRange
        return camera.logScale < logRange.lowerBound - 0.002
            || camera.logScale > logRange.upperBound + 0.002
    }

    static func rubberBand(
        _ value: CGFloat,
        lower: CGFloat,
        upper: CGFloat,
        dimension: CGFloat
    ) -> CGFloat {
        let constant = rubberBandConstant
        guard dimension > 0, lower.isFinite, upper.isFinite else {
            return min(max(value, lower), upper)
        }

        func damped(_ overshoot: CGFloat) -> CGFloat {
            (overshoot * dimension * constant) / (dimension + constant * overshoot)
        }

        if value < lower { return lower - damped(lower - value) }
        if value > upper { return upper + damped(value - upper) }
        return value
    }

    private static let rubberBandConstant: CGFloat = 0.55
}

struct MapCameraAllowance: Equatable {
    var position: CGVector = .zero
    var logScale: CGFloat = 0
}
