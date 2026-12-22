import QuartzCore
import UIKit

enum OnboardingMotion {
    static let springDuration: TimeInterval = 0.65
    static let reducedDuration: TimeInterval = 0.2

    static func animation(
        keyPath: String,
        from: Any?,
        to: Any?,
        reduceMotion: Bool,
        for view: UIView
    ) -> CABasicAnimation {
        let animation: CABasicAnimation
        if reduceMotion {
            let basic = CABasicAnimation(keyPath: keyPath)
            basic.duration = reducedDuration
            basic.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animation = basic
        } else {
            let spring = CASpringAnimation(perceptualDuration: springDuration, bounce: 0)
            spring.keyPath = keyPath
            spring.duration = spring.settlingDuration
            animation = spring
        }
        animation.fromValue = from
        animation.toValue = to
        ChatAnimationFrameRate.request(animation, for: view)
        return animation
    }

    static func animate(
        _ layer: CALayer,
        _ keyPath: String,
        to target: NSObject,
        reduceMotion: Bool,
        in view: UIView
    ) {
        let model = layer.value(forKeyPath: keyPath) as? NSObject
        guard layer.animation(forKey: keyPath) != nil || model?.isEqual(target) != true else { return }
        let from = (layer.presentation() ?? layer).value(forKeyPath: keyPath)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.setValue(target, forKeyPath: keyPath)
        CATransaction.commit()

        let animation = Self.animation(
            keyPath: keyPath,
            from: from,
            to: target,
            reduceMotion: reduceMotion,
            for: view
        )
        layer.add(animation, forKey: keyPath)
    }

    static func set(_ layer: CALayer, _ keyPath: String, to target: NSObject) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeAnimation(forKey: keyPath)
        layer.setValue(target, forKeyPath: keyPath)
        CATransaction.commit()
    }
}
