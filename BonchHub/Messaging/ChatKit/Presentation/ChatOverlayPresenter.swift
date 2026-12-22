import UIKit

protocol ChatOverlayDismissAware: AnyObject {
    func prepareForOverlayDismissal()
}

struct ChatOverlaySourceHighlight {
    let normalView: UIView
    let highlightedView: UIView
    let frameInWindow: CGRect
}

final class ChatOverlayPresenter {
    static let shared = ChatOverlayPresenter()

    private weak var sourceWindow: UIWindow?
    private var overlayWindow: UIWindow?
    private weak var navigationController: TelegramLikeChatNavigationController?
    private weak var hostViewController: ChatOverlayHostViewController?
    private var onDismiss: (() -> Void)?
    private var isInteractiveDismissal = false
    private var isPresentationAnimationInFlight = false
    private var workAwaitingFullPresentation: [() -> Void] = []

    func present(
        _ navigationController: TelegramLikeChatNavigationController,
        from sourceViewController: UIViewController,
        sourceHighlight: ChatOverlaySourceHighlight? = nil,
        onDismiss: @escaping () -> Void
    ) {
        guard overlayWindow == nil,
              let sourceWindow = sourceViewController.view.window ?? Self.applicationWindow,
              let windowScene = sourceWindow.windowScene
        else {
            return
        }

        let snapshotView = sourceWindow.snapshotView(afterScreenUpdates: false) ?? UIView(frame: sourceWindow.bounds)
        snapshotView.frame = sourceWindow.bounds

        let overlayWindow = PassThroughWindow(windowScene: windowScene)
        overlayWindow.frame = sourceWindow.bounds
        overlayWindow.windowLevel = .alert + 1
        overlayWindow.backgroundColor = .clear

        let hostViewController = ChatOverlayHostViewController(
            snapshotView: snapshotView,
            sourceHighlight: sourceHighlight,
            navigationController: navigationController
        )

        self.sourceWindow = sourceWindow
        self.overlayWindow = overlayWindow
        self.navigationController = navigationController
        self.hostViewController = hostViewController
        self.onDismiss = onDismiss

        overlayWindow.rootViewController = hostViewController
        overlayWindow.makeKeyAndVisible()
        hostViewController.loadViewIfNeeded()
        hostViewController.setProgress(0.0)

        isPresentationAnimationInFlight = true
        let movement = hostViewController.beginMovement()
        SystemPushMotion.animate {
            hostViewController.setProgress(1.0)
        } completion: { [weak self] _ in
            hostViewController.endMovement(movement)
            self?.runWorkAwaitingFullPresentation()
        }
    }

    var presentedNavigationController: TelegramLikeChatNavigationController? {
        navigationController
    }

    func whenFullyPresented(_ work: @escaping () -> Void) {
        guard overlayWindow != nil, isPresentationAnimationInFlight else {
            work()
            return
        }

        workAwaitingFullPresentation.append(work)
    }

    private func runWorkAwaitingFullPresentation() {
        isPresentationAnimationInFlight = false

        let work = workAwaitingFullPresentation
        workAwaitingFullPresentation.removeAll()
        work.forEach { $0() }
    }

    private static var applicationWindow: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }

        return scenes.flatMap(\.windows).first { $0.isKeyWindow }
            ?? scenes.flatMap(\.windows).first
    }

    func dismiss(_ navigationController: TelegramLikeChatNavigationController, animated: Bool) {
        guard self.navigationController === navigationController,
              let hostViewController
        else {
            return
        }

        notifyOverlayDismissAwareControllers(in: navigationController)

        endEditingInPresentedHierarchy(navigationController)
        hostViewController.beginReturningToSource()

        guard animated else {
            hostViewController.setProgress(0.0)
            cleanup()
            return
        }

        hostViewController.beginMovement()
        SystemPushMotion.animate {
            hostViewController.setProgress(0.0)
        } completion: { _ in
            self.cleanup()
        }
    }

    func dismissCurrent(animated: Bool) {
        guard let navigationController else { return }
        dismiss(navigationController, animated: animated)
    }

    func beginInteractiveDismissal(for navigationController: TelegramLikeChatNavigationController) {
        guard self.navigationController === navigationController else { return }
        notifyOverlayDismissAwareControllers(in: navigationController)
        endEditingInPresentedHierarchy(navigationController)
        hostViewController?.beginReturningToSource()
        hostViewController?.beginMovement()
        isInteractiveDismissal = true
    }

    func updateInteractiveDismissal(progress: CGFloat) {
        guard isInteractiveDismissal, let hostViewController else { return }
        hostViewController.setProgress(max(0.0, min(1.0, 1.0 - progress)))
    }

    func endInteractiveDismissal(shouldFinish: Bool, velocity: CGFloat) {
        guard isInteractiveDismissal, let navigationController, let hostViewController else { return }
        isInteractiveDismissal = false

        let target: CGFloat = shouldFinish ? 0.0 : 1.0
        let width = max(hostViewController.view.bounds.width, 1.0)
        let initialVelocity = SystemPushMotion.initialVelocity(
            progressVelocity: -velocity / width,
            distance: target - hostViewController.progress
        )
        let movement = hostViewController.beginMovement()

        SystemPushMotion.animate(initialVelocity: initialVelocity) {
            hostViewController.setProgress(target)
        } completion: { _ in
            if shouldFinish {
                self.dismiss(navigationController, animated: false)
            } else {
                hostViewController.endMovement(movement)
            }
        }
    }

    private func cleanup() {
        isPresentationAnimationInFlight = false
        workAwaitingFullPresentation.removeAll()
        hostViewController?.detachNavigationController()
        overlayWindow?.isHidden = true
        overlayWindow?.rootViewController = nil
        overlayWindow = nil
        hostViewController = nil
        navigationController = nil
        sourceWindow?.makeKeyAndVisible()
        sourceWindow = nil

        let onDismiss = self.onDismiss
        self.onDismiss = nil
        onDismiss?()
    }
    
    func refreshBackdrop() {
        guard overlayWindow != nil else { return }

        overlayWindow?.isOpaque = false
        hostViewController?.showLiveBackdrop()
    }

    private func endEditingInPresentedHierarchy(_ navigationController: TelegramLikeChatNavigationController) {
        UIView.performWithoutAnimation {
            navigationController.view.endEditing(true)
            navigationController.topViewController?.view.endEditing(true)
            navigationController.view.window?.endEditing(true)
        }
    }

    private func notifyOverlayDismissAwareControllers(in navigationController: TelegramLikeChatNavigationController) {
        for controller in navigationController.viewControllers {
            (controller as? ChatOverlayDismissAware)?.prepareForOverlayDismissal()
        }
    }
}

private final class ChatOverlayHostViewController: UIViewController {
    private let snapshotView: UIView
    private let sourceHighlight: ChatOverlaySourceHighlight?
    private var isReturningToSource = false
    private let dimView = UIView()
    private let cardView = SystemPushCardView()
    private let chatBackgroundView = UIView()
    private let chatNavigationController: TelegramLikeChatNavigationController
    private(set) var progress: CGFloat = 0.0
    private var laidOutBounds: CGRect = .null
    private var latestMovement = 0

    init(
        snapshotView: UIView,
        sourceHighlight: ChatOverlaySourceHighlight?,
        navigationController: TelegramLikeChatNavigationController
    ) {
        self.snapshotView = snapshotView
        self.sourceHighlight = sourceHighlight
        self.chatNavigationController = navigationController
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = ChatPalette.chatBackground
        dimView.backgroundColor = UIColor.black.withAlphaComponent(ChatOverlayDimming.maximumAlpha)
        chatBackgroundView.backgroundColor = ChatPalette.chatBackground

        view.addSubview(snapshotView)
        if let sourceHighlight {
            for rowView in [sourceHighlight.normalView, sourceHighlight.highlightedView] {
                rowView.frame = sourceHighlight.frameInWindow
                rowView.isUserInteractionEnabled = false
                snapshotView.addSubview(rowView)
            }
        }
        view.addSubview(dimView)
        view.addSubview(cardView)
        cardView.contentView.addSubview(chatBackgroundView)

        addChild(chatNavigationController)
        cardView.contentView.addSubview(chatNavigationController.view)
        chatNavigationController.didMove(toParent: self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutTransitionViewsIfNeeded()
        applyProgress()
    }

    func showLiveBackdrop() {
        guard isViewLoaded, snapshotView.superview != nil else { return }

        snapshotView.removeFromSuperview()
        view.backgroundColor = .clear
    }

    func setProgress(_ progress: CGFloat) {
        self.progress = max(0.0, min(1.0, progress))
        applyProgress()
    }

    func beginReturningToSource() {
        isReturningToSource = true
    }

    @discardableResult
    func beginMovement() -> Int {
        latestMovement += 1
        cardView.roundsCorners = true
        return latestMovement
    }

    func endMovement(_ movement: Int) {
        guard movement == latestMovement else { return }
        cardView.roundsCorners = false
    }

    private func applyProgress() {
        let bounds = view.bounds
        let width = bounds.width
        let clampedProgress = progress
        let chatMinX = width * (1.0 - clampedProgress)
        let backgroundOffset = -width * 0.3 * clampedProgress

        layoutTransitionViewsIfNeeded()

        snapshotView.transform = CGAffineTransform(translationX: backgroundOffset, y: 0.0)
        dimView.alpha = clampedProgress
        sourceHighlight?.highlightedView.alpha = isReturningToSource ? clampedProgress : 1.0

        cardView.transform = CGAffineTransform(translationX: chatMinX, y: 0.0)
    }

    private func layoutTransitionViewsIfNeeded() {
        let bounds = view.bounds
        guard !bounds.isEmpty, laidOutBounds != bounds else { return }

        laidOutBounds = bounds

        snapshotView.transform = .identity
        cardView.transform = .identity

        snapshotView.frame = bounds
        dimView.frame = bounds
        cardView.frame = bounds
        chatBackgroundView.frame = cardView.contentView.bounds
        chatNavigationController.view.frame = cardView.contentView.bounds
    }

    func detachNavigationController() {
        chatNavigationController.willMove(toParent: nil)
        chatNavigationController.view.removeFromSuperview()
        chatNavigationController.removeFromParent()
    }
}

enum ChatOverlayDimming {
    static let maximumAlpha: CGFloat = 0.1
}

private final class PassThroughWindow: UIWindow {
    override init(windowScene: UIWindowScene) {
        super.init(windowScene: windowScene)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
