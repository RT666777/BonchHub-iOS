import UIKit

@MainActor
final class ChatReactionFlight {
    private static let lift: CGFloat = 1.2
    private static let elevation: CGFloat = 30
    private static let duration: CFTimeInterval = 0.3

    private let label = UILabel()
    private let sourceCenter: CGPoint
    private let sourcePointSize: CGFloat
    private var displayLink: CADisplayLink?
    private var startTime: CFTimeInterval = 0
    private var target: (() -> CGRect?)?
    private var completion: ((Bool) -> Void)?

    init(emoji: String, font: UIFont, frameInWindow: CGRect, window: UIWindow) {
        sourceCenter = CGPoint(x: frameInWindow.midX, y: frameInWindow.midY)
        sourcePointSize = font.pointSize
        label.text = emoji
        label.font = font
        label.textAlignment = .center
        label.isUserInteractionEnabled = false
        label.isAccessibilityElement = false
        label.bounds = CGRect(origin: .zero, size: frameInWindow.size)
        label.center = sourceCenter
        window.addSubview(label)
    }

    func liftUp() {
        UIView.animate(
            withDuration: 0.25,
            delay: 0,
            usingSpringWithDamping: 0.7,
            initialSpringVelocity: 0,
            options: [.beginFromCurrentState]
        ) {
            self.label.transform = CGAffineTransform(scaleX: Self.lift, y: Self.lift)
        }
    }

    func land(on target: @escaping () -> CGRect?, completion: @escaping (Bool) -> Void) {
        guard !UIAccessibility.isReduceMotionEnabled, target() != nil else {
            dissolve()
            completion(false)
            return
        }
        self.target = target
        self.completion = completion
        label.layer.removeAllAnimations()
        startTime = CACurrentMediaTime()
        let link = CADisplayLink(target: DisplayLinkProxy(self), selector: #selector(DisplayLinkProxy.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func dissolve() {
        stop()
        UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .curveEaseIn]) {
            self.label.alpha = 0
            self.label.transform = CGAffineTransform(scaleX: 0.3, y: 0.3)
        } completion: { _ in
            self.label.removeFromSuperview()
        }
    }

    fileprivate func advance(timestamp: CFTimeInterval) {
        guard let frame = target?() ?? nil else {
            let completion = completion
            self.completion = nil
            dissolve()
            completion?(false)
            return
        }

        let time = min(1, max(0, (timestamp - startTime) / Self.duration))
        let progress = CGFloat(time * time * (3 - 2 * time))

        let end = CGPoint(x: frame.midX, y: frame.midY)
        let control = CGPoint(
            x: (sourceCenter.x + end.x) / 2,
            y: 2 * (sourceCenter.y - Self.elevation) - (sourceCenter.y + end.y) / 2
        )
        let inverse = 1 - progress
        label.center = CGPoint(
            x: inverse * inverse * sourceCenter.x + 2 * progress * inverse * control.x + progress * progress * end.x,
            y: inverse * inverse * sourceCenter.y + 2 * progress * inverse * control.y + progress * progress * end.y
        )
        let endScale = frame.height / max(1, label.bounds.height)
        let scale = Self.lift + (endScale - Self.lift) * progress
        label.transform = CGAffineTransform(scaleX: scale, y: scale)

        guard time >= 1 else { return }
        stop()
        label.removeFromSuperview()
        let completion = completion
        self.completion = nil
        completion?(true)
    }

    private func stop() {
        displayLink?.invalidate()
        displayLink = nil
        target = nil
    }

    private final class DisplayLinkProxy: NSObject {
        let flight: ChatReactionFlight

        init(_ flight: ChatReactionFlight) {
            self.flight = flight
        }

        @objc
        func tick(_ link: CADisplayLink) {
            flight.advance(timestamp: link.targetTimestamp)
        }
    }
}
