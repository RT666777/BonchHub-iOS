import UIKit

final class MapCompassButton: UIButton {
    var mapRotation: CGFloat = 0 {
        didSet {
            guard mapRotation != oldValue else { return }
            needleView.transform = CGAffineTransform(rotationAngle: MapCamera.normalizedRotation(mapRotation))
            updateAccessibility()
        }
    }

    private let needleView = CompassNeedleView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        needleView.isUserInteractionEnabled = false
        addSubview(needleView)
        accessibilityLabel = "Ориентация карты"
        updateAccessibility()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        bringSubviewToFront(needleView)
        needleView.bounds = CGRect(origin: .zero, size: CompassNeedleView.size)
        needleView.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    private func updateAccessibility() {
        let degrees = Int((MapCamera.normalizedRotation(mapRotation) * 180 / .pi).rounded())
        let value: String
        let hint: String
        if MapCamera.isUpright(mapRotation) {
            value = "Как на плане"
            hint = "Разворачивает карту на 180 градусов"
        } else {
            switch abs(degrees) {
            case 180:
                value = "Развёрнута на 180 градусов"
            case 0:
                value = "Почти как на плане"
            default:
                let direction = degrees > 0 ? "по часовой стрелке" : "против часовой стрелки"
                value = "Повёрнута на \(abs(degrees)) \(Self.degreesWord(abs(degrees))) \(direction)"
            }
            hint = "Возвращает карту в положение как на плане"
        }
        if accessibilityValue != value { accessibilityValue = value }
        if accessibilityHint != hint { accessibilityHint = hint }
    }

    private static func degreesWord(_ value: Int) -> String {
        let lastTwo = value % 100
        if (11...14).contains(lastTwo) { return "градусов" }
        switch value % 10 {
        case 1: return "градус"
        case 2...4: return "градуса"
        default: return "градусов"
        }
    }
}

private final class CompassNeedleView: UIView {
    static let size = CGSize(width: 10, height: 26)

    private let northLayer = CAShapeLayer()
    private let southLayer = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        layer.addSublayer(southLayer)
        layer.addSublayer(northLayer)
        updateColors()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: CompassNeedleView, _) in
            view.updateColors()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let top = CGPoint(x: bounds.midX, y: bounds.minY)
        let bottom = CGPoint(x: bounds.midX, y: bounds.maxY)
        let left = CGPoint(x: bounds.minX, y: bounds.midY)
        let right = CGPoint(x: bounds.maxX, y: bounds.midY)

        northLayer.frame = bounds
        northLayer.path = Self.triangle(top, right, left)
        southLayer.frame = bounds
        southLayer.path = Self.triangle(bottom, left, right)
    }

    private static func triangle(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: [a, b, c])
        path.closeSubpath()
        return path
    }

    private func updateColors() {
        northLayer.fillColor = UIColor.systemRed.resolvedColor(with: traitCollection).cgColor
        southLayer.fillColor = UIColor.secondaryLabel.resolvedColor(with: traitCollection).cgColor
    }
}
