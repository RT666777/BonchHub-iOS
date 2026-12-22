import UIKit
import WebKit

enum UserMessagingTelegramNavigationStyle {
    static let usesSystemLiquidGlass = true

    static var usesNativeGlass: Bool {
        if #available(iOS 26.0, *) {
            return usesSystemLiquidGlass
        }
        return false
    }

    @available(iOS 26.0, *)
    static func headerGlassEffect(isInteractive: Bool) -> UIGlassEffect {
        let effect = UIGlassEffect(style: .clear)
        effect.isInteractive = isInteractive
        return effect
    }

    static let buttonColor = UIColor(rgb: 0x007AFF)
    static let backButtonFont = UIFont.systemFont(ofSize: 17.0, weight: .regular)
    static let titleFont = UIFont.monospacedDigitSystemFont(ofSize: 17.0, weight: .semibold)
    static let subtitleFont = UIFont.systemFont(ofSize: 12.0, weight: .regular)
    static let separatorColor = UIColor { traitCollection in
        traitCollection.userInterfaceStyle == .dark
            ? UIColor(rgb: 0x545458, alpha: 0.55)
            : UIColor(rgb: 0xC8C7CC)
    }
    static let backgroundTint = UIColor { traitCollection in
        traitCollection.userInterfaceStyle == .dark
            ? UIColor(rgb: 0x1D1D1D, alpha: 0.9)
            : UIColor(rgb: 0xF2F2F2, alpha: 0.9)
    }
    static let titleColor = UIColor { traitCollection in
        traitCollection.userInterfaceStyle == .dark ? .white : .black
    }
    static let backArrowColor = UIColor { traitCollection in
        traitCollection.userInterfaceStyle == .dark ? .white : .black
    }
    static let subtitleColor = UIColor { traitCollection in
        traitCollection.userInterfaceStyle == .dark
            ? UIColor(rgb: 0xFFFFFF, alpha: 0.5)
            : UIColor(rgb: 0x7E8791)
    }
    static let titleBackgroundTint = UIColor { traitCollection in
        traitCollection.userInterfaceStyle == .dark
            ? UIColor(rgb: 0x2C2C2E, alpha: 0.68)
            : UIColor(rgb: 0xFFFFFF, alpha: 0.58)
    }

    static func pinnedInterfaceStyle(for traitCollection: UITraitCollection) -> UIUserInterfaceStyle {
        traitCollection.userInterfaceStyle == .dark ? .dark : .light
    }

    static func resolvedColor(_ color: UIColor, for traitCollection: UITraitCollection) -> UIColor {
        color.resolvedColor(with: traitCollection)
    }

    static func nativeGlassTintColor(for traitCollection: UITraitCollection) -> UIColor {
        traitCollection.userInterfaceStyle == .dark
            ? UIColor(white: 0.0, alpha: 0.12)
            : UIColor(white: 1.0, alpha: 0.14)
    }

    static func blurEffect(for traitCollection: UITraitCollection) -> UIBlurEffect {
        if traitCollection.userInterfaceStyle == .dark {
            return UIBlurEffect(style: .systemChromeMaterialDark)
        } else {
            return UIBlurEffect(style: .systemChromeMaterialLight)
        }
    }

    static func titleBackgroundEffect(for traitCollection: UITraitCollection) -> UIBlurEffect {
        if traitCollection.userInterfaceStyle == .dark {
            return UIBlurEffect(style: .systemThinMaterialDark)
        } else {
            return UIBlurEffect(style: .systemThinMaterialLight)
        }
    }

    static func legacyGlassFillColor(for traitCollection: UITraitCollection) -> UIColor {
        traitCollection.userInterfaceStyle == .dark
            ? UIColor(white: 0.11, alpha: 0.72)
            : UIColor(white: 0.96, alpha: 0.36)
    }

    static func compactBackArrowImage(color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 13.0, height: 22.0), format: format)
        return renderer.image { context in
            let cgContext = context.cgContext
            cgContext.setStrokeColor(color.cgColor)
            cgContext.setLineWidth(2.0)
            cgContext.setLineCap(.round)
            cgContext.setLineJoin(.round)
            cgContext.move(to: CGPoint(x: 10.0, y: 3.0))
            cgContext.addLine(to: CGPoint(x: 2.4, y: 11.0))
            cgContext.addLine(to: CGPoint(x: 10.0, y: 19.0))
            cgContext.strokePath()
        }
    }

    static func nativeBackArrowImage(color: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 44.0, height: 44.0), format: format)
        return renderer.image { context in
            let cgContext = context.cgContext
            cgContext.clear(CGRect(x: 0.0, y: 0.0, width: 44.0, height: 44.0))
            cgContext.setStrokeColor(color.cgColor)
            cgContext.setLineWidth(2.0)
            cgContext.setLineCap(.round)
            cgContext.setLineJoin(.round)
            cgContext.move(to: CGPoint(x: 24.6, y: 14.0))
            cgContext.addLine(to: CGPoint(x: 17.0, y: 22.0))
            cgContext.addLine(to: CGPoint(x: 24.6, y: 30.0))
            cgContext.strokePath()
        }
    }
}

final class UserMessagingTelegramGlassBackgroundView: UIView {
    let contentView = UIView()

    private let clippingView = UIView()
    private let legacyBlurView = UIVisualEffectView()
    private let shadowView = UIImageView()
    private let foregroundView = UIImageView()
    private var nativeGlassView: UIVisualEffectView?
    private var contentInClippingConstraints: [NSLayoutConstraint] = []
    private var contentInNativeConstraints: [NSLayoutConstraint] = []
    private var currentCornerRadius: CGFloat = 0.0
    private var currentIsInteractive = false
    private var isConfigured = false

    private struct AppliedGlass: Equatable {
        let usesNativeGlass: Bool
        let pinnedStyle: UIUserInterfaceStyle
        let isInteractive: Bool
    }

    private var appliedGlass: AppliedGlass?
    private var appliedCornerRadius: CGFloat?
    private var appliedLegacyArt: (cornerRadius: CGFloat, isDark: Bool)?
    var prefersNativeGlass = true {
        didSet {
            if prefersNativeGlass != oldValue {
                updateLayerState()
            }
        }
    }

    var isGlassHidden = false {
        didSet {
            guard isGlassHidden != oldValue else { return }
            UIView.performWithoutAnimation {
                applyGlassVisibility()
            }
        }
    }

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
        updateLayerState()
    }

    func apply(cornerRadius: CGFloat, isInteractive: Bool) {
        currentCornerRadius = cornerRadius
        currentIsInteractive = isInteractive
        isConfigured = true
        updateLayerState()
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

    private func updateLayerState() {
        guard isConfigured else { return }

        let interfaceStyle = traitCollection.userInterfaceStyle
        let pinnedStyle = UserMessagingTelegramNavigationStyle.pinnedInterfaceStyle(for: traitCollection)
        let usesNativeGlass = UserMessagingTelegramNavigationStyle.usesNativeGlass && prefersNativeGlass
        let glass = AppliedGlass(
            usesNativeGlass: usesNativeGlass,
            pinnedStyle: pinnedStyle,
            isInteractive: currentIsInteractive
        )
        let glassChanged = appliedGlass != glass
        if glassChanged {
            appliedGlass = glass
            appliedCornerRadius = nil
        }

        if #available(iOS 26.0, *), usesNativeGlass {
            let nativeGlassView: UIVisualEffectView
            if let current = self.nativeGlassView {
                nativeGlassView = current
            } else {
                nativeGlassView = UIVisualEffectView()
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

            if glassChanged {
                nativeGlassView.overrideUserInterfaceStyle = pinnedStyle
                clippingView.clipsToBounds = false
                nativeGlassView.layer.cornerCurve = .continuous
                nativeGlassView.clipsToBounds = true
                nativeGlassView.contentView.layer.cornerRadius = 0.0
                nativeGlassView.contentView.clipsToBounds = false
                nativeGlassView.isHidden = false
                legacyBlurView.isHidden = true
                shadowView.isHidden = true
                foregroundView.isHidden = true
                applyGlassVisibility()
            }

            if appliedCornerRadius != currentCornerRadius {
                appliedCornerRadius = currentCornerRadius
                nativeGlassView.layer.cornerRadius = currentCornerRadius
            }
        } else {
            nativeGlassView?.isHidden = true
            moveContentView(to: clippingView)

            if glassChanged {
                clippingView.clipsToBounds = true
                legacyBlurView.isHidden = false
                shadowView.isHidden = false
                foregroundView.isHidden = false
                clippingView.bringSubviewToFront(contentView)

                legacyBlurView.effect = UserMessagingTelegramNavigationStyle.blurEffect(for: traitCollection)
                legacyBlurView.overrideUserInterfaceStyle = pinnedStyle
                applyGlassVisibility()
            }

            if appliedCornerRadius != currentCornerRadius {
                appliedCornerRadius = currentCornerRadius
                clippingView.layer.cornerRadius = currentCornerRadius
                contentView.layer.cornerRadius = currentCornerRadius
            }

            let isDark = interfaceStyle == .dark
            guard appliedLegacyArt == nil
                || appliedLegacyArt!.cornerRadius != currentCornerRadius
                || appliedLegacyArt!.isDark != isDark else {
                updateLegacyArtFrames()
                return
            }
            appliedLegacyArt = (currentCornerRadius, isDark)

            let shadowInset: CGFloat = 32.0
            let shadowInnerInset: CGFloat = 0.5
            let shadowSide = shadowInset * 2.0 + currentCornerRadius * 2.0
            shadowView.image = UserMessagingTelegramGlassBackgroundView.generateImage(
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

            let fillColor = UserMessagingTelegramNavigationStyle.legacyGlassFillColor(for: traitCollection)
            foregroundView.image = UserMessagingTelegramGlassBackgroundView.generateLegacyGlassImage(
                size: CGSize(width: currentCornerRadius * 2.0, height: currentCornerRadius * 2.0),
                inset: shadowInset,
                borderWidthFactor: 1.0,
                isDark: isDark,
                fillColor: fillColor
            )
        }

        updateLegacyArtFrames()
    }

    private func applyGlassVisibility() {
        contentView.isHidden = isGlassHidden
        guard let appliedGlass else { return }
        if appliedGlass.usesNativeGlass {
            if #available(iOS 26.0, *) {
                nativeGlassView?.effect = isGlassHidden
                    ? nil
                    : UserMessagingTelegramNavigationStyle.headerGlassEffect(isInteractive: currentIsInteractive)
            }
        } else {
            clippingView.isHidden = isGlassHidden
            shadowView.isHidden = isGlassHidden
        }
    }

    private func updateLegacyArtFrames() {
        let shadowInset: CGFloat = 32.0
        let expanded = bounds.insetBy(dx: -shadowInset, dy: -shadowInset)
        guard shadowView.frame != expanded else { return }
        shadowView.frame = expanded
        foregroundView.frame = expanded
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
        renderSize.width += inset * 2.0
        renderSize.height += inset * 2.0
        let renderer = UIGraphicsImageRenderer(size: renderSize)
        return renderer.image { rendererContext in
            let context = rendererContext.cgContext
            let rect = CGRect(origin: CGPoint(x: inset, y: inset), size: size)

            context.clear(CGRect(origin: .zero, size: renderSize))

            let spreadRect = rect.insetBy(dx: 0.5, dy: 0.5)
            let spreadPath = UIBezierPath(
                roundedRect: spreadRect,
                cornerRadius: min(spreadRect.width, spreadRect.height) * 0.5
            )
            context.saveGState()
            context.addPath(spreadPath.cgPath)
            context.clip()
            context.setFillColor(fillColor.cgColor)
            context.fill(rect)
            context.restoreGState()

            let cleanRect = rect.insetBy(dx: 1.0, dy: 1.0)
            let cleanPath = UIBezierPath(
                roundedRect: cleanRect,
                cornerRadius: min(cleanRect.width, cleanRect.height) * 0.5
            )
            context.saveGState()
            context.addPath(cleanPath.cgPath)
            context.clip()

            let colors: [CGColor] = isDark
                ? [
                    UIColor(white: 1.0, alpha: 0.22 * borderWidthFactor).cgColor,
                    UIColor(white: 1.0, alpha: 0.08 * borderWidthFactor).cgColor,
                    UIColor(white: 1.0, alpha: 0.04 * borderWidthFactor).cgColor
                ]
                : [
                    UIColor(white: 1.0, alpha: 0.7 * borderWidthFactor).cgColor,
                    UIColor(white: 1.0, alpha: 0.18 * borderWidthFactor).cgColor,
                    UIColor(white: 1.0, alpha: 0.08 * borderWidthFactor).cgColor
                ]
            let locations: [CGFloat] = [0.0, 0.5, 1.0]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: locations) {
                context.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: rect.midX, y: rect.minY),
                    end: CGPoint(x: rect.midX, y: rect.maxY),
                    options: []
                )
            }
            context.restoreGState()
        }.resizableImage(
            withCapInsets: UIEdgeInsets(
                top: inset + size.height * 0.5,
                left: inset + size.width * 0.5,
                bottom: inset + size.height * 0.5,
                right: inset + size.width * 0.5
            ),
            resizingMode: .stretch
        )
    }
}

final class UserMessagingTelegramGlassContainerView: UIView {
    let contentView: UIView

    private let nativeView: UIVisualEffectView?
    private let legacyContentView: UIView?

    override init(frame: CGRect) {
        if #available(iOS 26.0, *), UserMessagingTelegramNavigationStyle.usesSystemLiquidGlass {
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
        clipsToBounds = false

        if let nativeView {
            addSubview(nativeView)
        } else if let legacyContentView {
            addSubview(legacyContentView)
        }

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.setNeedsLayout()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        if let nativeView {
            nativeView.frame = bounds
            nativeView.overrideUserInterfaceStyle = UserMessagingTelegramNavigationStyle.pinnedInterfaceStyle(for: traitCollection)
        } else if let legacyContentView {
            legacyContentView.frame = bounds
        }
    }

}

final class UserMessagingTelegramGlassCapsuleView: UIView {
    private let backgroundView = UserMessagingTelegramGlassBackgroundView()
    let contentView = UIView()
    private let touchSurface = UIControl()
    weak var tapTarget: UIControl?
    var glassIsInteractive = false {
        didSet {
            if glassIsInteractive != oldValue {
                isUserInteractionEnabled = glassIsInteractive && UserMessagingTelegramNavigationStyle.usesNativeGlass
                setNeedsLayout()
            }
        }
    }
    var isGlassHidden: Bool {
        get { backgroundView.isGlassHidden }
        set { backgroundView.isGlassHidden = newValue }
    }
    var prefersNativeGlass = true {
        didSet {
            if prefersNativeGlass != oldValue {
                backgroundView.prefersNativeGlass = prefersNativeGlass
                setNeedsLayout()
            }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)

        isUserInteractionEnabled = false
        clipsToBounds = false

        addSubview(backgroundView)
        backgroundView.prefersNativeGlass = prefersNativeGlass
        backgroundView.contentView.addSubview(contentView)
        touchSurface.isExclusiveTouch = true
        touchSurface.addAction(UIAction { [weak self] _ in
            self?.tapTarget?.sendActions(for: .touchUpInside)
        }, for: .touchUpInside)
        backgroundView.contentView.addSubview(touchSurface)

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.setNeedsLayout()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        backgroundView.frame = bounds
        backgroundView.apply(cornerRadius: bounds.height * 0.5, isInteractive: glassIsInteractive)
        let contentBounds = CGRect(origin: .zero, size: bounds.size)
        contentView.frame = contentBounds
        touchSurface.frame = contentBounds
    }
}

final class UserMessagingTelegramBackButtonView: UIButton {
    private let backgroundView = UserMessagingTelegramGlassCapsuleView()
    private let arrowView = UIImageView()
    private let titleTextLabel = UILabel()
    private let titleText: String?

    init(title: String?) {
        self.titleText = title
        super.init(frame: .zero)

        isExclusiveTouch = true
        accessibilityTraits = .button
        accessibilityLabel = title?.isEmpty == false ? title : "Назад"
        backgroundView.glassIsInteractive = true
        backgroundView.tapTarget = self

        arrowView.image = UserMessagingTelegramNavigationStyle.compactBackArrowImage(
            color: UserMessagingTelegramNavigationStyle.resolvedColor(
                UserMessagingTelegramNavigationStyle.backArrowColor,
                for: traitCollection
            )
        )
        arrowView.contentMode = .center

        titleTextLabel.text = title
        titleTextLabel.font = UserMessagingTelegramNavigationStyle.backButtonFont
        titleTextLabel.textColor = UserMessagingTelegramNavigationStyle.buttonColor
        titleTextLabel.isHidden = title?.isEmpty != false

        addSubview(backgroundView)
        addSubview(arrowView)
        addSubview(titleTextLabel)

        if #available(iOS 17.0, *) {
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
                self.refreshAppearance()
            }
        }

        refreshAppearance()

        if #available(iOS 26.0, *), UserMessagingTelegramNavigationStyle.usesSystemLiquidGlass {
            applyNativeConfiguration()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isHighlighted: Bool {
        didSet {
            if !UserMessagingTelegramNavigationStyle.usesSystemLiquidGlass {
                alpha = isHighlighted ? 0.4 : 1.0
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if #available(iOS 26.0, *), UserMessagingTelegramNavigationStyle.usesSystemLiquidGlass {
            backgroundView.isHidden = true
            arrowView.isHidden = true
            titleTextLabel.isHidden = true
        } else {
            backgroundView.isHidden = false
            arrowView.isHidden = false
            titleTextLabel.isHidden = titleText?.isEmpty != false
            backgroundView.frame = bounds
        }

        let arrowSize = CGSize(width: 13.0, height: 22.0)
        if !titleTextLabel.isHidden {
            let titleSize = titleTextLabel.sizeThatFits(CGSize(width: 120.0, height: bounds.height))
            arrowView.frame = CGRect(
                x: 8.0,
                y: floor((bounds.height - arrowSize.height) * 0.5),
                width: arrowSize.width,
                height: arrowSize.height
            )
            titleTextLabel.frame = CGRect(
                x: 27.0,
                y: floor((bounds.height - titleSize.height) * 0.5),
                width: titleSize.width,
                height: titleSize.height
            )
        } else {
            arrowView.frame = CGRect(
                x: floor((bounds.width - arrowSize.width) * 0.5),
                y: floor((bounds.height - arrowSize.height) * 0.5),
                width: arrowSize.width,
                height: arrowSize.height
            )
        }
    }

    override var intrinsicContentSize: CGSize {
        guard let titleText, !titleText.isEmpty else {
            return CGSize(width: 44.0, height: 44.0)
        }
        let titleWidth = ceil((titleText as NSString).size(withAttributes: [
            .font: UserMessagingTelegramNavigationStyle.backButtonFont
        ]).width)
        return CGSize(width: titleWidth + 35.0, height: 44.0)
    }

    private func refreshAppearance() {
        arrowView.image = UserMessagingTelegramNavigationStyle.compactBackArrowImage(
            color: UserMessagingTelegramNavigationStyle.resolvedColor(
                UserMessagingTelegramNavigationStyle.backArrowColor,
                for: traitCollection
            )
        )
        titleTextLabel.textColor = UserMessagingTelegramNavigationStyle.buttonColor
        backgroundView.setNeedsLayout()

        if #available(iOS 26.0, *), UserMessagingTelegramNavigationStyle.usesSystemLiquidGlass {
            applyNativeConfiguration()
        }
    }

    @available(iOS 26.0, *)
    private func applyNativeConfiguration() {
        let arrowColor = UserMessagingTelegramNavigationStyle.resolvedColor(
            UserMessagingTelegramNavigationStyle.backArrowColor,
            for: traitCollection
        )
        let titleColor = UserMessagingTelegramNavigationStyle.resolvedColor(
            UserMessagingTelegramNavigationStyle.buttonColor,
            for: traitCollection
        )

        tintColor = titleColor

        var configuration = UIButton.Configuration.clearGlass()
        configuration.contentInsets = .zero
        configuration.baseBackgroundColor = UserMessagingTelegramNavigationStyle.nativeGlassTintColor(for: traitCollection)
        configuration.image = UserMessagingTelegramNavigationStyle.nativeBackArrowImage(
            color: arrowColor
        ).withRenderingMode(.alwaysOriginal)
        configuration.imagePlacement = .leading
        configuration.imagePadding = titleText?.isEmpty == false ? 6.0 : 0.0
        configuration.title = titleText
        configuration.baseForegroundColor = titleColor
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UserMessagingTelegramNavigationStyle.backButtonFont
            outgoing.foregroundColor = titleColor
            return outgoing
        }
        self.configuration = configuration
    }
}

final class UserMessagingTelegramHeaderIconButtonView: UIButton {
    private let backgroundView = UserMessagingTelegramGlassCapsuleView()
    private let iconView = UIImageView()
    private let systemImageName: String
    private let iconColor: UIColor
    private let label: String

    init(systemImageName: String, iconColor: UIColor, accessibilityLabel: String) {
        self.systemImageName = systemImageName
        self.iconColor = iconColor
        self.label = accessibilityLabel
        super.init(frame: .zero)

        isExclusiveTouch = true
        accessibilityTraits = .button
        self.accessibilityLabel = accessibilityLabel
        backgroundView.glassIsInteractive = true
        iconView.contentMode = .center

        addSubview(backgroundView)
        addSubview(iconView)

        if #available(iOS 17.0, *) {
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
                self.refreshAppearance()
            }
        }

        refreshAppearance()

        if #available(iOS 26.0, *), UserMessagingTelegramNavigationStyle.usesSystemLiquidGlass {
            applyNativeConfiguration()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isHighlighted: Bool {
        didSet {
            if !UserMessagingTelegramNavigationStyle.usesSystemLiquidGlass {
                alpha = isHighlighted ? 0.4 : 1.0
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if #available(iOS 26.0, *), UserMessagingTelegramNavigationStyle.usesSystemLiquidGlass {
            backgroundView.isHidden = true
            iconView.isHidden = true
        } else {
            backgroundView.isHidden = false
            iconView.isHidden = false
            backgroundView.frame = bounds
        }

        iconView.frame = bounds
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: 44.0, height: 44.0)
    }

    private func refreshAppearance() {
        let resolvedColor = UserMessagingTelegramNavigationStyle.resolvedColor(iconColor, for: traitCollection)
        let symbolConfiguration = UIImage.SymbolConfiguration(pointSize: 17.0, weight: .semibold)
        iconView.image = UIImage(systemName: systemImageName, withConfiguration: symbolConfiguration)?
            .withTintColor(resolvedColor, renderingMode: .alwaysOriginal)
        backgroundView.setNeedsLayout()

        if #available(iOS 26.0, *), UserMessagingTelegramNavigationStyle.usesSystemLiquidGlass {
            applyNativeConfiguration()
        }
    }

    @available(iOS 26.0, *)
    private func applyNativeConfiguration() {
        let resolvedColor = UserMessagingTelegramNavigationStyle.resolvedColor(iconColor, for: traitCollection)
        let symbolConfiguration = UIImage.SymbolConfiguration(pointSize: 17.0, weight: .semibold)

        tintColor = resolvedColor

        var configuration = UIButton.Configuration.clearGlass()
        configuration.contentInsets = .zero
        configuration.baseBackgroundColor = UserMessagingTelegramNavigationStyle.nativeGlassTintColor(for: traitCollection)
        configuration.image = UIImage(systemName: systemImageName, withConfiguration: symbolConfiguration)?
            .withTintColor(resolvedColor, renderingMode: .alwaysOriginal)
        configuration.imagePadding = 0.0
        configuration.title = nil
        configuration.baseForegroundColor = resolvedColor
        self.configuration = configuration
        accessibilityLabel = label
    }
}

final class UserMessagingStatusEmojiBadgeView: UIView {
    private enum Layout {
        static let side: CGFloat = 18.0
        static let titleSpacing: CGFloat = 4.0
    }

    private let imageView = UIImageView()
    private var webView: WKWebView?
    private var currentEmojiId: String?
    private var loadTask: Task<Void, Never>?
    private var loadToken = UUID()

    override init(frame: CGRect) {
        super.init(frame: frame)

        clipsToBounds = true
        isHidden = true

        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        addSubview(imageView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        loadTask?.cancel()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = bounds
        webView?.frame = bounds
    }

    override var intrinsicContentSize: CGSize {
        guard !isHidden else { return .zero }
        return CGSize(width: Layout.side, height: Layout.side)
    }

    func configure(emojiId: String?) {
        let normalizedEmojiId = emojiId?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty
        guard normalizedEmojiId != currentEmojiId else { return }

        currentEmojiId = normalizedEmojiId
        loadTask?.cancel()
        loadToken = UUID()

        guard let normalizedEmojiId else {
            applyHiddenState()
            return
        }

        isHidden = false
        invalidateIntrinsicContentSize()
        setNeedsLayout()

        let token = loadToken

        if let remoteURL = URL(string: emojiURL(for: normalizedEmojiId)),
           let cached = StatusEmojiStore.shared.cachedContent(for: remoteURL) {
            apply(cached, token: token)
            return
        }

        loadTask = Task { [weak self] in
            await self?.loadEmoji(emojiId: normalizedEmojiId, token: token)
        }
    }

    var titleSpacing: CGFloat {
        isHidden ? 0.0 : Layout.titleSpacing
    }

    func expansionCopy() -> UIView? {
        if !imageView.isHidden, let image = imageView.image {
            let copy = UIImageView(image: image)
            copy.contentMode = imageView.contentMode
            return copy
        }
        return snapshotView(afterScreenUpdates: false)
    }

    private func applyHiddenState() {
        imageView.image = nil
        imageView.isHidden = true
        webView?.stopLoading()
        webView?.isHidden = true
        isHidden = true
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    @MainActor
    private func applyImage(_ image: UIImage, token: UUID) {
        guard token == loadToken else { return }
        imageView.image = image
        imageView.isHidden = false
        webView?.stopLoading()
        webView?.isHidden = true
        isHidden = false
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    @MainActor
    private func applyWebM(fileURL: URL, token: UUID) {
        guard token == loadToken else { return }
        let webView = makeWebViewIfNeeded()
        imageView.image = nil
        imageView.isHidden = true
        webView.isHidden = false
        webView.loadFileURL(fileURL, allowingReadAccessTo: fileURL.deletingLastPathComponent())
        isHidden = false
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    @MainActor
    private func applyFailure(token: UUID) {
        guard token == loadToken else { return }
        applyHiddenState()
    }

    private func loadEmoji(emojiId: String, token: UUID) async {
        guard let remoteURL = URL(string: emojiURL(for: emojiId)) else {
            applyFailure(token: token)
            return
        }

        guard let content = await StatusEmojiStore.shared.content(for: remoteURL) else {
            applyFailure(token: token)
            return
        }

        apply(content, token: token)
    }

    @MainActor
    private func apply(_ content: StatusEmojiContent, token: UUID) {
        switch content {
        case .image(let image):
            applyImage(image, token: token)
        case .animated(let fileURL):
            applyWebM(fileURL: fileURL, token: token)
        }
    }

    @MainActor
    private func makeWebViewIfNeeded() -> WKWebView {
        if let webView {
            return webView
        }

        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.isUserInteractionEnabled = false
        addSubview(webView)
        self.webView = webView
        return webView
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}

final class UserMessagingTelegramNavigationTitleView: UIButton {
    private enum Layout {
        static let titleHorizontalInset: CGFloat = 14.0
    }

    private let backgroundView = UserMessagingTelegramGlassCapsuleView()
    private let titleTextLabel = UILabel()
    private let subtitleTextLabel = UILabel()
    private let titleEmojiView = UserMessagingStatusEmojiBadgeView()

    private var measuredContentWidth: CGFloat = 150.0
    private var configuredTitleText = ""
    private var configuredSubtitleText: String?
    private var configuredEmojiId: String?
    private var hasSubtitle = false

    override init(frame: CGRect) {
        super.init(frame: frame)

        isExclusiveTouch = true
        accessibilityTraits = .button
        backgroundView.glassIsInteractive = true
        backgroundView.tapTarget = self

        titleTextLabel.font = UserMessagingTelegramNavigationStyle.titleFont
        titleTextLabel.textAlignment = .center
        titleTextLabel.numberOfLines = 1
        titleTextLabel.lineBreakMode = .byTruncatingTail
        titleTextLabel.clipsToBounds = true

        subtitleTextLabel.font = UserMessagingTelegramNavigationStyle.subtitleFont
        subtitleTextLabel.textColor = UserMessagingTelegramNavigationStyle.subtitleColor
        subtitleTextLabel.textAlignment = .center
        subtitleTextLabel.numberOfLines = 1
        subtitleTextLabel.lineBreakMode = .byTruncatingTail

        addSubview(backgroundView)
        backgroundView.contentView.addSubview(titleTextLabel)
        backgroundView.contentView.addSubview(titleEmojiView)
        backgroundView.contentView.addSubview(subtitleTextLabel)

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.applyTitleAttributedText()
        }
        applyTitleAttributedText()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isHighlighted: Bool {
        didSet {
            if !UserMessagingTelegramNavigationStyle.usesNativeGlass {
                alpha = isHighlighted ? 0.4 : 1.0
            }
        }
    }

    var isLent: Bool {
        get { backgroundView.isGlassHidden }
        set { backgroundView.isGlassHidden = newValue }
    }

    func configure(title: String, subtitle: String?, emojiId: String?) {
        let normalizedEmojiId = emojiId?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let normalizedSubtitle = subtitle?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        guard configuredTitleText != title
            || configuredSubtitleText != normalizedSubtitle
            || configuredEmojiId != normalizedEmojiId
        else {
            return
        }

        configuredTitleText = title
        configuredEmojiId = normalizedEmojiId
        configuredSubtitleText = normalizedSubtitle
        hasSubtitle = normalizedSubtitle != nil
        applyTitleAttributedText()
        titleEmojiView.configure(emojiId: normalizedEmojiId)
        subtitleTextLabel.text = normalizedSubtitle
        subtitleTextLabel.isHidden = !hasSubtitle
        accessibilityLabel = normalizedSubtitle.map { "\(title), \($0)" } ?? title

        recalculateMeasuredContentWidth()
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        backgroundView.frame = bounds

        let labelWidth = max(bounds.width - Layout.titleHorizontalInset * 2.0, 0.0)
        let titleHeight = ceil(titleTextLabel.font.lineHeight)
        let subtitleHeight = hasSubtitle ? ceil(subtitleTextLabel.font.lineHeight) : 0.0
        let topInset = floor((bounds.height - titleHeight - subtitleHeight) * 0.5)
        let titleMeasuredWidth = ceil(titleTextLabel.sizeThatFits(CGSize(width: labelWidth, height: titleHeight)).width)
        let emojiWidth = titleEmojiView.intrinsicContentSize.width
        let emojiSpacing = titleEmojiView.titleSpacing
        let resolvedTitleWidth = min(titleMeasuredWidth, max(labelWidth - emojiWidth - emojiSpacing, 0.0))
        let titleRowWidth = resolvedTitleWidth + emojiWidth + emojiSpacing
        let titleRowOriginX = Layout.titleHorizontalInset + max((labelWidth - titleRowWidth) * 0.5, 0.0)

        titleTextLabel.frame = CGRect(x: titleRowOriginX, y: topInset, width: resolvedTitleWidth, height: titleHeight)
        titleEmojiView.frame = CGRect(
            x: titleTextLabel.frame.maxX + emojiSpacing,
            y: topInset + floor((titleHeight - emojiWidth) * 0.5),
            width: emojiWidth,
            height: emojiWidth
        )
        subtitleTextLabel.frame = CGRect(
            x: Layout.titleHorizontalInset,
            y: titleTextLabel.frame.maxY,
            width: labelWidth,
            height: subtitleHeight
        )
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: measuredContentWidth + Layout.titleHorizontalInset * 2.0, height: 44.0)
    }

    var expansionLabels: [(label: UILabel, emoji: UserMessagingStatusEmojiBadgeView?)] {
        var result: [(label: UILabel, emoji: UserMessagingStatusEmojiBadgeView?)] = []
        if !titleTextLabel.bounds.isEmpty {
            result.append((titleTextLabel, titleEmojiView.isHidden ? nil : titleEmojiView))
        }
        if hasSubtitle, !subtitleTextLabel.bounds.isEmpty {
            result.append((subtitleTextLabel, nil))
        }
        return result
    }

    private func applyTitleAttributedText() {
        let font = UserMessagingTelegramNavigationStyle.titleFont
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = .center
        paragraphStyle.minimumLineHeight = font.lineHeight
        paragraphStyle.maximumLineHeight = font.lineHeight
        titleTextLabel.attributedText = NSAttributedString(
            string: configuredTitleText,
            attributes: [
                .font: font,
                .foregroundColor: UserMessagingTelegramNavigationStyle.titleColor,
                .paragraphStyle: paragraphStyle
            ]
        )
    }

    private func recalculateMeasuredContentWidth() {
        let maxMeasureWidth: CGFloat = 1000.0
        let titleWidth = ceil(titleTextLabel.sizeThatFits(CGSize(width: maxMeasureWidth, height: 22.0)).width)
        let subtitleWidth = hasSubtitle
            ? ceil(subtitleTextLabel.sizeThatFits(CGSize(width: maxMeasureWidth, height: 16.0)).width)
            : 0.0
        let emojiWidth = titleEmojiView.intrinsicContentSize.width + titleEmojiView.titleSpacing
        let minimumReadableWidth: CGFloat = configuredTitleText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 150.0 : 180.0
        measuredContentWidth = max(minimumReadableWidth, min(max(titleWidth + emojiWidth, subtitleWidth), maxMeasureWidth))
    }
}

final class UserMessagingTelegramNavigationAvatarButton: UIButton {
    private let backgroundView = UserMessagingTelegramGlassCapsuleView()
    private let avatarView = ChatAvatarView()
    private let presenceHostView = UIView()
    private let presenceDotView = PresenceDotView(diameter: 13, ringColor: ChatPalette.chatBackground)

    override init(frame: CGRect) {
        super.init(frame: frame)

        isExclusiveTouch = true
        accessibilityTraits = .button
        backgroundView.glassIsInteractive = true
        backgroundView.tapTarget = self

        presenceHostView.isUserInteractionEnabled = false
        addSubview(backgroundView)
        backgroundView.contentView.addSubview(avatarView)
        addSubview(presenceHostView)
        presenceHostView.addSubview(presenceDotView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isHighlighted: Bool {
        didSet {
            if !UserMessagingTelegramNavigationStyle.usesNativeGlass {
                alpha = isHighlighted ? 0.4 : 1.0
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        backgroundView.frame = bounds
        let avatarFrame = CGRect(x: 3.0, y: 3.0, width: 38.0, height: 38.0)
        avatarView.frame = avatarFrame
        let dotSide: CGFloat = 13.0
        presenceHostView.frame = bounds
        presenceDotView.frame = CGRect(
            x: avatarFrame.maxX - dotSide,
            y: avatarFrame.maxY - dotSide,
            width: dotSide,
            height: dotSide
        )
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: 44.0, height: 44.0)
    }

    var isLent: Bool {
        get { backgroundView.isGlassHidden }
        set {
            backgroundView.isGlassHidden = newValue
            presenceHostView.isHidden = newValue
        }
    }

    var expansionAvatarImage: UIImage {
        avatarView.renderedImage(size: CGSize(width: 38.0, height: 38.0))
    }

    func configure(name: String, avatarURL: String?, placeholder: Data? = nil, colorSeed: String, peerUserId: String? = nil) {
        presenceDotView.setUserId(peerUserId)
        accessibilityLabel = name
        avatarView.configure(name: name, avatarURL: avatarURL, colorSeed: colorSeed, placeholder: placeholder)
    }
}

final class UserMessagingTelegramChatHeaderView: UIView {
    static let nominalBarHeight: CGFloat = 60.0
    static let buttonRowInset: CGFloat = 2.0 + floor((nominalBarHeight - 44.0) * 0.5)
    private static let glassOverflowInset: CGFloat = 96.0

    var topInset: CGFloat = 0.0 {
        didSet {
            if abs(topInset - oldValue) > 0.5 {
                setNeedsLayout()
            }
        }
    }

    private let glassContainerView = UserMessagingTelegramGlassContainerView()
    let backButtonView = UserMessagingTelegramBackButtonView(title: nil)
    let titleView = UserMessagingTelegramNavigationTitleView()
    let avatarButtonView = UserMessagingTelegramNavigationAvatarButton()

    override init(frame: CGRect) {
        super.init(frame: frame)

        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false

        addSubview(glassContainerView)
        glassContainerView.contentView.addSubview(backButtonView)
        glassContainerView.contentView.addSubview(titleView)
        glassContainerView.contentView.addSubview(avatarButtonView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let overflowInset = Self.glassOverflowInset
        glassContainerView.frame = bounds.insetBy(dx: -overflowInset, dy: -overflowInset)

        let buttonY = topInset + Self.buttonRowInset
        let leftInset: CGFloat = 16.0
        let rightInset: CGFloat = 16.0

        let backSize = backButtonView.intrinsicContentSize
        backButtonView.frame = CGRect(
            x: overflowInset + leftInset,
            y: overflowInset + buttonY,
            width: backSize.width,
            height: 44.0
        )

        let avatarSize = avatarButtonView.intrinsicContentSize
        avatarButtonView.frame = CGRect(
            x: overflowInset + bounds.width - rightInset - avatarSize.width,
            y: overflowInset + buttonY,
            width: avatarSize.width,
            height: 44.0
        )

        let leftTitleInset = leftInset + backSize.width + 10.0
        let rightTitleInset = rightInset + avatarSize.width + 10.0
        let titleLimitInset = max(leftTitleInset, rightTitleInset)
        let maxTitleWidth = max(bounds.width - titleLimitInset * 2.0, 1.0)
        let measuredTitleSize = titleView.intrinsicContentSize
        let titleWidth = min(measuredTitleSize.width, maxTitleWidth)
        var titleX = floor((bounds.width - titleWidth) * 0.5)
        if titleX < titleLimitInset {
            titleX = titleLimitInset + floor((bounds.width - leftTitleInset - rightTitleInset - titleWidth) * 0.5)
        }
        titleView.frame = CGRect(
            x: overflowInset + titleX,
            y: overflowInset + buttonY,
            width: titleWidth,
            height: 44.0
        )
    }

    func configure(
        title: String,
        subtitle: String?,
        emojiId: String?,
        name: String,
        avatarURL: String?,
        avatarPlaceholder: Data? = nil,
        colorSeed: String,
        peerUserId: String? = nil
    ) {
        titleView.configure(title: title, subtitle: subtitle, emojiId: emojiId)
        avatarButtonView.configure(
            name: name,
            avatarURL: avatarURL,
            placeholder: avatarPlaceholder,
            colorSeed: colorSeed,
            peerUserId: peerUserId
        )
        setNeedsLayout()
    }
}

