import UIKit

class TimelineRowView: UIView {
    let reuseKind: String

    var rowID: String = ""

    var contentTransition: TimelineRowTransition?

    init(reuseKind: String) {
        self.reuseKind = reuseKind
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func prepareForReuse() {}

    func advanceContentTransition(at time: CFTimeInterval) -> Bool { false }
}

struct TimelineRowTransition {
    let beginTime: CFTimeInterval

    static func presentedFrame(of layer: CALayer) -> CGRect {
        let presented = layer.presentation() ?? layer
        let bounds = presented.bounds
        let position = presented.position
        let anchor = presented.anchorPoint
        return CGRect(
            x: position.x - bounds.width * anchor.x,
            y: position.y - bounds.height * anchor.y,
            width: bounds.width,
            height: bounds.height
        )
    }
}

struct TimelineFrameMotion {
    private(set) var target: CGRect
    private var x: TimelineScrollPhysics.Motion
    private var y: TimelineScrollPhysics.Motion
    private var width: TimelineScrollPhysics.Motion
    private var height: TimelineScrollPhysics.Motion

    struct Velocity {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0

        static let zero = Velocity()
    }

    init(from current: CGRect, velocity: Velocity, to target: CGRect, at time: CFTimeInterval) {
        self.target = target
        x = .init(offset: current.minX - target.minX, velocity: velocity.x, startedAt: time)
        y = .init(offset: current.minY - target.minY, velocity: velocity.y, startedAt: time)
        width = .init(offset: current.width - target.width, velocity: velocity.width, startedAt: time)
        height = .init(offset: current.height - target.height, velocity: velocity.height, startedAt: time)
    }

    func frame(at time: CFTimeInterval) -> CGRect {
        CGRect(
            x: target.minX + x.offset(at: time),
            y: target.minY + y.offset(at: time),
            width: target.width + width.offset(at: time),
            height: target.height + height.offset(at: time)
        )
    }

    func velocity(at time: CFTimeInterval) -> Velocity {
        Velocity(
            x: x.velocity(at: time),
            y: y.velocity(at: time),
            width: width.velocity(at: time),
            height: height.velocity(at: time)
        )
    }

    func isSettled(at time: CFTimeInterval) -> Bool {
        x.isSettled(at: time) && y.isSettled(at: time)
            && width.isSettled(at: time) && height.isSettled(at: time)
    }
}
