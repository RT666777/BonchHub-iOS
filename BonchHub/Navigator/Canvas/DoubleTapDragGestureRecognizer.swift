import UIKit
import UIKit.UIGestureRecognizerSubclass

final class DoubleTapDragGestureRecognizer: UIGestureRecognizer {
    private(set) var anchor: CGPoint = .zero
    private(set) var verticalTranslation: CGFloat = 0

    private let maximumTapInterval: TimeInterval = 0.3
    private let maximumTapDistance: CGFloat = 44
    private let minimumDragDistance: CGFloat = 8

    private var previousTapTime: TimeInterval = 0
    private var previousTapLocation: CGPoint = .zero
    private var dragOrigin: CGPoint = .zero
    private var isArmed = false

    override func reset() {
        super.reset()
        isArmed = false
        verticalTranslation = 0
    }

    func discardPendingTap() {
        previousTapTime = 0
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)

        guard touches.count == 1, let touch = touches.first else {
            state = .failed
            return
        }

        let location = touch.location(in: view)
        let now = touch.timestamp

        let isSecondTap = now - previousTapTime <= maximumTapInterval
            && hypot(location.x - previousTapLocation.x, location.y - previousTapLocation.y) <= maximumTapDistance

        guard isSecondTap else {
            previousTapTime = now
            previousTapLocation = location
            state = .failed
            return
        }

        isArmed = true
        anchor = previousTapLocation
        dragOrigin = location
        verticalTranslation = 0
        state = .possible
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard isArmed, let touch = touches.first else { return }

        let location = touch.location(in: view)
        let offset = location.y - dragOrigin.y

        switch state {
        case .possible:
            let travelled = hypot(location.x - dragOrigin.x, location.y - dragOrigin.y)
            guard travelled >= minimumDragDistance else { return }
            dragOrigin = location
            verticalTranslation = 0
            state = .began
        case .began, .changed:
            verticalTranslation = offset
            state = .changed
        default:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)

        switch state {
        case .began, .changed:
            state = .ended
        default:
            previousTapTime = 0
            state = .failed
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        state = .cancelled
    }
}
