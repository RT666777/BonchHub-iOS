import UIKit

final class ChatKeyboardDragRecognizer: UIGestureRecognizer {
    var onBegan: ((CGPoint, CFTimeInterval) -> Void)?
    var onMoved: ((CGPoint, CFTimeInterval) -> Void)?
    var onEnded: ((CGPoint, CGFloat?) -> Void)?

    private var track: [(point: CGPoint, time: CFTimeInterval)] = []

    private static let trackLength = 6

    private static let velocityWindow: CFTimeInterval = 0.1

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func reset() {
        super.reset()
        track.removeAll()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard let touch = touches.first else { return }
        let location = touch.location(in: view)
        remember(location)
        onBegan?(location, touch.timestamp)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let touch = touches.first else { return }
        let location = touch.location(in: view)
        remember(location)
        onMoved?(location, touch.timestamp)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        state = .ended
        guard let touch = touches.first else { return }
        let location = touch.location(in: view)
        remember(location)
        onEnded?(location, verticalVelocity())
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        state = .cancelled
        guard let touch = touches.first else { return }
        onEnded?(touch.location(in: view), nil)
    }

    private func remember(_ point: CGPoint) {
        track.append((point, CACurrentMediaTime()))
        if track.count > Self.trackLength {
            track.removeFirst()
        }
    }

    private static let telegramVelocityScale: CGFloat = 5

    private func verticalVelocity() -> CGFloat {
        guard track.count > 1 else { return 0 }
        let now = CACurrentMediaTime()
        var sum: CGFloat = 0
        var count = 0
        for index in 1..<track.count {
            let current = track[index]
            let previous = track[index - 1]
            guard current.time >= now - Self.velocityWindow else { continue }
            let elapsed = current.time - previous.time
            guard elapsed > 0 else { continue }
            sum += (current.point.y - previous.point.y) / CGFloat(elapsed)
            count += 1
        }
        return count > 0 ? sum / (CGFloat(count) * Self.telegramVelocityScale) : 0
    }
}

extension ChatKeyboardDragRecognizer: UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        false
    }
}
