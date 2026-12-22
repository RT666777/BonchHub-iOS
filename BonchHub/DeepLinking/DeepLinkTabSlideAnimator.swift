import UIKit

final class DeepLinkTabSlideAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    private static let duration: TimeInterval = 0.5

    private static let parallaxFraction: CGFloat = 0.3

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        Self.duration
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        let container = transitionContext.containerView

        guard let toViewController = transitionContext.viewController(forKey: .to),
              let fromViewController = transitionContext.viewController(forKey: .from) else {
            transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
            return
        }

        let toView = toViewController.view
        let fromView = fromViewController.view
        let width = container.bounds.width

        if let toView {
            toView.frame = transitionContext.finalFrame(for: toViewController)
            container.addSubview(toView)
            toView.transform = CGAffineTransform(translationX: width, y: 0)
        }

        let dim = UIView(frame: fromView?.bounds ?? container.bounds)
        dim.backgroundColor = .black
        dim.alpha = 0
        dim.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        fromView?.addSubview(dim)

        let animator = UIViewPropertyAnimator(duration: Self.duration, dampingRatio: 1) {
            toView?.transform = .identity
            fromView?.transform = CGAffineTransform(translationX: -width * Self.parallaxFraction, y: 0)
            dim.alpha = 0.12
        }
        animator.addCompletion { _ in
            fromView?.transform = .identity
            dim.removeFromSuperview()
            transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
        }
        animator.startAnimation()
    }
}
