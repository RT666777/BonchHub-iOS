import UIKit

final class TelegramLikeChatTransitionController: NSObject, UIViewControllerTransitioningDelegate {
    var interactionController: UIPercentDrivenInteractiveTransition?
    var isInteracting: Bool {
        interactionController != nil
    }

    func animationController(
        forPresented presented: UIViewController,
        presenting: UIViewController,
        source: UIViewController
    ) -> UIViewControllerAnimatedTransitioning? {
        TelegramLikeChatSlideAnimator(mode: .present)
    }

    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        TelegramLikeChatSlideAnimator(mode: .dismiss)
    }

    func interactionControllerForDismissal(
        using animator: UIViewControllerAnimatedTransitioning
    ) -> UIViewControllerInteractiveTransitioning? {
        interactionController
    }
}

final class TelegramLikeChatSlideAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    typealias Mode = ChatSlideTransitionScene.Mode

    private let mode: Mode
    private var propertyAnimator: UIViewPropertyAnimator?

    init(mode: Mode) {
        self.mode = mode
        super.init()
    }

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        SystemPushMotion.springDuration
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        let animator = interruptibleAnimator(using: transitionContext)
        animator.startAnimation()
    }

    func interruptibleAnimator(using transitionContext: UIViewControllerContextTransitioning) -> UIViewImplicitlyAnimating {
        if let propertyAnimator {
            return propertyAnimator
        }

        guard let scene = ChatSlideTransitionScene(context: transitionContext, mode: mode) else {
            return UIViewPropertyAnimator(duration: 0.0, curve: .linear)
        }
        scene.apply(progress: 0.0)

        let animator = UIViewPropertyAnimator(
            duration: SystemPushMotion.springDuration,
            timingParameters: SystemPushMotion.timingParameters()
        )
        animator.addAnimations {
            scene.apply(progress: 1.0)
        }
        animator.addCompletion { [weak self] position in
            let finished = (position == .end) && !transitionContext.transitionWasCancelled
            scene.complete(finished: finished)
            transitionContext.completeTransition(finished)
            self?.propertyAnimator = nil
        }

        propertyAnimator = animator
        return animator
    }

    func animationEnded(_ transitionCompleted: Bool) {
        propertyAnimator = nil
    }
}

final class ChatInteractivePopTransition: NSObject,
    UIViewControllerInteractiveTransitioning,
    UIViewControllerAnimatedTransitioning {
    private var transitionContext: UIViewControllerContextTransitioning?
    private var scene: ChatSlideTransitionScene?
    private var progress: CGFloat = 0.0
    private var pendingEnd: (shouldFinish: Bool, progressVelocity: CGFloat)?

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        SystemPushMotion.springDuration
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        guard self.transitionContext == nil else { return }
        startInteractiveTransition(transitionContext)
        end(shouldFinish: true, progressVelocity: 0.0)
    }

    func startInteractiveTransition(_ transitionContext: UIViewControllerContextTransitioning) {
        guard self.transitionContext == nil else { return }
        self.transitionContext = transitionContext
        guard let scene = ChatSlideTransitionScene(context: transitionContext, mode: .dismiss) else {
            transitionContext.cancelInteractiveTransition()
            transitionContext.completeTransition(false)
            return
        }
        self.scene = scene
        scene.apply(progress: progress)

        if let pendingEnd {
            self.pendingEnd = nil
            end(shouldFinish: pendingEnd.shouldFinish, progressVelocity: pendingEnd.progressVelocity)
        }
    }

    func update(_ progress: CGFloat) {
        self.progress = max(0.0, min(1.0, progress))
        guard let scene, let transitionContext else { return }
        scene.apply(progress: self.progress)
        transitionContext.updateInteractiveTransition(self.progress)
    }

    func end(shouldFinish: Bool, progressVelocity: CGFloat) {
        guard let transitionContext, let scene else {
            pendingEnd = (shouldFinish, progressVelocity)
            return
        }

        let target: CGFloat = shouldFinish ? 1.0 : 0.0
        if shouldFinish {
            transitionContext.finishInteractiveTransition()
        } else {
            transitionContext.cancelInteractiveTransition()
        }

        SystemPushMotion.animate(
            initialVelocity: SystemPushMotion.initialVelocity(
                progressVelocity: progressVelocity,
                distance: target - progress
            )
        ) {
            scene.apply(progress: target)
        } completion: { _ in
            scene.complete(finished: shouldFinish)
            transitionContext.completeTransition(shouldFinish)
        }
    }
}

final class ChatSlideTransitionScene {
    enum Mode {
        case present
        case dismiss
    }

    private enum Layout {
        static let parallaxFraction: CGFloat = 0.3
    }

    private let mode: Mode
    private let containerView: UIView
    private let bounds: CGRect
    private let movingView: UIView
    private let underView: UIView
    private let cardView: SystemPushCardView
    private let dimView = UIView()

    init?(context: UIViewControllerContextTransitioning, mode: Mode) {
        guard
            let fromView = context.view(forKey: .from),
            let toView = context.view(forKey: .to)
        else {
            return nil
        }

        self.mode = mode
        containerView = context.containerView
        bounds = containerView.bounds
        cardView = SystemPushCardView(frame: bounds)
        cardView.roundsCorners = true
        dimView.frame = bounds
        dimView.backgroundColor = UIColor.black.withAlphaComponent(ChatOverlayDimming.maximumAlpha)
        dimView.isUserInteractionEnabled = false

        switch mode {
        case .present:
            movingView = toView
            underView = fromView
            containerView.addSubview(dimView)
            containerView.addSubview(cardView)
        case .dismiss:
            movingView = fromView
            underView = toView
            containerView.insertSubview(toView, belowSubview: fromView)
            containerView.insertSubview(dimView, aboveSubview: toView)
            containerView.insertSubview(cardView, aboveSubview: dimView)
        }
        movingView.frame = cardView.contentView.bounds
        cardView.contentView.addSubview(movingView)
    }

    func apply(progress: CGFloat) {
        let openness = mode == .present ? progress : 1.0 - progress
        let width = bounds.width

        cardView.frame = bounds.offsetBy(dx: width * (1.0 - openness), dy: 0.0)
        underView.frame = bounds.offsetBy(dx: -width * Layout.parallaxFraction * openness, dy: 0.0)
        dimView.alpha = openness
    }

    func complete(finished: Bool) {
        movingView.frame = bounds
        containerView.insertSubview(movingView, aboveSubview: cardView)
        cardView.removeFromSuperview()
        dimView.removeFromSuperview()
        underView.frame = bounds

        switch (mode, finished) {
        case (.present, false):
            movingView.removeFromSuperview()
        case (.dismiss, true):
            movingView.removeFromSuperview()
        case (.dismiss, false):
            underView.removeFromSuperview()
        case (.present, true):
            break
        }
    }
}
