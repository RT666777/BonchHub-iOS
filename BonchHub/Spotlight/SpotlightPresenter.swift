import SwiftUI
import UIKit

@MainActor
enum SpotlightPresenter {
    enum Outcome {
        case dismissed
        case action
        case submitted
    }

    private static let windowLevel = UIWindow.Level.normal + 1

    private static var window: UIWindow?

    static var canPresentUnobtrusively: Bool {
        guard window == nil, let appWindow = applicationWindow, appWindow.isKeyWindow,
              let root = appWindow.rootViewController else { return false }
        return root.presentedViewController == nil && root.transitionCoordinator == nil
    }

    static var screenPixelSize: CGSize {
        applicationWindow?.windowScene?.screen.nativeBounds.size ?? CGSize(width: 1320, height: 2868)
    }

    @discardableResult
    static func present(
        _ spotlight: Spotlight,
        artwork: SpotlightArtwork?,
        submit: (@MainActor ([String: SpotlightAnswer]) async throws -> Void)? = nil,
        onShown: () -> Void = {},
        onFinish: @escaping (Outcome) -> Void = { _ in }
    ) -> Bool {
        guard window == nil, let appWindow = applicationWindow, let scene = appWindow.windowScene else {
            return false
        }

        let form = spotlight.form.map { form in
            SpotlightFormModel(form: form, send: submit ?? { _ in
                try await Task.sleep(for: .milliseconds(700))
            })
        }
        let controller = SpotlightOverlayController(
            spotlight: spotlight,
            artwork: artwork,
            bottomInset: appWindow.safeAreaInsets.bottom,
            form: form
        )
        let overlay = UIWindow(windowScene: scene)
        overlay.windowLevel = windowLevel
        overlay.backgroundColor = .clear
        overlay.rootViewController = controller
        controller.onFinish = { [weak appWindow] outcome in
            overlay.isHidden = true
            overlay.rootViewController = nil
            if window === overlay { window = nil }
            if form != nil, appWindow?.isHidden == false { appWindow?.makeKey() }
            onFinish(outcome)
        }
        window = overlay
        if form != nil {
            overlay.makeKeyAndVisible()
        } else {
            overlay.isHidden = false
        }
        onShown()
        return true
    }

    private static var applicationWindow: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
        return scene?.windows.first { $0.windowLevel == .normal && !$0.isHidden }
    }
}

private final class SpotlightOverlayController: UIViewController, UIGestureRecognizerDelegate {
    var onFinish: (SpotlightPresenter.Outcome) -> Void = { _ in }

    private let form: SpotlightFormModel?
    private let dimView = UIView()
    private let sheetView = UIView()
    private let host: UIHostingController<SpotlightCardView>
    private let handlers = SpotlightCardHandlers()

    private var animator: UIViewPropertyAnimator?
    private var outcome = SpotlightPresenter.Outcome.dismissed
    private var didStartEntrance = false
    private var isClosing = false
    private var dragOrigin: CGFloat = 0
    private var stretch: CGFloat = 0
    private var stretchLink: CADisplayLink?
    private var stretchSpring: (start: CFTimeInterval, from: CGFloat, velocity: CGFloat)?
    private var panDragsSheet = false
    private weak var panScrollView: UIScrollView?

    private static let cornerRadius: CGFloat = 38
    private static let regularSize = CGSize(width: 560, height: 820)
    private static let regularMargin: CGFloat = 40
    private static let springDuration: TimeInterval = 0.5
    private static let springMass: CGFloat = 3
    private static let springStiffness: CGFloat = 1000
    private static let springDamping: CGFloat = 500
    private static let rubberBandCoefficient: CGFloat = 0.55
    private static let fadeDuration: TimeInterval = 0.25
    private static let dismissFraction: CGFloat = 0.3
    private static let dismissVelocity: CGFloat = 900
    private static let guardedResistance: CGFloat = 0.25

    init(spotlight: Spotlight, artwork: SpotlightArtwork?, bottomInset: CGFloat, form: SpotlightFormModel?) {
        self.form = form
        host = UIHostingController(
            rootView: SpotlightCardView(
                spotlight: spotlight,
                artwork: artwork,
                bottomInset: bottomInset,
                hasAction: form == nil && spotlight.linkTarget != nil,
                form: form,
                handlers: handlers
            )
        )
        super.init(nibName: nil, bundle: nil)
        handlers.close = { [weak self] in
            self?.close(form?.phase == .sent ? .submitted : .dismissed)
        }
        handlers.action = { [weak self] in self?.close(.action) }
        handlers.done = { [weak self] in self?.close(.submitted) }
    }

    private var isDismissalGuarded: Bool {
        form?.hasUnsentChanges ?? false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        dimView.backgroundColor = UIColor { traits in
            UIColor.black.withAlphaComponent(traits.userInterfaceStyle == .dark ? 0.5 : 0.3)
        }
        dimView.alpha = 0
        dimView.frame = view.bounds
        dimView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dimView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dimTapped)))
        view.addSubview(dimView)

        sheetView.backgroundColor = .black
        sheetView.clipsToBounds = true
        sheetView.layer.cornerRadius = Self.cornerRadius
        sheetView.layer.cornerCurve = .continuous
        sheetView.accessibilityViewIsModal = true
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned))
        pan.delegate = self
        sheetView.addGestureRecognizer(pan)
        view.addSubview(sheetView)

        host.overrideUserInterfaceStyle = .dark
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.frame = sheetView.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sheetView.addSubview(host.view)
        host.didMove(toParent: self)

        if form != nil {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(keyboardWillChangeFrame),
                name: UIResponder.keyboardWillChangeFrameNotification,
                object: nil
            )
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        applyStretch()
        sheetView.layer.maskedCorners = isCompact
            ? [.layerMinXMinYCorner, .layerMaxXMinYCorner]
            : [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]

        guard !didStartEntrance, view.bounds.height > 0 else { return }
        didStartEntrance = true
        enter()
    }

    override func accessibilityPerformEscape() -> Bool {
        handlers.close()
        return true
    }

    private var isCompact: Bool {
        traitCollection.horizontalSizeClass != .regular
    }

    private var sheetFrame: CGRect {
        let bounds = view.bounds
        if isCompact {
            let top = view.safeAreaInsets.top
            return CGRect(x: 0, y: top, width: bounds.width, height: bounds.height - top)
        }
        let size = CGSize(
            width: min(Self.regularSize.width, bounds.width - 2 * Self.regularMargin),
            height: min(Self.regularSize.height, bounds.height - 2 * Self.regularMargin)
        )
        return CGRect(
            x: (bounds.width - size.width) / 2,
            y: (bounds.height - size.height) / 2,
            width: size.width,
            height: size.height
        )
    }

    private var offscreenOffset: CGFloat {
        view.bounds.height - sheetFrame.minY
    }

    private var offset: CGFloat {
        get { sheetView.transform.ty - stretch }
        set {
            stretch = max(0, -newValue)
            sheetView.transform = CGAffineTransform(translationX: 0, y: max(0, newValue))
            applyStretch()
        }
    }

    private func applyStretch() {
        let frame = sheetFrame
        let height = frame.height + stretch
        sheetView.bounds.size = CGSize(width: frame.width, height: height)
        sheetView.center = CGPoint(x: frame.midX, y: frame.maxY - height / 2)
        if stretch > 0 { sheetView.layoutIfNeeded() }
    }

    private func rubberBand(_ pull: CGFloat) -> CGFloat {
        let limit = view.bounds.height
        return (1 - 1 / (pull * Self.rubberBandCoefficient / limit + 1)) * limit
    }

    private func pull(forStretch stretch: CGFloat) -> CGFloat {
        let limit = view.bounds.height
        guard stretch < limit else { return .greatestFiniteMagnitude }
        return limit / Self.rubberBandCoefficient * stretch / (limit - stretch)
    }

    private func enter() {
        if UIAccessibility.isReduceMotionEnabled {
            view.alpha = 0
            dimView.alpha = 1
            UIView.animate(withDuration: Self.fadeDuration, delay: 0, options: .allowUserInteraction) {
                self.view.alpha = 1
            }
        } else {
            offset = offscreenOffset
            slide(to: 0, velocity: 0)
        }
        UIAccessibility.post(notification: .screenChanged, argument: sheetView)
    }

    private func close(_ outcome: SpotlightPresenter.Outcome, velocity: CGFloat = 0) {
        guard !isClosing else { return }
        isClosing = true
        self.outcome = outcome
        view.endEditing(true)
        view.window?.isUserInteractionEnabled = false

        if UIAccessibility.isReduceMotionEnabled {
            animator?.stopAnimation(true)
            stopStretchSpring()
            UIView.animate(withDuration: Self.fadeDuration) {
                self.view.alpha = 0
            } completion: { _ in
                self.onFinish(self.outcome)
            }
        } else {
            slide(to: offscreenOffset, velocity: velocity) { [weak self] in
                guard let self else { return }
                onFinish(self.outcome)
            }
        }
    }

    private func slide(to target: CGFloat, velocity: CGFloat, completion: (() -> Void)? = nil) {
        animator?.stopAnimation(true)
        stopStretchSpring()
        if stretch > 0 { offset = max(0, offset) }

        let distance = target - offset
        let relativeVelocity = abs(distance) > 1 ? velocity / distance : 0
        let timing = UISpringTimingParameters(
            mass: Self.springMass,
            stiffness: Self.springStiffness,
            damping: Self.springDamping,
            initialVelocity: CGVector(dx: relativeVelocity, dy: relativeVelocity)
        )
        let animator = UIViewPropertyAnimator(duration: Self.springDuration, timingParameters: timing)
        let dimAlpha: CGFloat = target == 0 ? 1 : 0
        animator.addAnimations {
            self.offset = target
            self.dimView.alpha = dimAlpha
        }
        animator.addCompletion { [weak self] position in
            guard position == .end else { return }
            self?.animator = nil
            completion?()
        }
        self.animator = animator
        animator.startAnimation()
    }

    private func releaseStretch(velocity: CGFloat) {
        stopStretchSpring()
        stretchSpring = (CACurrentMediaTime(), offset, velocity)
        let link = CADisplayLink(target: self, selector: #selector(stretchFrame))
        link.add(to: .main, forMode: .common)
        stretchLink = link
    }

    private func stopStretchSpring() {
        stretchLink?.invalidate()
        stretchLink = nil
        stretchSpring = nil
    }

    @objc private func stretchFrame(_ link: CADisplayLink) {
        guard let spring = stretchSpring else { return }
        let t = link.targetTimestamp - spring.start
        if t >= Self.springDuration {
            stopStretchSpring()
            offset = 0
            return
        }
        let omega = (Self.springStiffness / Self.springMass).squareRoot()
        let x0 = spring.from
        let v0 = spring.velocity
        let tt = CGFloat(t)
        offset = (x0 + (v0 + omega * x0) * tt) * exp(-omega * tt)
    }

    @objc private func keyboardWillChangeFrame(_ notification: Notification) {
        guard let form, let window = view.window,
              let end = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
        else { return }
        let keyboard = view.convert(end, from: window.screen.coordinateSpace)
        let docked = keyboard.maxY >= view.bounds.maxY - 1 && keyboard.width >= view.bounds.width * 0.9
        let lift = docked ? max(0, sheetFrame.maxY - keyboard.minY) : 0
        guard abs(lift - form.keyboardLift) > 0.5 else { return }
        if UIAccessibility.isReduceMotionEnabled {
            form.keyboardLift = lift
        } else {
            withAnimation(.interpolatingSpring(
                mass: Self.springMass,
                stiffness: Self.springStiffness,
                damping: Self.springDamping
            )) {
                form.keyboardLift = lift
            }
        }
    }

    @objc private func dimTapped() {
        if isDismissalGuarded {
            view.endEditing(true)
            return
        }
        close(.dismissed)
    }

    private func scrollView(under recognizer: UIGestureRecognizer) -> UIScrollView? {
        var candidate = sheetView.hitTest(recognizer.location(in: sheetView), with: nil)
        while let current = candidate, current !== sheetView {
            if let scroll = current as? UIScrollView, scroll.isScrollEnabled,
               scroll.contentSize.height > scroll.bounds.height - scroll.adjustedContentInset.top
                   - scroll.adjustedContentInset.bottom + 1 {
                return scroll
            }
            candidate = current.superview
        }
        return nil
    }

    private func isAtTop(_ scroll: UIScrollView) -> Bool {
        scroll.contentOffset.y <= -scroll.adjustedContentInset.top + 0.5
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        (other.view as? UIScrollView)?.isDescendant(of: sheetView) == true && other is UIPanGestureRecognizer
    }

    @objc private func panned(_ recognizer: UIPanGestureRecognizer) {
        guard !isClosing, !UIAccessibility.isReduceMotionEnabled else { return }
        let travel = offscreenOffset

        switch recognizer.state {
        case .began:
            if let scroll = scrollView(under: recognizer) {
                let downward = recognizer.velocity(in: view).y > 0
                panDragsSheet = downward && isAtTop(scroll)
                panScrollView = panDragsSheet ? scroll : nil
            } else {
                panDragsSheet = true
                panScrollView = nil
            }
            guard panDragsSheet else { return }
            view.endEditing(true)
            animator?.stopAnimation(true)
            animator = nil
            stopStretchSpring()
            let current = offset
            dragOrigin = current < 0 ? -pull(forStretch: -current) : current
        case .changed:
            guard panDragsSheet else { return }
            if let scroll = panScrollView {
                scroll.contentOffset.y = -scroll.adjustedContentInset.top
            }
            let raw = dragOrigin + recognizer.translation(in: view).y
            let next = raw < 0 ? -rubberBand(-raw) : (isDismissalGuarded ? raw * Self.guardedResistance : raw)
            offset = next
            dimView.alpha = 1 - max(0, min(1, next / travel))
        case .ended, .cancelled, .failed:
            guard panDragsSheet else { return }
            panDragsSheet = false
            panScrollView = nil
            let velocity = recognizer.velocity(in: view).y
            let shouldClose = !isDismissalGuarded && recognizer.state == .ended
                && (velocity > Self.dismissVelocity
                    || (offset > sheetFrame.height * Self.dismissFraction && velocity > -Self.dismissVelocity / 3))
            if shouldClose {
                close(.dismissed, velocity: velocity)
            } else if offset < 0 {
                releaseStretch(velocity: velocity)
            } else {
                slide(to: 0, velocity: velocity)
            }
        default:
            break
        }
    }
}
