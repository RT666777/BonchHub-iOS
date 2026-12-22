import UIKit

struct TimelineFingerTrack {
    struct Sample: Equatable {
        var time: CFTimeInterval
        var position: CGFloat
    }

    static let resampleLatency: CFTimeInterval = 0.005
    static let maxPrediction: CFTimeInterval = 0.008
    static let minDelta: CFTimeInterval = 0.002
    static let maxDelta: CFTimeInterval = 0.020

    private static let capacity = 8

    private(set) var samples: [Sample] = []

    init(time: CFTimeInterval, position: CGFloat) {
        samples = [Sample(time: time, position: position)]
    }

    mutating func append(time: CFTimeInterval, position: CGFloat) {
        if let last = samples.last, time <= last.time {
            samples[samples.count - 1].position = position
            return
        }
        samples.append(Sample(time: time, position: position))
        if samples.count > Self.capacity {
            samples.removeFirst(samples.count - Self.capacity)
        }
    }

    mutating func shift(by delta: CGFloat) {
        for index in samples.indices {
            samples[index].position += delta
        }
    }

    func position(at time: CFTimeInterval) -> CGFloat {
        guard let last = samples.last else { return 0 }
        guard let first = samples.first, time > first.time else {
            return samples.first?.position ?? last.position
        }

        if time <= last.time {
            var index = samples.count - 1
            while index > 0, samples[index - 1].time >= time {
                index -= 1
            }
            let older = samples[index - 1]
            let newer = samples[index]
            let span = newer.time - older.time
            guard span > 0 else { return newer.position }
            let alpha = CGFloat((time - older.time) / span)
            return older.position + (newer.position - older.position) * alpha
        }

        guard samples.count >= 2 else { return last.position }
        let previous = samples[samples.count - 2]
        let span = last.time - previous.time
        guard span >= Self.minDelta, span <= Self.maxDelta else { return last.position }
        let ahead = min(time - last.time, span / 2, Self.maxPrediction)
        let velocity = (last.position - previous.position) / CGFloat(span)
        return last.position + velocity * CGFloat(ahead)
    }
}

final class TimelineTouchTimestampRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private(set) var lastTouchTimestamp: CFTimeInterval?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func reset() {
        super.reset()
        lastTouchTimestamp = nil
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        record(touches)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        record(touches)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        record(touches)
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        state = .failed
    }

    private func record(_ touches: Set<UITouch>) {
        guard let timestamp = touches.map(\.timestamp).max() else { return }
        lastTouchTimestamp = timestamp
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
