import UIKit

struct ChatKeyboardMotion {
    enum Shape {
        case spring
        case curve(CAMediaTimingFunctionName)
    }

    let shape: Shape
    let duration: Double
    var startTime: CFTimeInterval?

    static let systemKeyboardLatency: Double = 0.022

    static func spring(duration: Double, startDelay: Double = 0) -> ChatKeyboardMotion {
        ChatKeyboardMotion(shape: .spring, duration: duration, startTime: startTime(after: startDelay))
    }

    static func curve(_ rawCurve: UInt, duration: Double, startDelay: Double = 0) -> ChatKeyboardMotion {
        let name: CAMediaTimingFunctionName
        switch rawCurve {
        case 1: name = .easeIn
        case 2: name = .easeOut
        case 3: name = .linear
        default: name = .easeInEaseOut
        }
        return ChatKeyboardMotion(shape: .curve(name), duration: duration, startTime: startTime(after: startDelay))
    }

    private static func startTime(after delay: Double) -> CFTimeInterval? {
        delay > 0 ? CACurrentMediaTime() + delay : nil
    }

    func additiveAnimation(keyPath: String, from: CGFloat, for view: UIView) -> CAAnimation {
        let animation: CABasicAnimation
        switch shape {
        case .spring:
            animation = ChatKeyboardSpring.animation(keyPath: keyPath, from: from, to: 0, duration: duration)
        case let .curve(name):
            animation = CABasicAnimation(keyPath: keyPath)
            animation.fromValue = from
            animation.toValue = 0
            animation.duration = max(duration, 1.0 / 120.0)
            animation.timingFunction = CAMediaTimingFunction(name: name)
            animation.isRemovedOnCompletion = true
        }
        animation.isAdditive = true
        if let startTime {
            animation.beginTime = view.layer.convertTime(startTime, from: nil)
            animation.fillMode = .backwards
        }
        ChatAnimationFrameRate.request(animation, for: view)
        return animation
    }
}
