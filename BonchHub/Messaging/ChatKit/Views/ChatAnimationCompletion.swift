import QuartzCore

final class ChatAnimationCompletion: NSObject, CAAnimationDelegate {
    private var completion: (() -> Void)?

    init(_ completion: @escaping () -> Void) {
        self.completion = completion
    }

    func animationDidStop(_ animation: CAAnimation, finished: Bool) {
        let completion = completion
        self.completion = nil
        completion?()
    }
}
