import UIKit

final class RouteRenderer: CanvasRenderer {
    var route: Route? {
        didSet { rebuildSegments() }
    }

    var visibleFloor: Floor = .first

    private var progress: CGFloat = 1

    private var segmentsByFloor: [Floor: [RouteSegment]] = [:]
    private var symbolCache: [String: UIImage] = [:]

    private let lineWidth: CGFloat = 6
    private let casingWidth: CGFloat = 10

    private var revealLink: CADisplayLink?
    private var revealStart: CFTimeInterval = 0
    private var revealDuration: TimeInterval = 0
    private var requestRedraw: (() -> Void)?

    deinit {
        revealLink?.invalidate()
    }

    private func rebuildSegments() {
        segmentsByFloor = Dictionary(grouping: route?.segments ?? [], by: \.floor)
    }

    func animateReveal(duration: TimeInterval = 0.5, redraw: @escaping () -> Void) {
        revealLink?.invalidate()
        requestRedraw = redraw

        guard !UIAccessibility.isReduceMotionEnabled else {
            progress = 1
            redraw()
            return
        }

        revealDuration = duration
        revealStart = CACurrentMediaTime()
        progress = 0

        let proxy = DisplayLinkProxy { [weak self] link in
            guard let self else {
                link.invalidate()
                return
            }
            self.stepReveal()
        }
        let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        revealLink = link
    }

    private func stepReveal() {
        let elapsed = CACurrentMediaTime() - revealStart
        let raw = revealDuration > 0 ? min(elapsed / revealDuration, 1) : 1
        progress = CGFloat(
            raw < 0.5 ? 4 * raw * raw * raw : 1 - pow(-2 * raw + 2, 3) / 2
        )

        if raw >= 1 {
            revealLink?.invalidate()
            revealLink = nil
        }
        requestRedraw?()
    }

    var hasContent: Bool {
        !(segmentsByFloor[visibleFloor]?.isEmpty ?? true)
    }

    func draw(in context: CanvasRenderContext) {
        guard let segments = segmentsByFloor[visibleFloor], !segments.isEmpty else { return }

        let cgContext = context.cgContext
        let accent = UIColor.systemBlue.resolvedColor(with: context.traitCollection)
        let casing = UIColor.systemBackground.resolvedColor(with: context.traitCollection)

        cgContext.saveGState()
        cgContext.setLineCap(.round)
        cgContext.setLineJoin(.round)

        for segment in segments {
            let points = segment.points.map(context.viewPoint(for:))
            guard points.count > 1 else { continue }

            let legs = trimmedLegs(of: points, outdoor: segment.outdoorLegs, progress: progress)

            cgContext.setStrokeColor(casing.cgColor)
            cgContext.setLineWidth(casingWidth)
            cgContext.setLineDash(phase: 0, lengths: [])
            for leg in legs {
                cgContext.addLines(between: leg.points)
                cgContext.strokePath()
            }

            cgContext.setStrokeColor(accent.cgColor)
            cgContext.setLineWidth(lineWidth)
            for leg in legs {
                cgContext.setLineDash(phase: 0, lengths: leg.isOutdoor ? [0.1, lineWidth * 2] : [])
                cgContext.addLines(between: leg.points)
                cgContext.strokePath()
            }
        }
        cgContext.setLineDash(phase: 0, lengths: [])

        drawTerminals(segments: segments, accent: accent, casing: casing, in: context)
        cgContext.restoreGState()
    }

    private func trimmedLegs(
        of points: [CGPoint],
        outdoor: IndexSet,
        progress: CGFloat
    ) -> [(points: [CGPoint], isOutdoor: Bool)] {
        let total = PolylineTrimmer.length(of: points)
        var remaining = total * min(max(progress, 0), 1)
        var legs: [(points: [CGPoint], isOutdoor: Bool)] = []

        for index in 0..<(points.count - 1) where remaining > 0 {
            let start = points[index]
            var end = points[index + 1]
            let length = hypot(end.x - start.x, end.y - start.y)
            if length > remaining, length > 0 {
                let ratio = remaining / length
                end = CGPoint(x: start.x + (end.x - start.x) * ratio, y: start.y + (end.y - start.y) * ratio)
            }
            remaining -= length

            let isOutdoor = outdoor.contains(index)
            if let last = legs.last, last.isOutdoor == isOutdoor {
                legs[legs.count - 1].points.append(end)
            } else {
                legs.append(([start, end], isOutdoor))
            }
        }
        return legs
    }

    private func drawTerminals(
        segments: [RouteSegment],
        accent: UIColor,
        casing: UIColor,
        in context: CanvasRenderContext
    ) {
        let appearance = min(max((progress - 0.8) / 0.2, 0), 1)

        for segment in segments {
            guard let first = segment.points.first, let last = segment.points.last else { continue }
            drawStartDot(at: context.viewPoint(for: first), accent: accent, casing: casing, in: context)

            guard appearance > 0 else { continue }
            switch segment.exit {
            case .arrival:
                break
            case .stairs:
                drawTransition(at: context.viewPoint(for: last), symbol: "stairs",
                               accent: accent, scale: appearance, in: context)
            case .elevator:
                drawTransition(at: context.viewPoint(for: last), symbol: "arrow.up.arrow.down",
                               accent: accent, scale: appearance, in: context)
            }
        }
    }

    private func drawStartDot(at point: CGPoint, accent: UIColor, casing: UIColor, in context: CanvasRenderContext) {
        let radius: CGFloat = 7
        let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        let cgContext = context.cgContext
        cgContext.setFillColor(casing.cgColor)
        cgContext.fillEllipse(in: rect)
        cgContext.setStrokeColor(accent.cgColor)
        cgContext.setLineWidth(3)
        cgContext.strokeEllipse(in: rect)
    }

    private func drawTransition(at point: CGPoint, symbol: String, accent: UIColor, scale: CGFloat, in context: CanvasRenderContext) {
        let radius: CGFloat = 13 * scale
        let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        let cgContext = context.cgContext
        cgContext.saveGState()
        cgContext.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: UIColor.black.withAlphaComponent(0.25).cgColor)
        cgContext.setFillColor(accent.cgColor)
        cgContext.fillEllipse(in: rect)
        cgContext.restoreGState()
        cgContext.setStrokeColor(UIColor.white.cgColor)
        cgContext.setLineWidth(2)
        cgContext.strokeEllipse(in: rect.insetBy(dx: 1, dy: 1))

        guard scale > 0.6, let image = image(for: symbol) else { return }
        UIGraphicsPushContext(cgContext)
        image.draw(in: CGRect(
            x: point.x - image.size.width / 2,
            y: point.y - image.size.height / 2,
            width: image.size.width,
            height: image.size.height
        ))
        UIGraphicsPopContext()
    }

    private func image(for symbol: String) -> UIImage? {
        if let cached = symbolCache[symbol] { return cached }
        let image = PlaceStyle.symbol(symbol, configuration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold))?
            .withTintColor(.white, renderingMode: .alwaysOriginal)
        symbolCache[symbol] = image
        return image
    }
}
