import UIKit

private struct TelegramInteractiveTransitionGestureRecognizerDirections: OptionSet {
    var rawValue: Int

    static let leftEdge = TelegramInteractiveTransitionGestureRecognizerDirections(rawValue: 1 << 2)
    static let rightEdge = TelegramInteractiveTransitionGestureRecognizerDirections(rawValue: 1 << 3)
    static let leftCenter = TelegramInteractiveTransitionGestureRecognizerDirections(rawValue: 1 << 0)
    static let rightCenter = TelegramInteractiveTransitionGestureRecognizerDirections(rawValue: 1 << 1)

    static let right: TelegramInteractiveTransitionGestureRecognizerDirections = [.rightEdge, .rightCenter]
}

private final class TelegramInteractiveTransitionGestureRecognizer: UIPanGestureRecognizer {
    private let allowedDirections: (CGPoint) -> TelegramInteractiveTransitionGestureRecognizerDirections

    private var validatedGesture = false
    private var firstLocation = CGPoint()
    private var currentAllowedDirections: TelegramInteractiveTransitionGestureRecognizerDirections = []

    init(
        target: Any?,
        action: Selector?,
        allowedDirections: @escaping (CGPoint) -> TelegramInteractiveTransitionGestureRecognizerDirections
    ) {
        self.allowedDirections = allowedDirections
        super.init(target: target, action: action)

        maximumNumberOfTouches = 1
        delaysTouchesBegan = false
    }

    override func reset() {
        super.reset()

        validatedGesture = false
        currentAllowedDirections = []
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else {
            state = .failed
            return
        }

        let point = touch.location(in: view)
        let allowedDirections = allowedDirections(point)
        guard !allowedDirections.isEmpty else {
            state = .failed
            return
        }

        super.touchesBegan(touches, with: event)

        firstLocation = point
        currentAllowedDirections = allowedDirections
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else {
            state = .failed
            return
        }

        let location = touch.location(in: view)
        let translation = CGPoint(x: location.x - firstLocation.x, y: location.y - firstLocation.y)
        let absTranslationX = abs(translation.x)
        let absTranslationY = abs(translation.y)

        var fireBegan = false

        if !validatedGesture {
            if !currentAllowedDirections.contains(.leftCenter), translation.x < 0.0 {
                state = .failed
            } else if !currentAllowedDirections.contains(.rightCenter), translation.x > 0.0 {
                state = .failed
            } else {
                let totalMovement = sqrt(absTranslationX * absTranslationX + absTranslationY * absTranslationY)
                if totalMovement > 10.0 {
                    if absTranslationX >= absTranslationY {
                        validatedGesture = true
                        fireBegan = true
                    } else {
                        state = .failed
                    }
                } else if absTranslationY > 2.0, absTranslationY > absTranslationX * 2.0 {
                    state = .failed
                } else if absTranslationX > 2.0, absTranslationY * 2.0 < absTranslationX {
                    validatedGesture = true
                    fireBegan = true
                }
            }
        }

        guard validatedGesture else { return }

        super.touchesMoved(touches, with: event)
        if fireBegan, state == .possible {
            state = .began
        }
    }
}

final class TelegramLikeChatNavigationController: UINavigationController, UIGestureRecognizerDelegate, UINavigationControllerDelegate {
    private enum DismissGesture {
        static let finishVelocity: CGFloat = 1000.0
        static let finishProgress: CGFloat = 0.2

        static let settleTail: CFTimeInterval = 0.45
    }

    let transitionController = TelegramLikeChatTransitionController()
    var onDismiss: (() -> Void)?

    private weak var activeDismissGesture: UIPanGestureRecognizer?

    private enum DragTarget {
        case pop(ChatInteractivePopTransition)
        case expansion(ProfileExpansionTransition)
        case overlay
    }

    private var dragTarget: DragTarget?

    private var popInteraction: (UIViewControllerAnimatedTransitioning & UIViewControllerInteractiveTransitioning)?

    private var dismissDragLink: CADisplayLink?
    private var dismissDragEndedAt: CFTimeInterval?

    private lazy var dismissGestureRecognizer: UIScreenEdgePanGestureRecognizer = {
        let gesture = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handleDismissPan(_:)))
        gesture.edges = .left
        gesture.delegate = self
        return gesture
    }()

    private lazy var fullScreenDismissGestureRecognizer: TelegramInteractiveTransitionGestureRecognizer = {
        let gesture = TelegramInteractiveTransitionGestureRecognizer(target: self, action: #selector(handleDismissPan(_:))) { [weak self] _ in
            guard let self, self.presentedViewController == nil, !self.transitionController.isInteracting else {
                return []
            }
            return .right
        }
        gesture.delegate = self
        gesture.cancelsTouchesInView = true
        gesture.delaysTouchesBegan = false
        gesture.delaysTouchesEnded = false
        return gesture
    }()

    override init(rootViewController: UIViewController) {
        super.init(rootViewController: rootViewController)

        modalPresentationStyle = .custom
        modalPresentationCapturesStatusBarAppearance = true
        transitioningDelegate = transitionController
        delegate = self
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var childForStatusBarStyle: UIViewController? {
        topViewController
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = ChatPalette.chatBackground
        view.isOpaque = true
        interactivePopGestureRecognizer?.isEnabled = false
        view.addGestureRecognizer(dismissGestureRecognizer)
        view.addGestureRecognizer(fullScreenDismissGestureRecognizer)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)

        stopDismissDragClock()

        if isBeingDismissed || presentingViewController == nil {
            onDismiss?()
            onDismiss = nil
        }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard isDismissGestureRecognizer(gestureRecognizer) else { return true }
        guard presentedViewController == nil && !transitionController.isInteracting else { return false }
        guard transitionCoordinator == nil else { return false }
        guard gestureRecognizer === fullScreenDismissGestureRecognizer,
              fullScreenDismissGestureRecognizer.numberOfTouches == 0
        else {
            return true
        }

        let velocity = fullScreenDismissGestureRecognizer.velocity(in: fullScreenDismissGestureRecognizer.view)
        if abs(velocity.y) > 4.0, abs(velocity.y) > abs(velocity.x) * 2.5 {
            return false
        }
        if velocity.x < 4.0 {
            return false
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === fullScreenDismissGestureRecognizer else { return true }

        if isInteractiveControl(touch.view) {
            return false
        }

        let location = touch.location(in: view)
        return view.bounds.contains(location)
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        false
    }

    @objc
    private func handleDismissPan(_ gestureRecognizer: UIPanGestureRecognizer) {
        switch gestureRecognizer.state {
        case .began:
            activeDismissGesture = gestureRecognizer
            if viewControllers.count > 1 {
                let top = viewControllers[viewControllers.count - 1]
                let below = viewControllers[viewControllers.count - 2]
                if ProfileExpansionTransition.applies(top: top, bottom: below) {
                    let location = gestureRecognizer.location(in: view)
                    let translation = gestureRecognizer.translation(in: view)
                    let interaction = ProfileExpansionTransition(
                        operation: .pop,
                        interactiveFrom: CGPoint(x: location.x - translation.x, y: location.y - translation.y)
                    )
                    popInteraction = interaction
                    dragTarget = .expansion(interaction)
                } else {
                    let interaction = ChatInteractivePopTransition()
                    popInteraction = interaction
                    dragTarget = .pop(interaction)
                }
                popViewController(animated: true)
            } else {
                dragTarget = .overlay
                ChatOverlayPresenter.shared.beginInteractiveDismissal(for: self)
            }
            startDismissDragClock()
        case .changed:
            break
        case .ended, .cancelled:
            guard activeDismissGesture === gestureRecognizer else { break }

            let progress = dismissProgress(of: gestureRecognizer)
            let velocity = gestureRecognizer.velocity(in: view).x
            let shouldFinish = gestureRecognizer.state == .ended
                && (velocity > DismissGesture.finishVelocity || progress > DismissGesture.finishProgress)

            switch dragTarget {
            case let .pop(interaction):
                interaction.update(progress)
                interaction.end(
                    shouldFinish: shouldFinish,
                    progressVelocity: velocity / max(view.bounds.width, 1.0)
                )
                popInteraction = nil
            case let .expansion(interaction):
                interaction.end(
                    translation: gestureRecognizer.translation(in: view),
                    velocity: gestureRecognizer.velocity(in: view),
                    isCancelled: gestureRecognizer.state != .ended
                )
                popInteraction = nil
            case .overlay:
                ChatOverlayPresenter.shared.updateInteractiveDismissal(progress: progress)
                ChatOverlayPresenter.shared.endInteractiveDismissal(shouldFinish: shouldFinish, velocity: velocity)
            case nil:
                break
            }

            dragTarget = nil
            activeDismissGesture = nil
            dismissDragEndedAt = CACurrentMediaTime()
        default:
            break
        }
    }

    private func dismissProgress(of gestureRecognizer: UIPanGestureRecognizer) -> CGFloat {
        let translation = gestureRecognizer.translation(in: view).x
        return max(0.0, min(1.0, translation / max(view.bounds.width, 1.0)))
    }

    private func startDismissDragClock() {
        dismissDragEndedAt = nil
        guard dismissDragLink == nil else { return }

        let link = CADisplayLink(target: self, selector: #selector(stepDismissDragClock))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        dismissDragLink = link
    }

    @objc
    private func stepDismissDragClock() {
        if let gestureRecognizer = activeDismissGesture {
            let progress = dismissProgress(of: gestureRecognizer)
            switch dragTarget {
            case let .pop(interaction):
                interaction.update(progress)
            case let .expansion(interaction):
                interaction.update(translation: gestureRecognizer.translation(in: view))
            case .overlay:
                ChatOverlayPresenter.shared.updateInteractiveDismissal(progress: progress)
            case nil:
                break
            }
            return
        }

        guard let endedAt = dismissDragEndedAt,
              CACurrentMediaTime() - endedAt < DismissGesture.settleTail
        else {
            stopDismissDragClock()
            return
        }
    }

    private func stopDismissDragClock() {
        dismissDragLink?.invalidate()
        dismissDragLink = nil
        dismissDragEndedAt = nil
    }

    private func isDismissGestureRecognizer(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        gestureRecognizer === dismissGestureRecognizer || gestureRecognizer === fullScreenDismissGestureRecognizer
    }

    private func isInteractiveControl(_ view: UIView?) -> Bool {
        guard let view else { return false }
        if view is UIControl || view is UITextView || view is UITextField {
            return true
        }
        return isInteractiveControl(view.superview)
    }

    func navigationController(
        _ navigationController: UINavigationController,
        animationControllerFor operation: UINavigationController.Operation,
        from fromVC: UIViewController,
        to toVC: UIViewController
    ) -> UIViewControllerAnimatedTransitioning? {
        switch operation {
        case .push:
            if ProfileExpansionTransition.applies(top: toVC, bottom: fromVC) {
                return ProfileExpansionTransition(operation: .push)
            }
            return TelegramLikeChatSlideAnimator(mode: .present)
        case .pop:
            if let popInteraction {
                return popInteraction
            }
            if ProfileExpansionTransition.applies(top: fromVC, bottom: toVC) {
                return ProfileExpansionTransition(operation: .pop)
            }
            return TelegramLikeChatSlideAnimator(mode: .dismiss)
        default:
            return nil
        }
    }

    func navigationController(
        _ navigationController: UINavigationController,
        interactionControllerFor animationController: UIViewControllerAnimatedTransitioning
    ) -> UIViewControllerInteractiveTransitioning? {
        popInteraction
    }
}
