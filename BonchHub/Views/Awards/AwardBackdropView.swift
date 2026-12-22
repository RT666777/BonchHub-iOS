import UIKit

final class AwardBackdropView: UIView {
    nonisolated enum Placement: Sendable {
        case tile
        case header
    }

    var areEffectsActive = true {
        didSet {
            guard areEffectsActive != oldValue else { return }
            updateEffects()
        }
    }

    var ringCornerRadius: CGFloat = 0 {
        didSet {
            guard ringCornerRadius != oldValue else { return }
            setNeedsLayout()
        }
    }

    private let gradientLayer = CAGradientLayer()
    private let patternLayer = CALayer()
    private let ringLayer = CAShapeLayer()
    private var sparklesLayer: CAEmitterLayer?

    private var tier: AwardTier?
    private var backdrop: AwardBackdrop?
    private var placement: Placement = .tile
    private var renderedPatternKey: String?
    private var patternTask: Task<Void, Never>?
    private var sizedSparklesFor: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false

        gradientLayer.type = .radial
        gradientLayer.startPoint = CGPoint(x: 0.5, y: 0.45)
        gradientLayer.endPoint = CGPoint(x: 1.15, y: 1.1)
        layer.addSublayer(gradientLayer)

        patternLayer.contentsGravity = .resize
        layer.addSublayer(patternLayer)

        ringLayer.fillColor = nil
        ringLayer.lineWidth = 1.5
        layer.addSublayer(ringLayer)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(reduceMotionDidChange),
            name: UIAccessibility.reduceMotionStatusDidChangeNotification,
            object: nil
        )
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.applyColors()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(tier: AwardTier, backdrop: AwardBackdrop?, placement: Placement) {
        let isSameLook = self.backdrop == backdrop
            && self.tier == tier
            && self.placement == placement
        self.tier = tier
        self.backdrop = backdrop
        self.placement = placement
        guard !isSameLook else { return }

        renderedPatternKey = nil
        applyColors()
        setNeedsLayout()
        updateEffects()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradientLayer.frame = bounds
        patternLayer.frame = bounds
        ringLayer.frame = bounds
        let inset = ringLayer.lineWidth / 2
        ringLayer.path = UIBezierPath(
            roundedRect: bounds.insetBy(dx: inset, dy: inset),
            cornerRadius: max(0, ringCornerRadius - inset)
        ).cgPath
        if let sparklesLayer {
            sparklesLayer.frame = bounds
            sparklesLayer.emitterPosition = CGPoint(x: bounds.midX, y: bounds.midY)
            sparklesLayer.emitterSize = bounds.size
            if sparklesLayer.emitterCells == nil || sizedSparklesFor != bounds.size {
                sizedSparklesFor = bounds.size
                sparklesLayer.emitterCells = [Self.makeSparkleCell(for: bounds.size)]
            }
        }
        CATransaction.commit()
        renderPatternIfNeeded()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateEffects()
    }

    private func applyColors() {
        guard let tier else { return }
        let traits = traitCollection

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let backdrop {
            gradientLayer.colors = [
                UIColor(rgb: backdrop.centerColor).cgColor,
                UIColor(rgb: backdrop.edgeColor).cgColor,
            ]
            patternLayer.isHidden = false
        } else {
            let (center, edge) = neutralColors(for: placement)
            gradientLayer.colors = [
                center.resolvedColor(with: traits).cgColor,
                edge.resolvedColor(with: traits).cgColor,
            ]
            patternLayer.isHidden = true
        }

        let showsRing = tier == .legendary && placement == .tile
        ringLayer.isHidden = !showsRing
        ringLayer.strokeColor = UIColor.white.withAlphaComponent(0.55).cgColor
        CATransaction.commit()
    }

    private func neutralColors(for placement: Placement) -> (UIColor, UIColor) {
        switch placement {
        case .tile:
            return (.secondarySystemGroupedBackground, .secondarySystemGroupedBackground)
        case .header:
            if #available(iOS 26.0, *) {
                return (.tertiarySystemFill, .clear)
            }
            return (.secondarySystemGroupedBackground, .tertiarySystemFill)
        }
    }

    private func renderPatternIfNeeded() {
        guard let backdrop, bounds.width > 1, bounds.height > 1 else {
            patternLayer.contents = nil
            return
        }
        let scale = window?.screen.scale ?? traitCollection.displayScale
        let key = AwardPatternRenderer.cacheKey(backdrop: backdrop, size: bounds.size, scale: scale, placement: placement)
        guard key != renderedPatternKey else { return }
        renderedPatternKey = key
        patternTask?.cancel()

        if let cached = AwardPatternRenderer.cachedImage(forKey: key) {
            patternLayer.contents = cached.cgImage
            return
        }
        patternLayer.contents = nil
        let size = bounds.size
        let placement = placement
        patternTask = Task { [weak self] in
            let image = await AwardPatternRenderer.render(backdrop: backdrop, size: size, scale: scale, placement: placement)
            AwardPatternRenderer.store(image, forKey: key)
            guard let self, !Task.isCancelled, self.renderedPatternKey == key else { return }
            let fade = CATransition()
            fade.duration = 0.2
            self.patternLayer.add(fade, forKey: "contents")
            self.patternLayer.contents = image?.cgImage
        }
    }

    private func updateEffects() {
        let wantsSparkles = tier == .legendary
        guard wantsSparkles else {
            sparklesLayer?.removeFromSuperlayer()
            sparklesLayer = nil
            return
        }

        let sparkles = sparklesLayer ?? makeSparklesLayer()
        let isRunning = areEffectsActive && window != nil && !UIAccessibility.isReduceMotionEnabled
        if isRunning, sparkles.birthRate == 0 {
            sparkles.beginTime = CACurrentMediaTime()
        }
        sparkles.birthRate = isRunning ? 1 : 0
    }

    private func makeSparklesLayer() -> CAEmitterLayer {
        let emitter = CAEmitterLayer()
        emitter.emitterShape = .rectangle
        emitter.emitterMode = .surface
        emitter.renderMode = .additive
        emitter.birthRate = 0
        emitter.frame = bounds
        emitter.emitterPosition = CGPoint(x: bounds.midX, y: bounds.midY)
        emitter.emitterSize = bounds.size

        layer.insertSublayer(emitter, above: patternLayer)
        sparklesLayer = emitter
        sizedSparklesFor = .zero
        setNeedsLayout()
        return emitter
    }

    private static func makeSparkleCell(for size: CGSize) -> CAEmitterCell {
        let cell = CAEmitterCell()
        cell.contents = AwardPatternRenderer.sparkleImage.cgImage
        let area = max(size.width * size.height, 1)
        cell.birthRate = Float(min(max(area / 3_000, 3), 18))
        cell.lifetime = 2.2
        cell.lifetimeRange = 0.8
        cell.velocity = 6
        cell.velocityRange = 5
        cell.emissionRange = .pi * 2
        cell.scale = 0.32
        cell.scaleRange = 0.18
        cell.scaleSpeed = -0.08
        cell.alphaSpeed = -0.42
        cell.spin = 0.6
        cell.spinRange = 1.2
        cell.color = UIColor.white.withAlphaComponent(0.9).cgColor
        return cell
    }

    @objc private func reduceMotionDidChange() {
        updateEffects()
    }
}

@MainActor
private enum AwardPatternRenderer {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 48
        return cache
    }()

    static func cacheKey(backdrop: AwardBackdrop, size: CGSize, scale: CGFloat, placement: AwardBackdropView.Placement) -> String {
        "\(backdrop.patternSymbol)|\(backdrop.patternColor)|\(Int(size.width.rounded()))x\(Int(size.height.rounded()))@\(scale)|\(placement)"
    }

    static func cachedImage(forKey key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    static func store(_ image: UIImage?, forKey key: String) {
        guard let image else { return }
        cache.setObject(image, forKey: key as NSString)
    }

    @concurrent
    nonisolated static func render(
        backdrop: AwardBackdrop,
        size: CGSize,
        scale: CGFloat,
        placement: AwardBackdropView.Placement
    ) async -> UIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let rgb = backdrop.patternColor
        let color = UIColor(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
        let base = min(size.width, size.height)
        let center = CGPoint(x: size.width / 2, y: size.height * 0.45)

        var rings: [(radius: CGFloat, count: Int, size: CGFloat, alpha: CGFloat)] = [
            (0.40, 8, 0.085, 0.55),
            (0.56, 12, 0.075, 0.45),
            (0.72, 16, 0.065, 0.35),
        ]
        if placement == .header {
            rings.append((0.92, 22, 0.06, 0.28))
        }

        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            for (index, ring) in rings.enumerated() {
                let symbolSize = base * ring.size
                let configuration = UIImage.SymbolConfiguration(pointSize: symbolSize, weight: .semibold)
                guard let symbol = UIImage(systemName: backdrop.patternSymbol, withConfiguration: configuration)?
                    .withTintColor(color.withAlphaComponent(ring.alpha), renderingMode: .alwaysOriginal)
                else { continue }

                let offset = index.isMultiple(of: 2) ? 0 : .pi / CGFloat(ring.count)
                for step in 0..<ring.count {
                    let angle = offset + CGFloat(step) / CGFloat(ring.count) * .pi * 2
                    let point = CGPoint(
                        x: center.x + cos(angle) * base * ring.radius,
                        y: center.y + sin(angle) * base * ring.radius
                    )
                    let rect = CGRect(
                        x: point.x - symbol.size.width / 2,
                        y: point.y - symbol.size.height / 2,
                        width: symbol.size.width,
                        height: symbol.size.height
                    )
                    symbol.draw(in: rect)
                }
            }
        }
        return image
    }

    static let sparkleImage: UIImage = {
        let size = CGSize(width: 16, height: 16)
        return UIGraphicsImageRenderer(size: size).image { _ in
            let path = UIBezierPath()
            let c = CGPoint(x: 8, y: 8)
            path.move(to: CGPoint(x: c.x, y: 0))
            path.addQuadCurve(to: CGPoint(x: 16, y: c.y), controlPoint: c)
            path.addQuadCurve(to: CGPoint(x: c.x, y: 16), controlPoint: c)
            path.addQuadCurve(to: CGPoint(x: 0, y: c.y), controlPoint: c)
            path.addQuadCurve(to: CGPoint(x: c.x, y: 0), controlPoint: c)
            path.close()
            UIColor.white.setFill()
            path.fill()
        }
    }()
}
