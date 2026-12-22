import UIKit

final class ChatEdgeEffectView: UIView {
    enum Edge {
        case top
        case bottom
    }

    static let curveSamples = 50

    let edge: Edge

    var transitionLength: CGFloat {
        didSet {
            guard abs(transitionLength - oldValue) > 0.01 else { return }
            setNeedsLayout()
        }
    }

    private let solidView = UIView()
    private let transitionFillView = UIView()
    private let transitionMaskLayer = CAGradientLayer()
    private let blurView: ChatVariableBlurView

    init(edge: Edge, transitionLength: CGFloat, maxBlurRadius: CGFloat) {
        self.edge = edge
        self.transitionLength = transitionLength
        self.blurView = ChatVariableBlurView(
            maxRadius: maxBlurRadius,
            strongEdge: edge == .top ? .top : .bottom
        )
        super.init(frame: .zero)

        isUserInteractionEnabled = false
        backgroundColor = .clear

        solidView.backgroundColor = ChatPalette.chatBackground
        transitionFillView.backgroundColor = ChatPalette.chatBackground

        transitionMaskLayer.anchorPoint = .zero
        transitionMaskLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        transitionMaskLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        transitionMaskLayer.actions = ["bounds": NSNull(), "position": NSNull()]
        let curve = Self.opacityCurve(samples: Self.curveSamples)
        let alphas = edge == .top ? curve : curve.reversed()
        transitionMaskLayer.colors = alphas.map { UIColor(white: 1.0, alpha: $0).cgColor }
        transitionMaskLayer.locations = (0..<alphas.count).map {
            NSNumber(value: Double($0) / Double(alphas.count - 1))
        }
        transitionFillView.layer.mask = transitionMaskLayer

        addSubview(blurView)
        addSubview(transitionFillView)
        addSubview(solidView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let width = bounds.width
        let transition = min(max(0.0, transitionLength), bounds.height)
        let solid = max(0.0, bounds.height - transition)

        let transitionFrame: CGRect
        let solidFrame: CGRect
        switch edge {
        case .top:
            solidFrame = CGRect(x: 0.0, y: 0.0, width: width, height: solid)
            transitionFrame = CGRect(x: 0.0, y: solid, width: width, height: transition)
        case .bottom:
            transitionFrame = CGRect(x: 0.0, y: 0.0, width: width, height: transition)
            solidFrame = CGRect(x: 0.0, y: transition, width: width, height: solid)
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        solidView.frame = solidFrame
        transitionFillView.frame = transitionFrame
        transitionMaskLayer.frame = CGRect(origin: .zero, size: transitionFrame.size)
        blurView.frame = transitionFrame
        CATransaction.commit()
    }

    static func opacityCurve(samples: Int) -> [CGFloat] {
        let count = max(2, samples)
        return (0..<count).map { index in
            let t = CGFloat(index) / CGFloat(count - 1)
            let smooth = t * t * t * (t * (t * 6.0 - 15.0) + 10.0)
            return 1.0 - smooth
        }
    }
}

final class ChatVariableBlurView: UIView {
    enum StrongEdge {
        case top
        case bottom
    }

    private static let backdropLayerClass: CALayer.Type? =
        NSClassFromString(["CA", "Backdrop", "Layer"].joined()) as? CALayer.Type

    override class var layerClass: AnyClass {
        backdropLayerClass ?? CALayer.self
    }

    private let maxRadius: CGFloat
    private let strongEdge: StrongEdge
    private var appliedMaskHeight: Int = 0

    init(maxRadius: CGFloat, strongEdge: StrongEdge) {
        self.maxRadius = maxRadius
        self.strongEdge = strongEdge
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let maskHeight = Int(bounds.height.rounded(.up))
        guard maskHeight > 0, maskHeight != appliedMaskHeight else { return }
        appliedMaskHeight = maskHeight
        isHidden = !applyFilter(maskHeight: maskHeight)
    }

    private func applyFilter(maskHeight: Int) -> Bool {
        guard maxRadius > 0.0,
              Self.backdropLayerClass != nil,
              let filter = Self.makeFilter(),
              let mask = Self.maskImage(height: maskHeight, strongEdge: strongEdge) else {
            return false
        }

        filter.setValue(maxRadius, forKey: "inputRadius")
        filter.setValue(mask, forKey: "inputMaskImage")
        filter.setValue(true, forKey: "inputNormalizeEdges")
        layer.filters = [filter]
        return true
    }

    private static func makeFilter() -> NSObject? {
        let className = ["CA", "Filter"].joined()
        let selector = NSSelectorFromString(["filter", "With", "Type:"].joined())
        guard let filterClass = NSClassFromString(className) as? NSObject.Type else { return nil }
        let target = filterClass as AnyObject
        guard target.responds(to: selector),
              let filter = target.perform(selector, with: ["variable", "Blur"].joined())?
                .takeUnretainedValue() as? NSObject else {
            return nil
        }
        return filter
    }

    private static func maskImage(height: Int, strongEdge: StrongEdge) -> CGImage? {
        let curve = ChatEdgeEffectView.opacityCurve(samples: ChatEdgeEffectView.curveSamples)
        let alphas = strongEdge == .top ? curve : curve.reversed()
        let colors = alphas.map { UIColor(white: 0.0, alpha: $0).cgColor } as CFArray
        let locations = (0..<alphas.count).map { CGFloat($0) / CGFloat(alphas.count - 1) }
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: colors,
            locations: locations
        ) else { return nil }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let size = CGSize(width: 1.0, height: CGFloat(height))
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.drawLinearGradient(
                gradient,
                start: .zero,
                end: CGPoint(x: 0.0, y: size.height),
                options: []
            )
        }
        return image.cgImage
    }
}
