import UIKit

final class ChatSwipeToReplyRecognizer: UIPanGestureRecognizer {
    var shouldBegin: (() -> Bool)?

    private(set) var validatedGesture = false
    private var firstLocation: CGPoint = .zero

    private var pendingSamples: [TimelineFingerTrack.Sample] = []

    private static let validationDistance: CGFloat = 2

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        maximumNumberOfTouches = 1
    }

    override func reset() {
        super.reset()
        validatedGesture = false
        pendingSamples.removeAll()
    }

    func drainSamples() -> [TimelineFingerTrack.Sample] {
        defer { pendingSamples.removeAll(keepingCapacity: true) }
        return pendingSamples
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)

        if let shouldBegin, !shouldBegin() {
            state = .failed
        } else if let touch = touches.first {
            firstLocation = touch.location(in: view)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else { return }
        let location = touch.location(in: view)
        let translation = CGPoint(x: location.x - firstLocation.x, y: location.y - firstLocation.y)
        let absX = abs(translation.x)
        let absY = abs(translation.y)

        if !validatedGesture {
            if translation.x > 0 {
                state = .failed
            } else if absY > Self.validationDistance, absY > absX * 2 {
                state = .failed
            } else if absX > Self.validationDistance, absY * 2 < absX {
                validatedGesture = true
            }
        }

        if validatedGesture {
            record(touch, with: event)
            super.touchesMoved(touches, with: event)
        }
    }

    private func record(_ touch: UITouch, with event: UIEvent) {
        let coalesced = event.coalescedTouches(for: touch) ?? []
        for sample in coalesced.isEmpty ? [touch] : coalesced {
            pendingSamples.append(
                TimelineFingerTrack.Sample(time: sample.timestamp, position: sample.location(in: view).x)
            )
        }
    }
}
