import QuartzCore

final class NextDisplayFrame: NSObject {
    private var action: (() -> Void)?
    private var link: CADisplayLink?
    private var retainedSelf: NextDisplayFrame?

    static func perform(_ action: @escaping () -> Void) {
        let frame = NextDisplayFrame()
        frame.action = action
        frame.retainedSelf = frame
        let link = CADisplayLink(target: frame, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        frame.link = link
    }

    @objc
    private func tick() {
        link?.invalidate()
        link = nil
        let action = self.action
        self.action = nil
        retainedSelf = nil
        action?()
    }
}
