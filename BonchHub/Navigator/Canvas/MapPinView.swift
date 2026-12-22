import UIKit

final class MapPinView: UIView {
    struct Style: Equatable {
        let tint: UIColor
        let symbolName: String

        static let origin = Style(tint: .systemBlue, symbolName: "location.fill")
        static let destination = Style(tint: .systemRed, symbolName: "flag.fill")
    }

    var style: Style {
        didSet {
            guard style != oldValue else { return }
            applyStyle()
        }
    }

    private let shapeLayer = CAShapeLayer()
    private let symbolView = UIImageView()

    var mapPoint: MapPoint

    private let headDiameter: CGFloat = 32
    private let tipLength: CGFloat = 12

    init(style: Style, mapPoint: MapPoint) {
        self.style = style
        self.mapPoint = mapPoint
        super.init(frame: .zero)
        setUpSubviews()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: headDiameter, height: headDiameter + tipLength)
    }

    private func setUpSubviews() {
        isUserInteractionEnabled = false
        backgroundColor = .clear

        layer.anchorPoint = CGPoint(x: 0.5, y: 1)
        frame = CGRect(origin: .zero, size: intrinsicContentSize)

        shapeLayer.lineWidth = 2.5
        shapeLayer.shadowColor = UIColor.black.cgColor
        shapeLayer.shadowOpacity = 0.22
        shapeLayer.shadowRadius = 6
        shapeLayer.shadowOffset = CGSize(width: 0, height: 3)
        layer.addSublayer(shapeLayer)

        symbolView.tintColor = .white
        symbolView.contentMode = .center
        addSubview(symbolView)

        applyStyle()
        observeAppearanceChanges()
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let inset = -shapeLayer.lineWidth
        shapeLayer.frame = bounds.insetBy(dx: inset, dy: inset)
        shapeLayer.path = Self.pinPath(
            in: CGRect(origin: CGPoint(x: -inset, y: -inset), size: bounds.size),
            headDiameter: headDiameter
        ).cgPath

        symbolView.bounds = CGRect(origin: .zero, size: CGSize(width: headDiameter, height: headDiameter))
        symbolView.center = CGPoint(x: bounds.midX, y: headDiameter / 2)
    }

    private static func pinPath(in rect: CGRect, headDiameter: CGFloat) -> UIBezierPath {
        let radius = headDiameter / 2
        let center = CGPoint(x: rect.midX, y: rect.minY + radius)
        let tip = CGPoint(x: rect.midX, y: rect.maxY)

        let distance = tip.y - center.y
        let path = UIBezierPath()

        guard distance > radius else {
            path.addArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
            return path
        }

        let tangentAngle = acos(radius / distance)
        let start = .pi / 2 + tangentAngle
        let end = .pi / 2 * 5 - tangentAngle

        path.addArc(withCenter: center, radius: radius, startAngle: start, endAngle: end, clockwise: true)
        path.addLine(to: tip)
        path.close()
        return path
    }

    private func applyStyle() {
        symbolView.image = PlaceStyle.symbol(
            style.symbolName,
            configuration: UIImage.SymbolConfiguration(pointSize: 14, weight: .bold)
        )
        updateColors()
    }

    private func updateColors() {
        shapeLayer.fillColor = style.tint.resolvedColor(with: traitCollection).cgColor
        shapeLayer.strokeColor = UIColor.systemBackground.resolvedColor(with: traitCollection).cgColor
    }

    private func observeAppearanceChanges() {
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: MapPinView, _) in
            view.updateColors()
        }
    }

    func playDropAnimation() {
        transform = CGAffineTransform(scaleX: 0.4, y: 0.4).translatedBy(x: 0, y: -24)
        alpha = 0
        UIView.animate(
            withDuration: 0.42,
            delay: 0,
            usingSpringWithDamping: 0.62,
            initialSpringVelocity: 0.4,
            options: [.allowUserInteraction]
        ) {
            self.transform = .identity
            self.alpha = 1
        }
    }
}
