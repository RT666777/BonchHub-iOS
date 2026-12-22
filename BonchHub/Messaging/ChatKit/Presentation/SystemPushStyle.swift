import UIKit

enum SystemPushMotion {
    static var springDuration: TimeInterval {
        if #available(iOS 26.0, *) {
            return 0.29
        }
        return 2.0 * .pi / (1000.0 / 3.0).squareRoot()
    }

    static func timingParameters(initialVelocity: CGFloat = 0.0) -> UISpringTimingParameters {
        UISpringTimingParameters(
            duration: springDuration,
            bounce: 0.0,
            initialVelocity: CGVector(dx: initialVelocity, dy: initialVelocity)
        )
    }

    static func animate(
        initialVelocity: CGFloat = 0.0,
        animations: @escaping () -> Void,
        completion: ((Bool) -> Void)? = nil
    ) {
        UIView.animate(
            springDuration: springDuration,
            bounce: 0.0,
            initialSpringVelocity: initialVelocity,
            delay: 0.0,
            options: [.beginFromCurrentState],
            animations: animations,
            completion: completion
        )
    }

    static func initialVelocity(progressVelocity: CGFloat, distance: CGFloat) -> CGFloat {
        guard abs(distance) > 0.001 else { return 0.0 }
        return progressVelocity / distance
    }
}

final class SystemPushCardView: UIView {
    private enum Shadow {
        static let opacity: Float = 0.04
        static let radius: CGFloat = 12.0
        static let offset = CGSize(width: 0.0, height: -3.0)
    }

    let contentView = UIView()

    var roundsCorners = false {
        didSet {
            guard roundsCorners != oldValue else { return }
            applyCorners()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)

        contentView.frame = bounds
        contentView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        contentView.layer.cornerCurve = .continuous
        addSubview(contentView)

        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = Shadow.opacity
        layer.shadowRadius = Shadow.radius
        layer.shadowOffset = Shadow.offset
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateShadowPath()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        applyCorners()
    }

    private var transitionCornerRadius: CGFloat {
        guard #available(iOS 26.0, *) else { return 0.0 }
        return (window?.screen ?? UIScreen.main).physicalCornerRadius
    }

    private func applyCorners() {
        let radius = roundsCorners ? transitionCornerRadius : 0.0
        contentView.layer.cornerRadius = radius
        contentView.clipsToBounds = radius > 0.0
        updateShadowPath()
    }

    private func updateShadowPath() {
        layer.shadowPath = UIBezierPath(
            roundedRect: bounds,
            cornerRadius: contentView.layer.cornerRadius
        ).cgPath
    }
}
