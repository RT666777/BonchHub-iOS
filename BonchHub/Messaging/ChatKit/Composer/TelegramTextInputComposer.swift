import UIKit
import UniformTypeIdentifiers

struct TelegramTextInputComposerTransitionSnapshot {
    let backgroundSnapshotView: UIView
    let backgroundFrame: CGRect
    let contentSnapshot: TelegramTextInputComposerTextTransitionSnapshot?
    let contentFrame: CGRect
}

struct TelegramTextInputComposerTextTransitionSnapshot {
    let image: UIImage
    let frame: CGRect
    let attributedText: NSAttributedString
    let imageSize: CGSize
    let drawingRect: CGRect
    let leadingTrimmedInset: CGFloat
}

private struct TelegramInputTheme {
    let panelControlAccentColor: UIColor
    let panelControlColor: UIColor
    let inputPlaceholderColor: UIColor
    let inputTextColor: UIColor
    let actionControlForegroundColor: UIColor
    let keyboardAppearance: UIKeyboardAppearance

    static func resolve(for traitCollection: UITraitCollection) -> TelegramInputTheme {
        if traitCollection.userInterfaceStyle == .dark {
            return TelegramInputTheme(
                panelControlAccentColor: UIColor(rgb: 0xFFFFFF),
                panelControlColor: UIColor(rgb: 0xFFFFFF),
                inputPlaceholderColor: UIColor(rgb: 0xFFFFFF, alpha: 0.48),
                inputTextColor: UIColor(rgb: 0xFFFFFF),
                actionControlForegroundColor: UIColor(rgb: 0x000000),
                keyboardAppearance: .dark
            )
        } else {
            return TelegramInputTheme(
                panelControlAccentColor: UIColor(rgb: 0x0088FF),
                panelControlColor: UIColor(rgb: 0x000000),
                inputPlaceholderColor: UIColor(rgb: 0x000000, alpha: 0.40),
                inputTextColor: UIColor(rgb: 0x000000),
                actionControlForegroundColor: UIColor(rgb: 0xFFFFFF),
                keyboardAppearance: .default
            )
        }
    }
}

private final class TelegramGlassContainerView: UIView, GlassLumaRangeHosting {
    let contentView: UIView

    private(set) var glassLumaRange: ClosedRange<Double>?

    private let nativeView: UIVisualEffectView?
    private let legacyContentView: UIView?

    override init(frame: CGRect) {
        if #available(iOS 26.0, *) {
            GlassLumaRange.installIfNeeded()
            let effect = UIGlassContainerEffect()
            effect.spacing = 7.0
            let nativeView = UIVisualEffectView(effect: effect)
            self.nativeView = nativeView
            self.contentView = nativeView.contentView
            self.legacyContentView = nil
        } else {
            let legacyContentView = UIView()
            self.nativeView = nil
            self.contentView = legacyContentView
            self.legacyContentView = legacyContentView
        }

        super.init(frame: frame)

        backgroundColor = .clear

        if let nativeView {
            addSubview(nativeView)
        } else if let legacyContentView {
            addSubview(legacyContentView)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(style: UIUserInterfaceStyle) {
        guard let nativeView else { return }
        nativeView.overrideUserInterfaceStyle = style
        glassLumaRange = GlassLumaRange.range(for: style)
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        if let nativeView {
            nativeView.frame = bounds
        } else if let legacyContentView {
            legacyContentView.frame = bounds
        }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if !isUserInteractionEnabled || isHidden || alpha == 0.0 {
            return nil
        }

        for subview in contentView.subviews.reversed() {
            if let result = subview.hitTest(convert(point, to: subview), with: event), result.isUserInteractionEnabled {
                return result
            }
        }

        guard let result = contentView.hitTest(convert(point, to: contentView), with: event) else {
            return nil
        }
        return result === contentView ? nil : result
    }
}

private final class TelegramGlassBackgroundView: UIView {
    let contentView = UIView()

    private let clippingView = UIView()
    private let legacyBlurView = UIVisualEffectView()
    private let shadowView = UIImageView()
    private let foregroundView = UIImageView()
    private var nativeGlassView: UIVisualEffectView?
    private var contentInClippingConstraints: [NSLayoutConstraint] = []
    private var contentInNativeConstraints: [NSLayoutConstraint] = []
    private var currentCornerRadius: CGFloat = 0
    private var currentTheme: TelegramInputTheme?
    private var currentIsInteractive = false

    private var appliedGlass: (style: UIUserInterfaceStyle, isInteractive: Bool)?
    private var appliedCornerRadius: CGFloat?
    private var appliedLegacyArt: (cornerRadius: CGFloat, isDark: Bool)?

    override init(frame: CGRect) {
        super.init(frame: frame)

        backgroundColor = .clear
        layer.cornerCurve = .continuous
        isOpaque = false

        clippingView.clipsToBounds = true
        clippingView.layer.cornerCurve = .continuous
        clippingView.backgroundColor = .clear

        addSubview(shadowView)
        addSubview(clippingView)
        clippingView.addSubview(legacyBlurView)
        clippingView.addSubview(foregroundView)
        clippingView.addSubview(contentView)

        clippingView.translatesAutoresizingMaskIntoConstraints = false
        legacyBlurView.translatesAutoresizingMaskIntoConstraints = false
        contentView.translatesAutoresizingMaskIntoConstraints = false

        contentInClippingConstraints = [
            contentView.topAnchor.constraint(equalTo: clippingView.topAnchor),
            contentView.leadingAnchor.constraint(equalTo: clippingView.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: clippingView.trailingAnchor),
            contentView.bottomAnchor.constraint(equalTo: clippingView.bottomAnchor)
        ]

        NSLayoutConstraint.activate([
            clippingView.topAnchor.constraint(equalTo: topAnchor),
            clippingView.leadingAnchor.constraint(equalTo: leadingAnchor),
            clippingView.trailingAnchor.constraint(equalTo: trailingAnchor),
            clippingView.bottomAnchor.constraint(equalTo: bottomAnchor),

            legacyBlurView.topAnchor.constraint(equalTo: clippingView.topAnchor),
            legacyBlurView.leadingAnchor.constraint(equalTo: clippingView.leadingAnchor),
            legacyBlurView.trailingAnchor.constraint(equalTo: clippingView.trailingAnchor),
            legacyBlurView.bottomAnchor.constraint(equalTo: clippingView.bottomAnchor)
        ] + contentInClippingConstraints)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateAppearanceIfNeeded()

        let shadowInset: CGFloat = 32.0
        let expanded = bounds.insetBy(dx: -shadowInset, dy: -shadowInset)
        if shadowView.frame != expanded {
            shadowView.frame = expanded
            foregroundView.frame = expanded
        }
    }

    func apply(theme: TelegramInputTheme, cornerRadius: CGFloat, isInteractive: Bool) {
        currentTheme = theme
        currentCornerRadius = cornerRadius
        currentIsInteractive = isInteractive
        updateAppearanceIfNeeded()
    }

    private func moveContentView(to targetView: UIView) {
        guard contentView.superview !== targetView else { return }

        NSLayoutConstraint.deactivate(contentInClippingConstraints + contentInNativeConstraints)
        contentView.removeFromSuperview()
        targetView.addSubview(contentView)
        contentView.translatesAutoresizingMaskIntoConstraints = false

        let constraints = [
            contentView.topAnchor.constraint(equalTo: targetView.topAnchor),
            contentView.leadingAnchor.constraint(equalTo: targetView.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: targetView.trailingAnchor),
            contentView.bottomAnchor.constraint(equalTo: targetView.bottomAnchor)
        ]

        if targetView === clippingView {
            contentInClippingConstraints = constraints
            contentInNativeConstraints = []
        } else {
            contentInClippingConstraints = []
            contentInNativeConstraints = constraints
        }

        NSLayoutConstraint.activate(constraints)
    }

    private func updateAppearanceIfNeeded() {
        guard currentTheme != nil else { return }

        let style = traitCollection.userInterfaceStyle

        if #available(iOS 26.0, *) {
            let nativeGlassView: UIVisualEffectView
            if let current = self.nativeGlassView {
                nativeGlassView = current
            } else {
                let effect = UIGlassEffect(style: .regular)
                effect.isInteractive = currentIsInteractive
                nativeGlassView = UIVisualEffectView(effect: effect)
                self.nativeGlassView = nativeGlassView
                clippingView.insertSubview(nativeGlassView, belowSubview: legacyBlurView)
                nativeGlassView.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    nativeGlassView.topAnchor.constraint(equalTo: clippingView.topAnchor),
                    nativeGlassView.leadingAnchor.constraint(equalTo: clippingView.leadingAnchor),
                    nativeGlassView.trailingAnchor.constraint(equalTo: clippingView.trailingAnchor),
                    nativeGlassView.bottomAnchor.constraint(equalTo: clippingView.bottomAnchor)
                ])
            }

            moveContentView(to: nativeGlassView.contentView)

            if appliedGlass == nil
                || appliedGlass!.style != style
                || appliedGlass!.isInteractive != currentIsInteractive {
                appliedGlass = (style, currentIsInteractive)

                let effect = UIGlassEffect(style: .regular)
                effect.isInteractive = currentIsInteractive
                effect.tintColor = style == .dark
                    ? UIColor(white: 1.0, alpha: 0.025)
                    : UIColor(white: 1.0, alpha: 0.1)
                nativeGlassView.effect = effect

                clippingView.clipsToBounds = false
                nativeGlassView.layer.cornerCurve = .continuous
                nativeGlassView.clipsToBounds = true
                nativeGlassView.contentView.layer.cornerRadius = 0.0
                nativeGlassView.contentView.clipsToBounds = false
                nativeGlassView.isHidden = false
                legacyBlurView.isHidden = true
                shadowView.isHidden = true
                foregroundView.isHidden = true
                clippingView.overrideUserInterfaceStyle = style
                appliedCornerRadius = nil
            }

            if appliedCornerRadius != currentCornerRadius {
                appliedCornerRadius = currentCornerRadius
                nativeGlassView.layer.cornerRadius = currentCornerRadius
            }
        } else {
            nativeGlassView?.isHidden = true
            moveContentView(to: clippingView)

            if appliedGlass == nil || appliedGlass!.style != style {
                appliedGlass = (style, currentIsInteractive)

                clippingView.clipsToBounds = true
                legacyBlurView.isHidden = false
                shadowView.isHidden = false
                foregroundView.isHidden = false
                clippingView.bringSubviewToFront(contentView)

                legacyBlurView.effect = UIBlurEffect(
                    style: style == .dark
                        ? .systemChromeMaterialDark
                        : .systemChromeMaterialLight
                )
                appliedCornerRadius = nil
            }

            if appliedCornerRadius != currentCornerRadius {
                appliedCornerRadius = currentCornerRadius
                clippingView.layer.cornerRadius = currentCornerRadius
                contentView.layer.cornerRadius = currentCornerRadius
            }

            let isDark = style == .dark
            guard appliedLegacyArt == nil
                || appliedLegacyArt!.cornerRadius != currentCornerRadius
                || appliedLegacyArt!.isDark != isDark else {
                return
            }
            appliedLegacyArt = (currentCornerRadius, isDark)

            let shadowInset: CGFloat = 32.0
            let shadowInnerInset: CGFloat = 0.5
            let shadowSide = shadowInset * 2.0 + currentCornerRadius * 2.0
            shadowView.image = TelegramGlassBackgroundView.generateImage(
                CGSize(width: shadowSide, height: shadowSide)
            ) { size, context in
                context.clear(CGRect(origin: .zero, size: size))
                context.setFillColor(UIColor.black.cgColor)
                context.setShadow(
                    offset: CGSize(width: 0.0, height: 1.0),
                    blur: 40.0,
                    color: UIColor(white: 0.0, alpha: 0.04).cgColor
                )
                let ellipseRect = CGRect(
                    origin: CGPoint(x: shadowInset + shadowInnerInset, y: shadowInset + shadowInnerInset),
                    size: CGSize(
                        width: size.width - shadowInset * 2.0 - shadowInnerInset * 2.0,
                        height: size.height - shadowInset * 2.0 - shadowInnerInset * 2.0
                    )
                )
                context.fillEllipse(in: ellipseRect)
                context.setFillColor(UIColor.clear.cgColor)
                context.setBlendMode(.copy)
                context.fillEllipse(in: ellipseRect)
            }?.stretchableImage(
                withLeftCapWidth: Int(shadowInset + currentCornerRadius),
                topCapHeight: Int(shadowInset + currentCornerRadius)
            )

            let fillColor: UIColor = isDark
                ? UIColor(white: 1.0, alpha: 1.0).mixedWith(.black, alpha: 1.0 - 0.11).withAlphaComponent(0.72)
                : UIColor(white: 0.96, alpha: 0.36)
            foregroundView.image = TelegramGlassBackgroundView.generateLegacyGlassImage(
                size: CGSize(width: currentCornerRadius * 2.0, height: currentCornerRadius * 2.0),
                inset: shadowInset,
                borderWidthFactor: 1.0,
                isDark: isDark,
                fillColor: fillColor
            )
        }
    }

    func backgroundOnlySnapshotView() -> UIView? {
        layoutIfNeeded()

        let previousHidden = contentView.isHidden
        contentView.isHidden = true
        defer {
            contentView.isHidden = previousHidden
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = UIScreen.main.scale
        format.opaque = false
        let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { rendererContext in
            layer.render(in: rendererContext.cgContext)
        }

        let imageView = UIImageView(image: image)
        imageView.frame = bounds
        imageView.contentMode = .scaleToFill
        return imageView
    }

    private static func generateImage(
        _ size: CGSize,
        draw: (CGSize, CGContext) -> Void
    ) -> UIImage? {
        guard size.width > 0.0, size.height > 0.0 else { return nil }
        return UIGraphicsImageRenderer(size: size).image { rendererContext in
            draw(size, rendererContext.cgContext)
        }
    }

    private static func generateLegacyGlassImage(
        size: CGSize,
        inset: CGFloat,
        borderWidthFactor: CGFloat = 1.0,
        isDark: Bool,
        fillColor: UIColor
    ) -> UIImage {
        var renderSize = size
        if renderSize == .zero {
            renderSize = CGSize(width: 2.0, height: 2.0)
        }
        let innerSize = renderSize
        renderSize.width += inset * 2.0
        renderSize.height += inset * 2.0

        let image = UIGraphicsImageRenderer(size: renderSize).image { rendererContext in
            let context = rendererContext.cgContext
            context.clear(CGRect(origin: .zero, size: renderSize))

            let addShadow: (Bool, CGPoint, CGFloat, CGFloat, UIColor, CGBlendMode) -> Void = {
                isOuter, position, blur, spread, shadowColor, blendMode in
                var blur = blur

                if isOuter {
                    blur += abs(spread)

                    context.beginTransparencyLayer(auxiliaryInfo: nil)
                    context.saveGState()
                    defer {
                        context.restoreGState()
                        context.endTransparencyLayer()
                    }

                    let spreadRect = CGRect(origin: CGPoint(x: inset, y: inset), size: innerSize).insetBy(dx: 0.25, dy: 0.25)
                    let spreadPath = UIBezierPath(
                        roundedRect: spreadRect,
                        cornerRadius: min(spreadRect.width, spreadRect.height) * 0.5
                    ).cgPath

                    context.setShadow(
                        offset: CGSize(width: position.x, height: position.y),
                        blur: blur,
                        color: shadowColor.cgColor
                    )
                    context.setFillColor(UIColor.black.cgColor)
                    context.addPath(spreadPath)
                    context.fillPath()

                    let cleanRect = CGRect(origin: CGPoint(x: inset, y: inset), size: innerSize)
                    let cleanPath = UIBezierPath(
                        roundedRect: cleanRect,
                        cornerRadius: min(cleanRect.width, cleanRect.height) * 0.5
                    ).cgPath
                    context.setBlendMode(.copy)
                    context.setFillColor(UIColor.clear.cgColor)
                    context.addPath(cleanPath)
                    context.fillPath()
                    context.setBlendMode(.normal)
                } else {
                    let shadowImage = UIGraphicsImageRenderer(size: renderSize).image { innerRenderer in
                        let innerContext = innerRenderer.cgContext
                        innerContext.clear(CGRect(origin: .zero, size: renderSize))
                        let spreadRect = CGRect(origin: CGPoint(x: inset, y: inset), size: innerSize).insetBy(dx: -spread - 0.33, dy: -spread - 0.33)

                        innerContext.setShadow(
                            offset: CGSize(width: position.x, height: position.y),
                            blur: blur,
                            color: shadowColor.cgColor
                        )
                        innerContext.setFillColor(shadowColor.cgColor)
                        let enclosingRect = spreadRect.insetBy(dx: -10000.0, dy: -10000.0)
                        innerContext.addPath(UIBezierPath(rect: enclosingRect).cgPath)
                        innerContext.addPath(
                            UIBezierPath(
                                roundedRect: spreadRect,
                                cornerRadius: min(spreadRect.width, spreadRect.height) * 0.5
                            ).cgPath
                        )
                        innerContext.fillPath(using: .evenOdd)
                    }

                    shadowImage.draw(in: CGRect(origin: .zero, size: renderSize), blendMode: blendMode, alpha: 1.0)
                }
            }

            addShadow(true, .zero, 30.0, 0.0, UIColor(white: 0.0, alpha: 0.045), .normal)
            addShadow(true, .zero, 20.0, 0.0, UIColor(white: 0.0, alpha: 0.01), .normal)

            var alpha: CGFloat = 0.0
            var saturation: CGFloat = 0.0
            var brightness: CGFloat = 0.0
            fillColor.getHue(nil, saturation: &saturation, brightness: &brightness, alpha: &alpha)

            context.setFillColor(fillColor.cgColor)
            var ellipseRect = CGRect(origin: .zero, size: renderSize).insetBy(dx: inset, dy: inset)
            context.fillEllipse(in: ellipseRect)

            let lineWidth: CGFloat = 0.8 * borderWidthFactor
            let baseAlpha: CGFloat = isDark ? 0.3 : 0.6
            let strokeColor: UIColor
            let blendMode: CGBlendMode

            if saturation == 0.0 && abs(alpha - 0.7) < 0.1 && !isDark {
                blendMode = .normal
                strokeColor = UIColor(white: 1.0, alpha: baseAlpha)
            } else if saturation <= 0.3 && !isDark {
                blendMode = .normal
                strokeColor = UIColor(white: 1.0, alpha: 0.7 * baseAlpha)
            } else if brightness >= 0.2 {
                let maxAlpha: CGFloat = isDark ? 0.7 : 0.8
                blendMode = .overlay
                strokeColor = UIColor(
                    white: 1.0,
                    alpha: max(0.5, min(1.0, maxAlpha * saturation)) * baseAlpha
                )
            } else {
                blendMode = .normal
                strokeColor = UIColor(white: 1.0, alpha: 0.5 * baseAlpha)
            }

            context.setStrokeColor(strokeColor.cgColor)
            ellipseRect = CGRect(origin: .zero, size: renderSize).insetBy(dx: inset, dy: inset)
            context.addEllipse(in: ellipseRect)
            context.clip()

            ellipseRect = CGRect(origin: .zero, size: renderSize)
                .insetBy(dx: inset, dy: inset)
                .insetBy(dx: lineWidth * 0.5, dy: lineWidth * 0.5)

            context.setBlendMode(blendMode)

            let radius = ellipseRect.height * 0.5
            let smallerRadius = radius - lineWidth * 1.33
            context.move(to: CGPoint(x: ellipseRect.minX, y: ellipseRect.minY + radius))
            context.addArc(
                tangent1End: CGPoint(x: ellipseRect.minX, y: ellipseRect.minY),
                tangent2End: CGPoint(x: ellipseRect.minX + radius, y: ellipseRect.minY),
                radius: radius
            )
            context.addLine(to: CGPoint(x: ellipseRect.maxX - smallerRadius, y: ellipseRect.minY))
            context.addArc(
                tangent1End: CGPoint(x: ellipseRect.maxX, y: ellipseRect.minY),
                tangent2End: CGPoint(x: ellipseRect.maxX, y: ellipseRect.minY + smallerRadius),
                radius: smallerRadius
            )
            context.addLine(to: CGPoint(x: ellipseRect.maxX, y: ellipseRect.maxY - radius))
            context.addArc(
                tangent1End: CGPoint(x: ellipseRect.maxX, y: ellipseRect.maxY),
                tangent2End: CGPoint(x: ellipseRect.maxX - radius, y: ellipseRect.maxY),
                radius: radius
            )
            context.addLine(to: CGPoint(x: ellipseRect.minX + smallerRadius, y: ellipseRect.maxY))
            context.addArc(
                tangent1End: CGPoint(x: ellipseRect.minX, y: ellipseRect.maxY),
                tangent2End: CGPoint(x: ellipseRect.minX, y: ellipseRect.maxY - smallerRadius),
                radius: smallerRadius
            )
            context.closePath()
            context.strokePath()
            context.resetClip()
            context.setBlendMode(.normal)
        }

        return image.stretchableImage(
            withLeftCapWidth: Int(renderSize.width * 0.5),
            topCapHeight: Int(renderSize.height * 0.5)
        )
    }
}

private final class TelegramInputTooltipView: UIView {
    enum Layout {
        static let horizontalPadding: CGFloat = 8
        static let textInsets = UIEdgeInsets(top: 17, left: 12, bottom: 17, right: 12)
        static let cornerRadius: CGFloat = 10
        static let verticalInset: CGFloat = 9
        static let arrowWidth: CGFloat = 18
        static let maxWidth: CGFloat = 280
        static let minWidth: CGFloat = 160
        static let sourceSpacing: CGFloat = 4
    }

    private let backgroundView = UIView()
    private let textLabel = UILabel()
    private let maskLayer = CAShapeLayer()

    private var relativeArrowPosition: CGFloat = 0
    private var arrowOnBottom = true

    init(text: String) {
        super.init(frame: .zero)

        isUserInteractionEnabled = false
        backgroundColor = .clear

        backgroundView.backgroundColor = UIColor(rgb: 0x000000, alpha: 0.82)
        backgroundView.layer.mask = maskLayer
        addSubview(backgroundView)

        textLabel.text = text
        textLabel.textColor = .white
        textLabel.font = UIFont.systemFont(ofSize: 14, weight: .regular)
        textLabel.numberOfLines = 0
        textLabel.textAlignment = .center
        backgroundView.addSubview(textLabel)

        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.2
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 6)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        backgroundView.frame = bounds
        textLabel.frame = CGRect(
            x: Layout.textInsets.left,
            y: Layout.textInsets.top,
            width: max(1, bounds.width - Layout.textInsets.left - Layout.textInsets.right),
            height: max(1, bounds.height - Layout.textInsets.top - Layout.textInsets.bottom)
        )

        let arrowPosition = max(
            Layout.cornerRadius + Layout.arrowWidth * 0.5,
            min(bounds.width - Layout.cornerRadius - Layout.arrowWidth * 0.5, relativeArrowPosition)
        )
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 0, y: Layout.verticalInset + Layout.cornerRadius))
        path.addArc(
            withCenter: CGPoint(x: Layout.cornerRadius, y: Layout.verticalInset + Layout.cornerRadius),
            radius: Layout.cornerRadius,
            startAngle: .pi,
            endAngle: 3.0 * .pi / 2.0,
            clockwise: true
        )
        if !arrowOnBottom {
            path.addLine(to: CGPoint(x: arrowPosition - Layout.arrowWidth * 0.5, y: Layout.verticalInset))
            path.addLine(to: CGPoint(x: arrowPosition, y: 0))
            path.addLine(to: CGPoint(x: arrowPosition + Layout.arrowWidth * 0.5, y: Layout.verticalInset))
        }
        path.addLine(to: CGPoint(x: bounds.width - Layout.cornerRadius, y: Layout.verticalInset))
        path.addArc(
            withCenter: CGPoint(x: bounds.width - Layout.cornerRadius, y: Layout.verticalInset + Layout.cornerRadius),
            radius: Layout.cornerRadius,
            startAngle: 3.0 * .pi / 2.0,
            endAngle: 0,
            clockwise: true
        )
        path.addLine(to: CGPoint(x: bounds.width, y: bounds.height - Layout.cornerRadius - Layout.verticalInset))
        path.addArc(
            withCenter: CGPoint(x: bounds.width - Layout.cornerRadius, y: bounds.height - Layout.cornerRadius - Layout.verticalInset),
            radius: Layout.cornerRadius,
            startAngle: 0,
            endAngle: .pi / 2.0,
            clockwise: true
        )
        if arrowOnBottom {
            path.addLine(to: CGPoint(x: arrowPosition + Layout.arrowWidth * 0.5, y: bounds.height - Layout.verticalInset))
            path.addLine(to: CGPoint(x: arrowPosition, y: bounds.height))
            path.addLine(to: CGPoint(x: arrowPosition - Layout.arrowWidth * 0.5, y: bounds.height - Layout.verticalInset))
        }
        path.addLine(to: CGPoint(x: Layout.cornerRadius, y: bounds.height - Layout.verticalInset))
        path.addArc(
            withCenter: CGPoint(x: Layout.cornerRadius, y: bounds.height - Layout.cornerRadius - Layout.verticalInset),
            radius: Layout.cornerRadius,
            startAngle: .pi / 2.0,
            endAngle: .pi,
            clockwise: true
        )
        path.close()
        maskLayer.frame = backgroundView.bounds
        maskLayer.path = path.cgPath
        layer.shadowPath = path.cgPath
    }

    func update(text: String) {
        textLabel.text = text
        setNeedsLayout()
    }

    func updateArrow(relativePosition: CGFloat, onBottom: Bool) {
        relativeArrowPosition = relativePosition
        arrowOnBottom = onBottom
        setNeedsLayout()
    }

    func preferredSize(constrainedTo width: CGFloat) -> CGSize {
        let targetWidth = min(Layout.maxWidth, max(Layout.minWidth, width))
        let availableTextWidth = max(1, targetWidth - Layout.textInsets.left - Layout.textInsets.right)
        let textSize = textLabel.sizeThatFits(
            CGSize(width: availableTextWidth, height: .greatestFiniteMagnitude)
        )
        let roundedTextWidth = ceil(textSize.width / 2.0) * 2.0
        let roundedTextHeight = ceil(textSize.height / 2.0) * 2.0
        return CGSize(
            width: min(
                targetWidth,
                roundedTextWidth + Layout.textInsets.left + Layout.textInsets.right
            ),
            height: roundedTextHeight + Layout.textInsets.top + Layout.textInsets.bottom
        )
    }
}

private extension UIColor {
    func mixedWith(_ color: UIColor, alpha: CGFloat) -> UIColor {
        let clampedAlpha = max(0.0, min(1.0, alpha))
        var r1: CGFloat = 0
        var g1: CGFloat = 0
        var b1: CGFloat = 0
        var a1: CGFloat = 0
        var r2: CGFloat = 0
        var g2: CGFloat = 0
        var b2: CGFloat = 0
        var a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        color.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(
            red: r1 * (1.0 - clampedAlpha) + r2 * clampedAlpha,
            green: g1 * (1.0 - clampedAlpha) + g2 * clampedAlpha,
            blue: b1 * (1.0 - clampedAlpha) + b2 * clampedAlpha,
            alpha: a1 * (1.0 - clampedAlpha) + a2 * clampedAlpha
        )
    }
}

final class ChatComposerTextView: UITextView {
    var onPasteImages: (([NSItemProvider]) -> Void)?

    var onWillChangeFocus: (() -> Void)?

    @discardableResult
    override func becomeFirstResponder() -> Bool {
        if !isFirstResponder, canBecomeFirstResponder {
            onWillChangeFocus?()
        }
        return super.becomeFirstResponder()
    }

    @discardableResult
    override func resignFirstResponder() -> Bool {
        if isFirstResponder {
            onWillChangeFocus?()
        }
        return super.resignFirstResponder()
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), onPasteImages != nil, UIPasteboard.general.hasImages {
            return true
        }
        return super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        if let onPasteImages, UIPasteboard.general.hasImages {
            let providers = UIPasteboard.general.itemProviders.filter {
                $0.hasItemConformingToTypeIdentifier(UTType.image.identifier)
            }
            if !providers.isEmpty {
                onPasteImages(providers)
                return
            }
        }
        super.paste(sender)
    }
}

final class TelegramTextInputComposerView: UIView, UITextViewDelegate {
    struct LeadingControl: Equatable {
        var image: UIImage?
        var accessibilityLabel: String
        var isOn: Bool

        static let attachment = LeadingControl(
            image: UIImage(named: "TelegramInputAttachment"),
            accessibilityLabel: "Вложение",
            isOn: false
        )
    }

    private enum Layout {
        static let screenSideInset: CGFloat = 8
        static let interItemSpacing: CGFloat = 6
        static let buttonSize: CGFloat = 40
        static let actionSlotWidth: CGFloat = 46
        static let sendBackgroundSize = CGSize(width: 40, height: 34)
        static let minBubbleHeight: CGFloat = 40
        static let compactIdleMinBubbleHeight: CGFloat = 40
        static let minPanelHeight: CGFloat = 40
        static let fixedCornerRadius: CGFloat = 20
        static let compactIdleVerticalInset: CGFloat = 0
        static let compactIdleHorizontalInset: CGFloat = 0
        static let textOuterInsets = UIEdgeInsets(top: 5, left: 12, bottom: 4, right: 11)
        static let textInnerInsets = UIEdgeInsets(top: 4.5, left: 0, bottom: 5.5, right: 0)
        static let compactIdleTextInnerInsets = UIEdgeInsets(top: 4.5, left: 0, bottom: 5.5, right: 0)
        static let reservedActionTextInset: CGFloat = actionSlotWidth - 10
        static let font = UIFont.systemFont(ofSize: 17, weight: .regular)
        static let maxLines: CGFloat = 12
    }

    var onTextChanged: ((String) -> Void)?
    var onSend: (() -> Void)?
    var onBeginEditing: (() -> Void)?
    var onEndEditing: (() -> Void)?
    var onHeightChanged: ((CGFloat) -> Void)?
    var onLeadingControlTap: (() -> Void)?

    var leadingControl: LeadingControl = .attachment {
        didSet {
            guard leadingControl != oldValue else { return }
            applyLeadingControl()
        }
    }

    var leadingControlMenu: UIMenu? {
        didSet {
            leadingControlButton.menu = leadingControlMenu
            leadingControlButton.showsMenuAsPrimaryAction = leadingControlMenu != nil
        }
    }

    var sendButtonMenu: UIMenu? {
        didSet {
            sendButton.menu = sendButtonMenu
            sendButton.showsMenuAsPrimaryAction = false
        }
    }

    var hasAttachment = false {
        didSet {
            guard hasAttachment != oldValue else { return }
            updateTextMetrics()
            updateActionState(animated: true)
        }
    }

    private func showsSendAction(for text: String) -> Bool {
        !trimmedText(from: text).isEmpty || hasAttachment
    }

    private let glassBackgroundContainerView = TelegramGlassContainerView()

    let accessoryPanel = ChatComposerAccessoryPanelView()
    private let accessoryClipView = UIView()
    private var accessoryClipHeightConstraint: NSLayoutConstraint!
    private var accessoryPanelTopConstraint: NSLayoutConstraint!
    private(set) var isAccessoryShown = false
    private var accessoryHeight: CGFloat {
        isAccessoryShown ? ChatComposerAccessoryPanelView.height : 0
    }

    private let leadingControlBackgroundView = TelegramGlassBackgroundView()
    private let leadingControlButton = ChatComposerMenuButton(type: .system)
    private let leadingControlImageView = UIImageView()

    private let inputBackgroundView = TelegramGlassBackgroundView()
    let textView = ChatComposerTextView()
    func updateUITextState() { textViewDidChange(textView) }
    private let placeholderLabel = UILabel()

    private let actionSlotView = UIView()
    private let microphoneBackgroundView = TelegramGlassBackgroundView()
    private let microphoneButton = UIButton(type: .system)
    private let microphoneImageView = UIImageView()

    private let sendFillView = UIView()
    private let sendButton = ChatComposerMenuButton(type: .system)
    private let sendImageView = UIImageView()

    private var bubbleHeightConstraint: NSLayoutConstraint!
    private var leadingControlLeadingConstraint: NSLayoutConstraint!
    private var inputTopConstraint: NSLayoutConstraint!
    private var inputBottomConstraint: NSLayoutConstraint!
    private var inputLeadingConstraint: NSLayoutConstraint!
    private var inputTrailingToSuperviewConstraint: NSLayoutConstraint!
    private var inputTrailingToActionSlotConstraint: NSLayoutConstraint!
    private var actionSlotTrailingConstraint: NSLayoutConstraint!
    private var placeholderTopConstraint: NSLayoutConstraint!
    private var textTopConstraint: NSLayoutConstraint!
    private var placeholderTrailingConstraint: NSLayoutConstraint!
    private var traitRegistration: Any?

    private var currentTheme: TelegramInputTheme?
    private var isUpdatingFromState = false
    private var lastKnownHasText = false
    private var lastReportedHeight: CGFloat?
    private var lastActionVisibilityState: Bool?
    private let sizingTextView = UITextView(frame: .zero)
    private var suppressAnimatedActionStateUpdate = false
    private var keyboardPresence: CGFloat = 0
    private var appliedIdleCompression: IdleCompressionValues?
    private weak var activeTooltipSourceView: UIView?
    private var activeTooltipView: TelegramInputTooltipView?
    private var tooltipDismissWorkItem: DispatchWorkItem?
    private var isSendButtonPressed = false
    private var isSendButtonVisible = false
    private var isComposerInteractionEnabled = true

    static let heightChangeDuration: CFTimeInterval = 0.2

    func sendTransitionSourceFrame(in targetView: UIView) -> CGRect? {
        layoutIfNeeded()
        let frame = inputBackgroundView.convert(inputBackgroundView.bounds, to: targetView)
        guard frame.width > 1.0, frame.height > 1.0 else { return nil }
        return frame
    }

    private func applyInputTextColors() {
        textView.textColor = currentTheme?.inputTextColor ?? UIColor.label
        textView.tintColor = currentTheme?.panelControlAccentColor ?? tintColor
    }

    private func normalizedTransitionText(from attributedText: NSAttributedString) -> NSMutableAttributedString {
        let normalizedText = attributedText.mutableCopy() as? NSMutableAttributedString
            ?? NSMutableAttributedString(attributedString: attributedText)
        guard normalizedText.length > 0 else {
            return normalizedText
        }

        let paragraphStyle: NSMutableParagraphStyle
        if let existingParagraphStyle = normalizedText.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle {
            paragraphStyle = existingParagraphStyle.mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
        } else {
            paragraphStyle = NSMutableParagraphStyle()
        }
        paragraphStyle.alignment = textView.textAlignment
        paragraphStyle.lineBreakMode = .byWordWrapping

        normalizedText.addAttributes([
            .font: textView.font ?? Layout.font,
            .foregroundColor: textView.textColor ?? UIColor.label,
            .paragraphStyle: paragraphStyle
        ], range: NSRange(location: 0, length: normalizedText.length))

        return normalizedText
    }

    private func leadingTrimmedVerticalOffset(
        in fullText: NSAttributedString,
        visibleCharacterRange: NSRange,
        maxTextWidth: CGFloat
    ) -> CGFloat {
        guard visibleCharacterRange.location > 0 else {
            return 0.0
        }

        let removedPrefixText = fullText.attributedSubstring(
            from: NSRange(location: 0, length: visibleCharacterRange.location)
        )
        guard removedPrefixText.string.contains("\n") else {
            return 0.0
        }

        let normalizedPrefixText = normalizedTransitionText(from: removedPrefixText)
        let prefixRect = normalizedPrefixText.boundingRect(
            with: CGSize(width: maxTextWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )
        return prefixRect.height.rounded(.up)
    }

    private func visibleContentCharacterRange(in text: NSString) -> NSRange? {
        let trimmedCharacterSet = CharacterSet.whitespacesAndNewlines
        var start = 0
        var end = text.length

        while start < end,
              let scalar = UnicodeScalar(text.character(at: start)),
              trimmedCharacterSet.contains(scalar) {
            start += 1
        }

        while end > start,
              let scalar = UnicodeScalar(text.character(at: end - 1)),
              trimmedCharacterSet.contains(scalar) {
            end -= 1
        }

        guard start < end else {
            return nil
        }

        return NSRange(location: start, length: end - start)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)

        backgroundColor = .clear
        clipsToBounds = false

        addSubview(glassBackgroundContainerView)

        leadingControlImageView.contentMode = .center
        leadingControlImageView.isUserInteractionEnabled = false
        leadingControlButton.isAccessibilityElement = true
        applyLeadingControl()
        leadingControlBackgroundView.contentView.addSubview(leadingControlImageView)
        leadingControlBackgroundView.contentView.addSubview(leadingControlButton)
        glassBackgroundContainerView.contentView.addSubview(leadingControlBackgroundView)
        leadingControlButton.menuPreviewView = leadingControlBackgroundView

        textView.backgroundColor = .clear
        textView.delegate = self
        textView.font = Layout.font
        textView.isScrollEnabled = false
        textView.showsVerticalScrollIndicator = false
        textView.textContainerInset = effectiveTextInsets(hasText: false)
        textView.textContainer.lineFragmentPadding = 0
        textView.returnKeyType = .default
        textView.smartDashesType = .default
        textView.smartQuotesType = .default
        textView.autocorrectionType = .default
        textView.textDragInteraction?.isEnabled = false
        
        sizingTextView.backgroundColor = .clear
        sizingTextView.font = Layout.font
        sizingTextView.isScrollEnabled = false
        sizingTextView.textContainerInset = effectiveTextInsets(hasText: false)
        sizingTextView.textContainer.lineFragmentPadding = 0

        placeholderLabel.font = Layout.font
        placeholderLabel.numberOfLines = 1
        placeholderLabel.isUserInteractionEnabled = false
        placeholderLabel.text = "Сообщение"

        inputBackgroundView.contentView.addSubview(textView)
        inputBackgroundView.contentView.addSubview(placeholderLabel)
        accessoryClipView.clipsToBounds = true
        accessoryPanel.isHidden = true
        accessoryPanel.alpha = 0
        accessoryClipView.addSubview(accessoryPanel)
        inputBackgroundView.contentView.addSubview(accessoryClipView)
        glassBackgroundContainerView.contentView.addSubview(inputBackgroundView)

        actionSlotView.clipsToBounds = false

        microphoneImageView.contentMode = .center
        microphoneImageView.image = UIImage(named: "TelegramInputMicrophone")?.withRenderingMode(.alwaysTemplate)
        microphoneImageView.isUserInteractionEnabled = false
        microphoneBackgroundView.contentView.addSubview(microphoneImageView)
        microphoneBackgroundView.contentView.addSubview(microphoneButton)
        actionSlotView.addSubview(microphoneBackgroundView)

        sendFillView.layer.cornerCurve = .continuous
        sendFillView.clipsToBounds = true
        sendImageView.contentMode = .center
        sendImageView.image = UIImage(named: "TelegramInputSend")?.withRenderingMode(.alwaysTemplate)
        sendImageView.isUserInteractionEnabled = false
        sendFillView.addSubview(sendImageView)
        actionSlotView.addSubview(sendFillView)
        actionSlotView.addSubview(sendButton)
        sendButton.menuPreviewView = sendFillView
        glassBackgroundContainerView.contentView.addSubview(actionSlotView)

        glassBackgroundContainerView.translatesAutoresizingMaskIntoConstraints = false
        leadingControlBackgroundView.translatesAutoresizingMaskIntoConstraints = false
        leadingControlButton.translatesAutoresizingMaskIntoConstraints = false
        leadingControlImageView.translatesAutoresizingMaskIntoConstraints = false
        inputBackgroundView.translatesAutoresizingMaskIntoConstraints = false
        textView.translatesAutoresizingMaskIntoConstraints = false
        placeholderLabel.translatesAutoresizingMaskIntoConstraints = false
        actionSlotView.translatesAutoresizingMaskIntoConstraints = false
        microphoneBackgroundView.translatesAutoresizingMaskIntoConstraints = false
        microphoneButton.translatesAutoresizingMaskIntoConstraints = false
        microphoneImageView.translatesAutoresizingMaskIntoConstraints = false
        sendFillView.translatesAutoresizingMaskIntoConstraints = false
        sendButton.translatesAutoresizingMaskIntoConstraints = false
        sendImageView.translatesAutoresizingMaskIntoConstraints = false

        bubbleHeightConstraint = inputBackgroundView.heightAnchor.constraint(
            greaterThanOrEqualToConstant: Layout.minBubbleHeight
        )
        leadingControlLeadingConstraint = leadingControlBackgroundView.leadingAnchor.constraint(
            equalTo: glassBackgroundContainerView.contentView.leadingAnchor,
            constant: Layout.screenSideInset + Layout.compactIdleHorizontalInset
        )
        inputLeadingConstraint = inputBackgroundView.leadingAnchor.constraint(
            equalTo: leadingControlBackgroundView.trailingAnchor,
            constant: Layout.interItemSpacing
        )
        inputTrailingToSuperviewConstraint = inputBackgroundView.trailingAnchor.constraint(
            equalTo: glassBackgroundContainerView.contentView.trailingAnchor,
            constant: -Layout.screenSideInset
        )
        inputTrailingToActionSlotConstraint = inputBackgroundView.trailingAnchor.constraint(
            equalTo: actionSlotView.leadingAnchor,
            constant: -Layout.interItemSpacing
        )
        actionSlotTrailingConstraint = actionSlotView.trailingAnchor.constraint(
            equalTo: glassBackgroundContainerView.contentView.trailingAnchor,
            constant: -(Layout.screenSideInset + Layout.compactIdleHorizontalInset)
        )
        inputTopConstraint = inputBackgroundView.topAnchor.constraint(
            equalTo: glassBackgroundContainerView.contentView.topAnchor,
            constant: Layout.compactIdleVerticalInset
        )
        inputBottomConstraint = inputBackgroundView.bottomAnchor.constraint(
            equalTo: glassBackgroundContainerView.contentView.bottomAnchor,
            constant: -Layout.compactIdleVerticalInset
        )
        accessoryClipView.translatesAutoresizingMaskIntoConstraints = false
        accessoryPanel.translatesAutoresizingMaskIntoConstraints = false
        accessoryClipHeightConstraint = accessoryClipView.heightAnchor.constraint(equalToConstant: 0)
        accessoryPanelTopConstraint = accessoryPanel.topAnchor.constraint(
            equalTo: accessoryClipView.topAnchor,
            constant: -ChatComposerAccessoryPanelView.height
        )
        textTopConstraint = textView.topAnchor.constraint(
            equalTo: inputBackgroundView.contentView.topAnchor,
            constant: Layout.textOuterInsets.top
        )
        placeholderTopConstraint = placeholderLabel.topAnchor.constraint(
            equalTo: inputBackgroundView.contentView.topAnchor,
            constant: Layout.textOuterInsets.top + currentTextInnerInsets.top
        )
        placeholderTrailingConstraint = placeholderLabel.trailingAnchor.constraint(
            lessThanOrEqualTo: inputBackgroundView.contentView.trailingAnchor,
            constant: -(Layout.textOuterInsets.right + reservedActionTextInset(hasText: false))
        )
        inputTrailingToActionSlotConstraint.isActive = true

        NSLayoutConstraint.activate([
            glassBackgroundContainerView.topAnchor.constraint(equalTo: topAnchor),
            glassBackgroundContainerView.leadingAnchor.constraint(equalTo: leadingAnchor),
            glassBackgroundContainerView.trailingAnchor.constraint(equalTo: trailingAnchor),
            glassBackgroundContainerView.bottomAnchor.constraint(equalTo: bottomAnchor),

            leadingControlLeadingConstraint,
            leadingControlBackgroundView.bottomAnchor.constraint(equalTo: glassBackgroundContainerView.contentView.bottomAnchor),
            leadingControlBackgroundView.widthAnchor.constraint(equalToConstant: Layout.buttonSize),
            leadingControlBackgroundView.heightAnchor.constraint(equalToConstant: Layout.buttonSize),

            leadingControlButton.topAnchor.constraint(equalTo: leadingControlBackgroundView.contentView.topAnchor),
            leadingControlButton.leadingAnchor.constraint(equalTo: leadingControlBackgroundView.contentView.leadingAnchor),
            leadingControlButton.trailingAnchor.constraint(equalTo: leadingControlBackgroundView.contentView.trailingAnchor),
            leadingControlButton.bottomAnchor.constraint(equalTo: leadingControlBackgroundView.contentView.bottomAnchor),

            leadingControlImageView.centerXAnchor.constraint(equalTo: leadingControlBackgroundView.contentView.centerXAnchor),
            leadingControlImageView.centerYAnchor.constraint(equalTo: leadingControlBackgroundView.contentView.centerYAnchor),

            inputTopConstraint,
            inputLeadingConstraint,
            inputBottomConstraint,
            bubbleHeightConstraint,

            accessoryClipView.topAnchor.constraint(equalTo: inputBackgroundView.contentView.topAnchor),
            accessoryClipView.leadingAnchor.constraint(equalTo: inputBackgroundView.contentView.leadingAnchor),
            accessoryClipView.trailingAnchor.constraint(equalTo: inputBackgroundView.contentView.trailingAnchor),
            accessoryClipHeightConstraint,
            accessoryPanelTopConstraint,
            accessoryPanel.leadingAnchor.constraint(equalTo: accessoryClipView.leadingAnchor),
            accessoryPanel.trailingAnchor.constraint(equalTo: accessoryClipView.trailingAnchor),
            accessoryPanel.heightAnchor.constraint(equalToConstant: ChatComposerAccessoryPanelView.height),

            textTopConstraint,
            textView.leadingAnchor.constraint(equalTo: inputBackgroundView.contentView.leadingAnchor, constant: Layout.textOuterInsets.left),
            textView.trailingAnchor.constraint(equalTo: inputBackgroundView.contentView.trailingAnchor, constant: -Layout.textOuterInsets.right),
            textView.bottomAnchor.constraint(equalTo: inputBackgroundView.contentView.bottomAnchor, constant: -Layout.textOuterInsets.bottom),

            placeholderTopConstraint,
            placeholderLabel.leadingAnchor.constraint(
                equalTo: inputBackgroundView.contentView.leadingAnchor,
                constant: Layout.textOuterInsets.left
            ),

            actionSlotTrailingConstraint,
            actionSlotView.bottomAnchor.constraint(equalTo: glassBackgroundContainerView.contentView.bottomAnchor),
            actionSlotView.widthAnchor.constraint(equalToConstant: Layout.actionSlotWidth),
            actionSlotView.heightAnchor.constraint(equalToConstant: Layout.buttonSize),

            microphoneBackgroundView.leadingAnchor.constraint(equalTo: actionSlotView.leadingAnchor),
            microphoneBackgroundView.bottomAnchor.constraint(equalTo: actionSlotView.bottomAnchor),
            microphoneBackgroundView.widthAnchor.constraint(equalToConstant: Layout.buttonSize),
            microphoneBackgroundView.heightAnchor.constraint(equalToConstant: Layout.buttonSize),

            microphoneButton.topAnchor.constraint(equalTo: microphoneBackgroundView.contentView.topAnchor),
            microphoneButton.leadingAnchor.constraint(equalTo: microphoneBackgroundView.contentView.leadingAnchor),
            microphoneButton.trailingAnchor.constraint(equalTo: microphoneBackgroundView.contentView.trailingAnchor),
            microphoneButton.bottomAnchor.constraint(equalTo: microphoneBackgroundView.contentView.bottomAnchor),

            microphoneImageView.centerXAnchor.constraint(equalTo: microphoneBackgroundView.contentView.centerXAnchor),
            microphoneImageView.centerYAnchor.constraint(equalTo: microphoneBackgroundView.contentView.centerYAnchor),

            sendFillView.topAnchor.constraint(equalTo: actionSlotView.topAnchor, constant: 3),
            sendFillView.leadingAnchor.constraint(equalTo: actionSlotView.leadingAnchor, constant: 3),
            sendFillView.widthAnchor.constraint(equalToConstant: Layout.sendBackgroundSize.width),
            sendFillView.heightAnchor.constraint(equalToConstant: Layout.sendBackgroundSize.height),

            sendButton.topAnchor.constraint(equalTo: actionSlotView.topAnchor),
            sendButton.leadingAnchor.constraint(equalTo: actionSlotView.leadingAnchor),
            sendButton.trailingAnchor.constraint(equalTo: actionSlotView.trailingAnchor),
            sendButton.bottomAnchor.constraint(equalTo: actionSlotView.bottomAnchor),

            sendImageView.centerXAnchor.constraint(equalTo: sendFillView.centerXAnchor),
            sendImageView.centerYAnchor.constraint(equalTo: sendFillView.centerYAnchor)
        ])
        placeholderTrailingConstraint.isActive = true

        leadingControlButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if let onLeadingControlTap = self.onLeadingControlTap {
                onLeadingControlTap()
            } else {
                self.showTooltip(
                    text: "Функционал в разработке",
                    sourceView: self.leadingControlBackgroundView
                )
            }
        }, for: .touchUpInside)

        microphoneButton.addAction(UIAction { [weak self] _ in
            self?.showTooltip(
                text: "Функционал в разработке",
                sourceView: self?.microphoneBackgroundView
            )
        }, for: .touchUpInside)

        sendButton.addAction(UIAction { [weak self] _ in
            self?.handleSend()
        }, for: .touchUpInside)
        sendButton.addTarget(self, action: #selector(handleSendButtonPressDown), for: [.touchDown, .touchDragEnter])
        sendButton.addTarget(self, action: #selector(handleSendButtonPressUp), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])

        updateThemeIfNeeded()
        updateIdleCompression(animated: false)
        updateActionState(animated: false, force: true)

        if #available(iOS 17.0, *) {
            traitRegistration = registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
                self.updateThemeIfNeeded()
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        sendFillView.layer.cornerRadius = Layout.sendBackgroundSize.height * 0.5
        applySendButtonVisualState()
        updateTooltipLayoutIfNeeded()
        notifyHeightIfNeeded(for: bounds.width)
    }

    @available(iOS, introduced: 13.0, deprecated: 17.0)
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)

        guard #unavailable(iOS 17.0) else { return }
        guard previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle else {
            return
        }
        updateThemeIfNeeded()
    }

    deinit {
        tooltipDismissWorkItem?.cancel()
    }

    func apply(text: String, placeholder: String, isEditing: Bool) {
        updateThemeIfNeeded()

        let resolvedPlaceholder = placeholder.isEmpty ? "Сообщение" : placeholder
        placeholderLabel.text = resolvedPlaceholder
        textView.accessibilityHint = resolvedPlaceholder
        let hasText = !trimmedText(from: text).isEmpty
        let showsSend = showsSendAction(for: text)

        if textView.text != text {
            isUpdatingFromState = true
            textView.text = text
            isUpdatingFromState = false
        }

        if let theme = currentTheme {
            sendButton.isEnabled = isComposerInteractionEnabled && showsSend
            sendButton.isUserInteractionEnabled = isComposerInteractionEnabled && showsSend
            sendImageView.alpha = sendButton.isEnabled ? 1.0 : (isComposerInteractionEnabled ? 0.4 : 0.22)
            textView.keyboardAppearance = theme.keyboardAppearance
        }

        applyInputTextColors()

        placeholderLabel.isHidden = hasText
        textView.textContainerInset = effectiveTextInsets(hasText: showsSend)
        updateTextMetrics()
        updateActionState(animated: true)

        if isEditing && !textView.isFirstResponder {
            textView.becomeFirstResponder()
        }
    }

    func setInteractionEnabled(_ isEnabled: Bool) {
        guard isComposerInteractionEnabled != isEnabled else { return }
        isComposerInteractionEnabled = isEnabled

        if !isEnabled && textView.isFirstResponder {
            textView.resignFirstResponder()
        }

        textView.isEditable = isEnabled
        textView.isSelectable = isEnabled
        textView.isUserInteractionEnabled = isEnabled

        let hasText = showsSendAction(for: textView.text ?? "")
        sendButton.isEnabled = isEnabled && hasText
        sendButton.isUserInteractionEnabled = sendButton.isEnabled
        textView.alpha = isEnabled ? 1.0 : 0.55
        placeholderLabel.alpha = isEnabled ? 1.0 : 0.55
        sendImageView.alpha = sendButton.isEnabled ? 1.0 : (isEnabled ? 0.4 : 0.22)
    }

    func setKeyboardPresented(_ isPresented: Bool, animated: Bool) {
        setKeyboardPresence(isPresented ? 1.0 : 0.0, animated: animated)
    }

    func setKeyboardPresence(_ presence: CGFloat, animated: Bool = false) {
        let clamped = max(0.0, min(1.0, presence))
        guard abs(keyboardPresence - clamped) > 0.001 else { return }
        keyboardPresence = clamped
        updateIdleCompression(animated: animated)
    }

    func preferredHeight(for width: CGFloat) -> CGFloat {
        preferredHeight(for: width, text: textView.text ?? "")
    }

    func preferredHeight(for width: CGFloat, text: String) -> CGFloat {
        max(
            Layout.minPanelHeight,
            measuredBubbleHeight(for: width, text: text)
        )
    }

    func textViewDidChange(_ textView: UITextView) {
        guard !isUpdatingFromState else { return }

        placeholderLabel.isHidden = !trimmedText(from: textView.text).isEmpty
        updateTextMetrics()
        let shouldAnimateActionState = !suppressAnimatedActionStateUpdate
        suppressAnimatedActionStateUpdate = false
        updateActionState(animated: shouldAnimateActionState)
        onTextChanged?(textView.text)
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        onBeginEditing?()
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        onEndEditing?()
    }

    private func applyLeadingControl() {
        leadingControlImageView.image = leadingControl.image?.withRenderingMode(.alwaysTemplate)
        leadingControlImageView.tintColor = leadingControlTintColor(
            for: currentTheme ?? TelegramInputTheme.resolve(for: traitCollection)
        )
        leadingControlButton.accessibilityLabel = leadingControl.accessibilityLabel
        leadingControlButton.accessibilityTraits = leadingControl.isOn ? [.button, .selected] : .button
    }

    private func leadingControlTintColor(for theme: TelegramInputTheme) -> UIColor {
        leadingControl.isOn ? theme.panelControlAccentColor : theme.panelControlColor
    }

    private func updateThemeIfNeeded() {
        let theme = TelegramInputTheme.resolve(for: traitCollection)
        currentTheme = theme

        glassBackgroundContainerView.apply(style: traitCollection.userInterfaceStyle)

        leadingControlBackgroundView.apply(
            theme: theme,
            cornerRadius: Layout.fixedCornerRadius,
            isInteractive: true
        )
        inputBackgroundView.apply(
            theme: theme,
            cornerRadius: inputCornerRadius,
            isInteractive: true
        )
        microphoneBackgroundView.apply(
            theme: theme,
            cornerRadius: Layout.fixedCornerRadius,
            isInteractive: true
        )

        leadingControlImageView.tintColor = leadingControlTintColor(for: theme)
        microphoneImageView.tintColor = theme.panelControlColor
        sendFillView.backgroundColor = theme.panelControlAccentColor
        sendImageView.tintColor = theme.actionControlForegroundColor

        placeholderLabel.textColor = theme.inputPlaceholderColor
        textView.keyboardAppearance = theme.keyboardAppearance
        applyInputTextColors()
        textView.textContainerInset = effectiveTextInsets(hasText: lastKnownHasText)
        sizingTextView.textContainerInset = effectiveTextInsets(hasText: lastKnownHasText)
        placeholderTopConstraint.constant = placeholderTopOffset
        accessoryPanel.apply(colors: ChatComposerAccessoryColors(
            accent: theme.panelControlAccentColor,
            primaryText: theme.inputTextColor,
            control: theme.inputPlaceholderColor
        ))
    }

    private struct IdleCompressionValues: Equatable {
        let verticalInset: CGFloat
        let horizontalInset: CGFloat
        let minBubbleHeight: CGFloat
        let cornerRadius: CGFloat
        let textInnerTop: CGFloat
    }

    private func mixIdle(compact: CGFloat, presented: CGFloat) -> CGFloat {
        compact + (presented - compact) * keyboardPresence
    }

    private var inputCornerRadius: CGFloat {
        mixIdle(
            compact: Layout.fixedCornerRadius - Layout.compactIdleVerticalInset,
            presented: Layout.fixedCornerRadius
        )
    }

    private var minBubbleHeightForCurrentState: CGFloat {
        mixIdle(compact: Layout.compactIdleMinBubbleHeight, presented: Layout.minBubbleHeight)
    }

    private var currentTextInnerInsets: UIEdgeInsets {
        let compact = Layout.compactIdleTextInnerInsets
        let presented = Layout.textInnerInsets
        return UIEdgeInsets(
            top: mixIdle(compact: compact.top, presented: presented.top),
            left: mixIdle(compact: compact.left, presented: presented.left),
            bottom: mixIdle(compact: compact.bottom, presented: presented.bottom),
            right: mixIdle(compact: compact.right, presented: presented.right)
        )
    }

    private func updateIdleCompression(animated: Bool) {
        let verticalInset = mixIdle(compact: Layout.compactIdleVerticalInset, presented: 0.0)

        let derived = IdleCompressionValues(
            verticalInset: verticalInset,
            horizontalInset: mixIdle(compact: Layout.compactIdleHorizontalInset, presented: 0.0),
            minBubbleHeight: minBubbleHeightForCurrentState,
            cornerRadius: inputCornerRadius,
            textInnerTop: currentTextInnerInsets.top
        )
        guard appliedIdleCompression != derived else { return }
        appliedIdleCompression = derived

        let applyChanges = {
            self.inputTopConstraint.constant = verticalInset
            self.inputBottomConstraint.constant = -verticalInset
            let horizontalInset = self.mixIdle(
                compact: Layout.compactIdleHorizontalInset,
                presented: 0.0
            )
            self.leadingControlLeadingConstraint.constant = Layout.screenSideInset + horizontalInset
            self.actionSlotTrailingConstraint.constant = -(Layout.screenSideInset + horizontalInset)
            self.inputLeadingConstraint.constant = Layout.interItemSpacing
            self.inputTrailingToSuperviewConstraint.constant = -Layout.screenSideInset
            self.inputTrailingToActionSlotConstraint.constant = -Layout.interItemSpacing
            self.bubbleHeightConstraint.constant = self.minBubbleHeightForCurrentState + self.accessoryHeight
            self.textView.textContainerInset = self.effectiveTextInsets(hasText: self.lastKnownHasText)
            self.sizingTextView.textContainerInset = self.effectiveTextInsets(hasText: self.lastKnownHasText)
            self.placeholderTopConstraint.constant = self.placeholderTopOffset
            if let theme = self.currentTheme {
                self.inputBackgroundView.apply(
                    theme: theme,
                    cornerRadius: self.inputCornerRadius,
                    isInteractive: true
                )
            }
            self.invalidateIntrinsicContentSize()
            self.layoutIfNeeded()
        }

        if animated, window != nil {
            UIView.animate(
                withDuration: 0.22,
                delay: 0.0,
                options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseInOut],
                animations: applyChanges
            )
        } else {
            applyChanges()
        }
    }

    private func reservedActionTextInset(hasText: Bool) -> CGFloat {
        hasText ? Layout.reservedActionTextInset : 0.0
    }

    private func effectiveTextInsets(hasText: Bool) -> UIEdgeInsets {
        var insets = currentTextInnerInsets
        insets.right = reservedActionTextInset(hasText: hasText)
        return insets
    }

    private func measuredBubbleHeight(for width: CGFloat, text: String) -> CGFloat {
        let hasText = showsSendAction(for: text)
        let availableBubbleWidth = width
            - Layout.screenSideInset * 2
            - Layout.buttonSize
            - Layout.interItemSpacing
            - (hasText ? 0.0 : Layout.actionSlotWidth + Layout.interItemSpacing)

        guard availableBubbleWidth > 0 else {
            return Layout.minBubbleHeight + accessoryHeight
        }

        let textViewWidth = max(
            1,
            availableBubbleWidth - Layout.textOuterInsets.left - Layout.textOuterInsets.right
        )
        let measuredTextViewHeight = measuredTextViewHeight(
            for: text,
            width: textViewWidth,
            hasText: hasText
        )
        let singleLineHeight = ceil(Layout.font.lineHeight + 2.0)
        let maxTextViewHeight = ceil(
            singleLineHeight * Layout.maxLines
                + effectiveTextInsets(hasText: hasText).top
                + effectiveTextInsets(hasText: hasText).bottom
        )
        let cappedTextViewHeight = min(measuredTextViewHeight, maxTextViewHeight)

        return max(
            minBubbleHeightForCurrentState,
            cappedTextViewHeight + Layout.textOuterInsets.top + Layout.textOuterInsets.bottom
        ) + accessoryHeight
    }

    private var placeholderTopOffset: CGFloat {
        Layout.textOuterInsets.top + currentTextInnerInsets.top + accessoryHeight
    }

    func setAccessoryShown(_ shown: Bool, animated: Bool) {
        guard shown != isAccessoryShown else { return }
        isAccessoryShown = shown
        let height = ChatComposerAccessoryPanelView.height

        if shown {
            UIView.performWithoutAnimation {
                accessoryPanel.isHidden = false
                accessoryPanel.alpha = animated ? 0 : 1
                accessoryPanelTopConstraint.constant = -height
                accessoryClipView.layoutIfNeeded()
            }
            accessoryPanelTopConstraint.constant = 0
            if animated {
                accessoryPanel.animateAppearance()
            }
        } else {
            accessoryPanelTopConstraint.constant = -height
            let panel = accessoryPanel
            let finish = { [weak self] in
                guard let self, !self.isAccessoryShown else { return }
                panel.isHidden = true
            }
            if animated {
                panel.animateDisappearance(completion: finish)
            } else {
                panel.alpha = 0
                finish()
            }
        }

        accessoryClipHeightConstraint.constant = accessoryHeight
        textTopConstraint.constant = Layout.textOuterInsets.top + accessoryHeight
        placeholderTopConstraint.constant = placeholderTopOffset
        updateTextMetrics()
    }
    
    private func measuredTextViewHeight(for text: String, width: CGFloat, hasText: Bool) -> CGFloat {
        let fittingText = text.isEmpty ? " " : text
        let textInsets = effectiveTextInsets(hasText: hasText)
        if sizingTextView.textContainerInset != textInsets {
            sizingTextView.textContainerInset = textInsets
        }
        if sizingTextView.text != fittingText {
            sizingTextView.text = fittingText
        }
        return ceil(
            sizingTextView.sizeThatFits(
                CGSize(width: width, height: .greatestFiniteMagnitude)
            ).height
        )
    }

    private func updateTextMetrics() {
        let targetWidth = bounds.width > 0 ? bounds.width : UIScreen.main.bounds.width
        let currentText = textView.text ?? ""
        let hasText = showsSendAction(for: currentText)
        let bubbleHeight = measuredBubbleHeight(for: targetWidth, text: currentText)
        let bubbleHeightChanged = abs(bubbleHeightConstraint.constant - bubbleHeight) > 0.5
        if bubbleHeightChanged {
            bubbleHeightConstraint.constant = bubbleHeight
        }

        let availableBubbleWidth = max(
            1,
            targetWidth
                - Layout.screenSideInset * 2
                - Layout.buttonSize
                - Layout.interItemSpacing
                - (hasText ? 0.0 : Layout.actionSlotWidth + Layout.interItemSpacing)
        )
        let textViewWidth = max(
            1,
            availableBubbleWidth - Layout.textOuterInsets.left - Layout.textOuterInsets.right
        )
        let measuredTextViewHeight = measuredTextViewHeight(
            for: currentText,
            width: textViewWidth,
            hasText: hasText
        )
        let singleLineHeight = ceil(Layout.font.lineHeight + 2.0)
        let maxTextViewHeight = ceil(
            singleLineHeight * Layout.maxLines
                + effectiveTextInsets(hasText: hasText).top
                + effectiveTextInsets(hasText: hasText).bottom
        )
        let shouldScrollText = measuredTextViewHeight > maxTextViewHeight + 0.5
        let scrollModeChanged = textView.isScrollEnabled != shouldScrollText
        if scrollModeChanged {
            textView.isScrollEnabled = shouldScrollText
        }

        if bubbleHeightChanged || scrollModeChanged {
            invalidateIntrinsicContentSize()
            setNeedsLayout()
        }
        notifyHeightIfNeeded(for: targetWidth)
    }

    override var intrinsicContentSize: CGSize {
        let width = bounds.width > 0 ? bounds.width : UIScreen.main.bounds.width
        return CGSize(width: UIView.noIntrinsicMetric, height: preferredHeight(for: width))
    }

    private func updateActionState(animated: Bool, force: Bool = false) {
        let hasText = showsSendAction(for: textView.text ?? "")
        let visibilityChanged = lastActionVisibilityState != hasText
        lastActionVisibilityState = hasText
        lastKnownHasText = hasText
        textView.textContainerInset = effectiveTextInsets(hasText: hasText)
        placeholderTrailingConstraint.constant = -(Layout.textOuterInsets.right + reservedActionTextInset(hasText: hasText))
        inputTrailingToSuperviewConstraint.isActive = hasText
        inputTrailingToActionSlotConstraint.isActive = !hasText
        
        if !visibilityChanged && !force {
            sendButton.isEnabled = isComposerInteractionEnabled && hasText
            sendButton.isUserInteractionEnabled = isComposerInteractionEnabled && hasText
            microphoneButton.isUserInteractionEnabled = !hasText
            isSendButtonVisible = hasText
            applySendButtonVisualState()
            return
        }

        let wasVisible = isSendButtonVisible
        isSendButtonVisible = hasText

        if hasText && !wasVisible {
            animateSendIconEntrance()
        }

        let animations = {
            self.applySendButtonVisualState()
            self.sendButton.isEnabled = self.isComposerInteractionEnabled && hasText
            self.sendButton.isUserInteractionEnabled = self.isComposerInteractionEnabled && hasText

            self.microphoneBackgroundView.alpha = hasText ? 0.0 : 1.0
            self.microphoneBackgroundView.transform = hasText
                ? self.hiddenMicrophoneTransform()
                : .identity
            self.microphoneButton.alpha = hasText ? 0.001 : 1.0
            self.microphoneButton.isUserInteractionEnabled = !hasText
            self.layoutIfNeeded()
        }

        if animated && visibilityChanged {
            UIView.animate(
                withDuration: Self.heightChangeDuration,
                delay: 0,
                options: [.beginFromCurrentState, .curveEaseInOut, .allowUserInteraction],
                animations: animations
            )
        } else {
            animations()
        }
    }

    private func trimmedText(from text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @objc
    private func handleSendButtonPressDown() {
        guard sendButton.isUserInteractionEnabled else { return }
        setSendButtonPressed(true, animated: true)
    }

    @objc
    private func handleSendButtonPressUp() {
        setSendButtonPressed(false, animated: true)
    }

    private func setSendButtonPressed(_ pressed: Bool, animated: Bool) {
        guard isSendButtonPressed != pressed else { return }
        isSendButtonPressed = pressed

        if animated {
            UIView.animate(
                withDuration: pressed ? 0.4 : 0.25,
                delay: 0,
                options: [.beginFromCurrentState, .curveEaseOut, .allowUserInteraction],
                animations: {
                    self.applySendButtonVisualState()
                }
            )
        } else {
            applySendButtonVisualState()
        }
    }

    private func applySendButtonVisualState() {
        let pressedScale: CGFloat = isSendButtonPressed && isSendButtonVisible ? 0.75 : 1.0
        let visibleTransform = CGAffineTransform(scaleX: pressedScale, y: pressedScale)
        let transform = isSendButtonVisible ? visibleTransform : hiddenSendTransform()

        sendFillView.alpha = isSendButtonVisible ? 1.0 : 0.0
        sendFillView.transform = transform
        sendButton.alpha = isSendButtonVisible ? 1.0 : 0.001
        sendImageView.alpha = isSendButtonVisible ? 1.0 : 0.0
        sendImageView.transform = .identity
    }

    private func hiddenSendTransform() -> CGAffineTransform {
        CGAffineTransform(translationX: 10.0, y: 0.0).scaledBy(x: 0.86, y: 0.86)
    }

    private func hiddenMicrophoneTransform() -> CGAffineTransform {
        CGAffineTransform(translationX: 10.0, y: 0.0).scaledBy(x: 0.86, y: 0.86)
    }

    private func animateSendIconEntrance() {
        sendImageView.layer.removeAnimation(forKey: "telegram.sendIconEntrance")
        let animation = CABasicAnimation(keyPath: "position")
        animation.duration = 0.2
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        animation.isAdditive = true
        animation.fromValue = CGPoint(x: -22.0, y: 18.0)
        animation.toValue = CGPoint.zero
        sendImageView.layer.add(animation, forKey: "telegram.sendIconEntrance")
    }

    private func handleSend() {
        guard showsSendAction(for: textView.text ?? "") else {
            return
        }
        onSend?()
    }

    private func showTooltip(text: String, sourceView: UIView?) {
        guard let sourceView,
              let window = window ?? sourceView.window else {
            return
        }

        tooltipDismissWorkItem?.cancel()
        activeTooltipSourceView = sourceView

        let tooltipView: TelegramInputTooltipView
        if let activeTooltipView {
            tooltipView = activeTooltipView
            tooltipView.update(text: text)
        } else {
            tooltipView = TelegramInputTooltipView(text: text)
            tooltipView.alpha = 0.0
            tooltipView.transform = CGAffineTransform(scaleX: 0.92, y: 0.92).translatedBy(x: 0, y: 6)
            window.addSubview(tooltipView)
            activeTooltipView = tooltipView

            UIView.animate(
                withDuration: 0.18,
                delay: 0,
                options: [.beginFromCurrentState, .curveEaseOut],
                animations: {
                    tooltipView.alpha = 1.0
                    tooltipView.transform = .identity
                }
            )
        }

        updateTooltipLayoutIfNeeded()

        let dismissWorkItem = DispatchWorkItem { [weak self] in
            self?.dismissTooltip(animated: true)
        }
        tooltipDismissWorkItem = dismissWorkItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: dismissWorkItem)
    }

    private func updateTooltipLayoutIfNeeded() {
        guard let tooltipView = activeTooltipView,
              let sourceView = activeTooltipSourceView,
              let window = tooltipView.superview else {
            return
        }

        let sourceFrame = sourceView.convert(sourceView.bounds, to: window)
        let maxWidth = min(220, window.bounds.width - 16)
        let tooltipSize = tooltipView.preferredSize(constrainedTo: maxWidth)
        let centeredX = sourceFrame.midX - tooltipSize.width * 0.5
        let clampedX = floor(
            min(
                max(TelegramInputTooltipView.Layout.horizontalPadding, centeredX),
                window.bounds.width - tooltipSize.width - TelegramInputTooltipView.Layout.horizontalPadding
            )
        )

        let topInset = window.safeAreaInsets.top
        let bottomInset = window.safeAreaInsets.bottom
        let canPlaceAbove = sourceFrame.minY - 54.0 > topInset
        let originY: CGFloat
        let arrowOnBottom: Bool
        if canPlaceAbove {
            originY = sourceFrame.minY - tooltipSize.height - TelegramInputTooltipView.Layout.sourceSpacing
            arrowOnBottom = true
        } else {
            originY = min(
                window.bounds.height - bottomInset - tooltipSize.height,
                sourceFrame.maxY + TelegramInputTooltipView.Layout.sourceSpacing
            )
            arrowOnBottom = false
        }

        tooltipView.frame = CGRect(
            x: clampedX,
            y: floor(originY),
            width: ceil(tooltipSize.width),
            height: ceil(tooltipSize.height)
        )
        tooltipView.updateArrow(relativePosition: sourceFrame.midX - clampedX, onBottom: arrowOnBottom)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { dismissTooltip(animated: false) }
    }

    private func dismissTooltip(animated: Bool) {
        tooltipDismissWorkItem?.cancel()
        tooltipDismissWorkItem = nil

        guard let tooltipView = activeTooltipView else {
            activeTooltipSourceView = nil
            return
        }

        activeTooltipView = nil
        activeTooltipSourceView = nil

        let completion: (Bool) -> Void = { _ in
            tooltipView.removeFromSuperview()
        }

        if animated {
            UIView.animate(
                withDuration: 0.16,
                delay: 0,
                options: [.beginFromCurrentState, .curveEaseIn],
                animations: {
                    tooltipView.alpha = 0.0
                    tooltipView.transform = CGAffineTransform(scaleX: 0.94, y: 0.94).translatedBy(x: 0, y: -4)
                },
                completion: completion
            )
        } else {
            completion(true)
        }
    }

    private func notifyHeightIfNeeded(for width: CGFloat) {
        let resolvedWidth = width > 0 ? width : UIScreen.main.bounds.width
        let height = preferredHeight(for: resolvedWidth)
        let scale = max(1.0, UIScreen.main.scale)
        let roundedHeight = (height * scale).rounded() / scale
        guard lastReportedHeight != roundedHeight else { return }
        lastReportedHeight = roundedHeight
        onHeightChanged?(roundedHeight)
    }
}
