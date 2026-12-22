import UIKit

struct ProfileExpansionSourceLoan {
    let origin: CGRect
    let companion: CGRect?
    let companionImage: UIImage?
    let labels: [(view: UIView, frame: CGRect)]
    let isDark: Bool
    let restore: () -> Void
}

struct ProfileExpansionDestinationLoan {
    let card: UIView?
    let cardFrame: CGRect?
    let photoFrame: CGRect?
    let photoImage: UIImage?
    let photoPlaceholderColor: UIColor
    let photoCornerRadius: CGFloat
    let labelTargets: [(center: CGPoint, width: CGFloat)]
    let listViews: [UIView]
    let pageEdge: CGFloat
}

@MainActor
protocol ProfileExpansionSource: UIViewController {
    func lendProfileExpansionSource(in screen: UIView) -> ProfileExpansionSourceLoan?
}

@MainActor
protocol ProfileExpansionDestination: UIViewController {
    var expandsFromChatHeader: Bool { get }
    func lendProfileExpansionDestination(in screen: UIView) -> ProfileExpansionDestinationLoan?
    func returnProfileExpansionDestination()
}

@MainActor
private final class ProfileExpansionDrops {
    private static let containerWarmUp: CFTimeInterval = 0.1

    let view = UIView()
    let card: CALayer
    let ring: CALayer
    let fade: CALayer
    private let containerContent: UIView?
    private var waiting: [UIView] = []
    private let shownAt = CACurrentMediaTime()

    init(size: CGSize, mergeSpacing: CGFloat, isDark: Bool, showsAtOnce: Bool) {
        let view = view
        view.frame = CGRect(origin: .zero, size: size)
        view.isUserInteractionEnabled = false
        let style: UIUserInterfaceStyle = isDark ? .dark : .light

        if #available(iOS 26.0, *), UserMessagingTelegramNavigationStyle.usesNativeGlass {
            let effect = UIGlassContainerEffect()
            effect.spacing = mergeSpacing
            let container = UIVisualEffectView(effect: effect)
            container.frame = view.bounds
            container.overrideUserInterfaceStyle = style
            view.addSubview(container)

            let drops = (0 ..< 2).map { _ in
                let drop = UIVisualEffectView(effect: UserMessagingTelegramNavigationStyle.headerGlassEffect(isInteractive: false))
                drop.overrideUserInterfaceStyle = style
                drop.clipsToBounds = true
                drop.layer.cornerCurve = .continuous
                (showsAtOnce ? view : container.contentView).addSubview(drop)
                return drop
            }
            if showsAtOnce {
                waiting = drops
            }
            card = drops[0].layer
            ring = drops[1].layer
            fade = container.layer
            containerContent = container.contentView
        } else {
            let traits = UITraitCollection(userInterfaceStyle: style)
            let material = UIVisualEffectView(effect: UserMessagingTelegramNavigationStyle.blurEffect(for: traits))
            material.frame = view.bounds
            material.overrideUserInterfaceStyle = style
            material.contentView.backgroundColor = UserMessagingTelegramNavigationStyle.legacyGlassFillColor(for: traits)
            let mask = UIView(frame: view.bounds)
            let shapes = (0 ..< 2).map { _ in
                let shape = CALayer()
                shape.backgroundColor = UIColor.black.cgColor
                shape.cornerCurve = .continuous
                mask.layer.addSublayer(shape)
                return shape
            }
            material.mask = mask
            view.addSubview(material)
            card = shapes[0]
            ring = shapes[1]
            fade = mask.layer
            containerContent = nil
        }
    }

    func joinContainerWhenWarm() {
        guard !waiting.isEmpty else { return }
        let remaining = max(0.0, Self.containerWarmUp - (CACurrentMediaTime() - shownAt))
        DispatchQueue.main.asyncAfter(deadline: .now() + remaining) { [weak self] in
            guard let self, let containerContent = self.containerContent else { return }
            for drop in self.waiting {
                containerContent.addSubview(drop)
            }
            self.waiting = []
        }
    }
}

@MainActor
final class ProfileExpansionRenderer {
    private static let keyPrefix = "profileExpansion."

    private let source: ProfileExpansionSourceLoan
    private let destination: ProfileExpansionDestinationLoan
    private weak var destinationController: ProfileExpansionDestination?
    private let topView: UIView
    private let size: CGSize
    let choreography: ProfileExpansionChoreography

    private let underView = UIView()
    private let shadowView = UIView()
    private let drops: ProfileExpansionDrops
    private let overlayView = UIView()
    private let cardMask = CALayer()
    private let photoLayer = CALayer()
    private let companionLayer = CALayer()
    private let photoCover = CALayer()
    private var labelHosts: [UIView] = []
    private var touchedLayers: [CALayer] = []
    private var isEnded = false

    init?(
        source sourceController: ProfileExpansionSource,
        destination destinationController: ProfileExpansionDestination,
        topView: UIView,
        container: UIView,
        isOpening: Bool
    ) {
        guard let source = sourceController.lendProfileExpansionSource(in: container) else { return nil }
        guard let destination = destinationController.lendProfileExpansionDestination(in: container) else {
            source.restore()
            return nil
        }
        self.source = source
        self.destination = destination
        self.destinationController = destinationController
        self.topView = topView
        size = container.bounds.size

        var labels: [ProfileExpansionLabelGeometry] = []
        for (index, label) in source.labels.enumerated() {
            let target = index < destination.labelTargets.count ? destination.labelTargets[index] : nil
            labels.append(ProfileExpansionLabelGeometry(
                sourceCenter: CGPoint(x: label.frame.midX, y: label.frame.midY),
                sourceSize: label.frame.size,
                destinationCenter: target?.center ?? CGPoint(x: label.frame.midX, y: label.frame.midY),
                destinationWidth: target?.width ?? label.frame.width
            ))
        }
        let hasCard = destination.card != nil && destination.cardFrame != nil
        let screenCornerRadius = (container.window?.screen ?? UIScreen.main).displayCornerRadius
        let geometry = ProfileExpansionGeometry(
            screenSize: size,
            screenCornerRadius: screenCornerRadius,
            origin: source.origin,
            companion: source.companion,
            card: hasCard ? destination.cardFrame : nil,
            photo: hasCard ? destination.photoFrame : nil,
            photoCornerRadius: destination.photoCornerRadius,
            labels: labels,
            pageEdge: destination.pageEdge
        )
        choreography = ProfileExpansionChoreography(geometry: geometry, duration: ProfileExpansionSpring.open.response)
        let first = choreography.frame(ProfileExpansionClock(time: isOpening ? 0 : 1, isOpening: isOpening))
        drops = ProfileExpansionDrops(
            size: size,
            mergeSpacing: geometry.dropMergeSpacing,
            isDark: source.isDark,
            showsAtOnce: first.glass > 0.001
        )

        build(in: container, first: first)
    }

    private func build(in container: UIView, first: ProfileExpansionFrame) {
        let bounds = CGRect(origin: .zero, size: size)
        let geometry = choreography.geometry

        underView.frame = bounds
        underView.isUserInteractionEnabled = false
        shadowView.frame = bounds
        shadowView.layer.shadowColor = UIColor.black.cgColor
        shadowView.layer.shadowRadius = 24
        shadowView.layer.shadowOffset = CGSize(width: 0, height: 10)
        shadowView.layer.shadowOpacity = 0
        shadowView.layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: geometry.screenCornerRadius).cgPath
        underView.addSubview(shadowView)
        drops.ring.isHidden = geometry.companion == nil
        underView.addSubview(drops.view)
        container.insertSubview(underView, belowSubview: topView)

        cardMask.backgroundColor = UIColor.black.cgColor
        cardMask.cornerCurve = .continuous
        topView.layer.mask = cardMask

        overlayView.frame = bounds
        overlayView.isUserInteractionEnabled = false
        container.insertSubview(overlayView, aboveSubview: topView)

        companionLayer.contents = source.companionImage?.cgImage
        companionLayer.contentsScale = source.companionImage?.scale ?? UIScreen.main.scale
        companionLayer.contentsGravity = .resizeAspectFill
        companionLayer.masksToBounds = true
        if geometry.photo != nil {
            let image = destination.photoImage
            photoLayer.contents = image?.cgImage
            photoLayer.contentsScale = image?.scale ?? UIScreen.main.scale
            photoLayer.contentsGravity = .resizeAspectFill
            photoLayer.backgroundColor = image == nil
                ? nil
                : destination.photoPlaceholderColor.resolvedColor(with: topView.traitCollection).cgColor
            photoLayer.masksToBounds = true
            photoLayer.cornerCurve = .continuous
            photoLayer.addSublayer(companionLayer)
            overlayView.layer.addSublayer(photoLayer)

            if let card = destination.card, let photo = destination.photoFrame {
                photoCover.frame = card.convert(photo, from: container)
                photoCover.cornerRadius = destination.photoCornerRadius
                photoCover.cornerCurve = .continuous
                photoCover.backgroundColor = destination.photoPlaceholderColor.resolvedColor(with: card.traitCollection).cgColor
                card.layer.addSublayer(photoCover)
            }
        } else if let companion = geometry.companion {
            let diameter = geometry.companionPhotoDiameter
            companionLayer.frame = CGRect(x: companion.midX - diameter * 0.5, y: companion.midY - diameter * 0.5, width: diameter, height: diameter)
            companionLayer.cornerRadius = diameter * 0.5
            drops.view.layer.addSublayer(companionLayer)
        }

        for label in source.labels {
            let host = UIView()
            host.isUserInteractionEnabled = false
            host.bounds = CGRect(origin: .zero, size: label.frame.size)
            label.view.frame = host.bounds
            host.addSubview(label.view)
            overlayView.addSubview(host)
            labelHosts.append(host)
        }

        apply(first, pose: .none)
    }

    func update(time: CGFloat, isOpening: Bool, pose: ProfileExpansionCardPose) {
        removeKeyframes()
        apply(choreography.frame(ProfileExpansionClock(time: time, isOpening: isOpening)), pose: pose)
    }

    private func apply(_ frame: ProfileExpansionFrame, pose: ProfileExpansionCardPose) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in [cardMask, drops.card] {
            layer.frame = frame.card
            layer.cornerRadius = frame.cardCornerRadius
        }
        if let ring = frame.ring {
            drops.ring.frame = ring
            drops.ring.cornerRadius = frame.ringCornerRadius
        }
        drops.fade.opacity = Float(frame.glass)
        if let photo = frame.photo {
            photoLayer.frame = photo
            photoLayer.cornerRadius = frame.photoCornerRadius
            companionLayer.frame = CGRect(origin: .zero, size: photo.size)
        }
        companionLayer.opacity = Float(frame.companionContent)
        for (index, host) in labelHosts.enumerated() where index < frame.labels.count {
            let label = frame.labels[index]
            host.layer.position = label.center
            host.layer.transform = CATransform3DMakeScale(label.scale, label.scale, 1)
            host.layer.opacity = Float(label.alpha)
        }
        let transform = viewTransform(pose)
        for view in [topView, overlayView, drops.view, shadowView] {
            view.transform = transform
        }
        shadowView.layer.shadowOpacity = Float(0.3 * pose.fade(width: size.width))
        CATransaction.commit()
    }

    private func viewTransform(_ pose: ProfileExpansionCardPose) -> CGAffineTransform {
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        return CGAffineTransform(translationX: center.x, y: center.y)
            .concatenating(pose.transform(width: size.width))
            .concatenating(CGAffineTransform(translationX: -center.x, y: -center.y))
    }

    func animate(_ timeline: ProfileExpansionTimeline, completion: @escaping () -> Void) {
        let frames = timeline.times.map {
            choreography.frame(ProfileExpansionClock(time: $0, isOpening: timeline.isOpening))
        }
        guard let last = frames.last else {
            completion()
            return
        }
        let poses = timeline.poses.count == frames.count ? timeline.poses : frames.map { _ in .none }
        let duration = timeline.duration
        removeKeyframes()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let once = ProfileExpansionOnce(completion)
        let finish: @MainActor @Sendable () -> Void = { once.fire() }
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { finish() } }

        apply(last, pose: poses.last ?? .none)

        func add(_ layer: CALayer, _ keyPath: String, _ values: [Any]) {
            guard let first = values.first as AnyObject?,
                  values.contains(where: { !($0 as AnyObject).isEqual(first) })
            else { return }
            let animation = CAKeyframeAnimation(keyPath: keyPath)
            animation.values = values
            animation.calculationMode = .linear
            animation.duration = duration
            animation.fillMode = .both
            animation.isRemovedOnCompletion = false
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            layer.add(animation, forKey: Self.keyPrefix + keyPath)
            if !touchedLayers.contains(where: { $0 === layer }) {
                touchedLayers.append(layer)
            }
        }
        func point(_ p: CGPoint) -> NSValue { NSValue(cgPoint: p) }
        func bounds(_ r: CGRect) -> NSValue { NSValue(cgRect: CGRect(origin: .zero, size: r.size)) }
        func number(_ v: CGFloat) -> NSNumber { NSNumber(value: Float(v)) }
        func center(_ r: CGRect) -> NSValue { point(CGPoint(x: r.midX, y: r.midY)) }
        func shape(_ layer: CALayer, _ rect: (ProfileExpansionFrame) -> CGRect, _ radius: (ProfileExpansionFrame) -> CGFloat) {
            add(layer, "position", frames.map { center(rect($0)) })
            add(layer, "bounds", frames.map { bounds(rect($0)) })
            add(layer, "cornerRadius", frames.map { number(radius($0)) })
        }

        for layer in [cardMask, drops.card] {
            shape(layer, \.card, \.cardCornerRadius)
        }
        if last.ring != nil {
            shape(drops.ring, { $0.ring ?? .zero }, \.ringCornerRadius)
        }
        add(drops.fade, "opacity", frames.map { number($0.glass) })

        if last.photo != nil {
            shape(photoLayer, { $0.photo ?? .zero }, \.photoCornerRadius)
            add(companionLayer, "position", frames.map { point(CGPoint(x: ($0.photo?.width ?? 0) * 0.5, y: ($0.photo?.height ?? 0) * 0.5)) })
            add(companionLayer, "bounds", frames.map { bounds($0.photo ?? .zero) })
        }
        add(companionLayer, "opacity", frames.map { number($0.companionContent) })

        for (index, host) in labelHosts.enumerated() {
            let labels = frames.map { $0.labels[index] }
            add(host.layer, "position", labels.map { point($0.center) })
            add(host.layer, "transform", labels.map { NSValue(caTransform3D: CATransform3DMakeScale($0.scale, $0.scale, 1)) })
            add(host.layer, "opacity", labels.map { number($0.alpha) })
        }

        add(topView.layer, "opacity", frames.map { number($0.background) })
        for view in destination.listViews {
            add(view.layer, "opacity", frames.map { number($0.list) })
            add(view.layer, "transform", frames.map {
                NSValue(caTransform3D: CATransform3DConcat(view.layer.transform, CATransform3DMakeTranslation(0, $0.page, 0)))
            })
        }
        if let card = destination.card, let rest = destination.cardFrame {
            add(card.layer, "transform", frames.map { NSValue(caTransform3D: flyerTransform(card: card.layer, rest: rest, frame: $0)) })
            add(card.layer, "opacity", frames.map { number($0.flyerAlpha) })
        }

        if poses.contains(where: { $0.isActive }) {
            let transforms = poses.map { NSValue(caTransform3D: CATransform3DMakeAffineTransform(viewTransform($0))) }
            for layer in [topView.layer, overlayView.layer, drops.view.layer, shadowView.layer] {
                add(layer, "transform", transforms)
            }
            add(shadowView.layer, "shadowOpacity", zip(poses, timeline.times).map {
                number(0.3 * $0.0.fade(width: size.width) * ProfileExpansionCurve.smooth(ProfileExpansionCurve.ramp($0.1, 0.8, 1.0)))
            })
        }

        CATransaction.commit()
        drops.joinContainerWhenWarm()

        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.5, execute: finish)
    }

    private func flyerTransform(card: CALayer, rest: CGRect, frame: ProfileExpansionFrame) -> CATransform3D {
        let s = frame.flyerScale
        let anchor = CGPoint(x: rest.minX + rest.width * card.anchorPoint.x, y: rest.minY + rest.height * card.anchorPoint.y)
        let restCenter = CGPoint(x: rest.midX, y: rest.midY)
        let tx = frame.flyerCenter.x - anchor.x - s * (restCenter.x - anchor.x)
        let ty = frame.flyerCenter.y - anchor.y - s * (restCenter.y - anchor.y)
        return CATransform3DConcat(
            CATransform3DConcat(card.transform, CATransform3DMakeScale(s, s, 1)),
            CATransform3DMakeTranslation(tx, ty, 0)
        )
    }

    private func removeKeyframes() {
        for layer in touchedLayers {
            for key in layer.animationKeys() ?? [] where key.hasPrefix(Self.keyPrefix) {
                layer.removeAnimation(forKey: key)
            }
        }
        touchedLayers.removeAll()
    }

    func end(atTop: Bool) {
        guard !isEnded else { return }
        isEnded = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if !atTop {
            topView.isHidden = true
        }
        removeKeyframes()
        topView.layer.mask = nil
        topView.transform = .identity
        if atTop, destination.photoImage == nil, photoCover.superlayer != nil {
            let cover = photoCover
            CATransaction.begin()
            CATransaction.setCompletionBlock { cover.removeFromSuperlayer() }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = 0.2
            cover.opacity = 0
            cover.add(fade, forKey: "fade")
            CATransaction.commit()
        } else {
            photoCover.removeFromSuperlayer()
        }
        destinationController?.returnProfileExpansionDestination()
        source.restore()
        overlayView.removeFromSuperview()
        underView.removeFromSuperview()
        CATransaction.commit()
    }
}

@MainActor
private final class ProfileExpansionOnce {
    private var action: (() -> Void)?

    init(_ action: @escaping () -> Void) {
        self.action = action
    }

    func fire() {
        let action = action
        self.action = nil
        action?()
    }
}

@MainActor
final class ProfileExpansionTransition: NSObject,
    UIViewControllerAnimatedTransitioning,
    UIViewControllerInteractiveTransitioning {
    enum Operation {
        case push
        case pop
    }

    private let operation: Operation
    private let isInteractive: Bool
    private var renderer: ProfileExpansionRenderer?
    private weak var profileView: UIView?
    private var transitionContext: UIViewControllerContextTransitioning?
    private var fallbackInteraction: ChatInteractivePopTransition?
    private var pose = ProfileExpansionCardPose.none
    private var anchor: CGPoint = .zero
    private var pendingEnd: (translation: CGPoint, velocity: CGPoint, isCancelled: Bool)?
    private var width: CGFloat = 1

    init(operation: Operation, interactiveFrom anchor: CGPoint? = nil) {
        self.operation = operation
        isInteractive = anchor != nil
        self.anchor = anchor ?? .zero
        super.init()
    }

    static func applies(top: UIViewController, bottom: UIViewController) -> Bool {
        guard !UIAccessibility.isReduceMotionEnabled,
              let destination = top as? ProfileExpansionDestination,
              destination.expandsFromChatHeader,
              bottom is ProfileExpansionSource
        else {
            return false
        }
        return true
    }

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        0.6
    }

    func animateTransition(using transitionContext: UIViewControllerContextTransitioning) {
        if isInteractive {
            startInteractiveTransition(transitionContext)
            end(translation: CGPoint(x: width, y: 0), velocity: .zero, isCancelled: false)
            return
        }
        guard let renderer = prepare(transitionContext) else {
            let fallback = TelegramLikeChatSlideAnimator(mode: operation == .push ? .present : .dismiss)
            fallback.animateTransition(using: transitionContext)
            return
        }
        let isOpening = operation == .push
        let spring: ProfileExpansionSpring = isOpening ? .open : .close
        let times = spring.samples(from: isOpening ? 0 : 1, to: isOpening ? 1 : 0)
        renderer.animate(ProfileExpansionTimeline(times: times, poses: [], isOpening: isOpening)) {
            renderer.end(atTop: isOpening)
            transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
        }
    }

    func animationEnded(_ transitionCompleted: Bool) {
        profileView?.isHidden = false
    }

    private func prepare(_ context: UIViewControllerContextTransitioning) -> ProfileExpansionRenderer? {
        self.transitionContext = context
        guard let fromVC = context.viewController(forKey: .from),
              let toVC = context.viewController(forKey: .to),
              let fromView = context.view(forKey: .from),
              let toView = context.view(forKey: .to)
        else {
            return nil
        }
        let container = context.containerView
        width = max(container.bounds.width, 1)
        toView.frame = context.finalFrame(for: toVC)

        let profile: UIViewController
        let chat: UIViewController
        let profileView: UIView
        switch operation {
        case .push:
            container.addSubview(toView)
            profile = toVC
            chat = fromVC
            profileView = toView
        case .pop:
            container.insertSubview(toView, belowSubview: fromView)
            profile = fromVC
            chat = toVC
            profileView = fromView
        }
        guard let destination = profile as? ProfileExpansionDestination,
              let source = chat as? ProfileExpansionSource
        else {
            return nil
        }
        self.profileView = profileView
        profileView.setNeedsLayout()
        profileView.layoutIfNeeded()
        chat.view.layoutIfNeeded()

        let renderer = ProfileExpansionRenderer(
            source: source,
            destination: destination,
            topView: profileView,
            container: container,
            isOpening: operation == .push
        )
        self.renderer = renderer
        return renderer
    }

    func startInteractiveTransition(_ transitionContext: UIViewControllerContextTransitioning) {
        guard self.transitionContext == nil else { return }
        if prepare(transitionContext) == nil {
            let fallback = ChatInteractivePopTransition()
            fallbackInteraction = fallback
            fallback.startInteractiveTransition(transitionContext)
        }
        if let pendingEnd {
            self.pendingEnd = nil
            end(translation: pendingEnd.translation, velocity: pendingEnd.velocity, isCancelled: pendingEnd.isCancelled)
        }
    }

    func update(translation: CGPoint) {
        if let fallbackInteraction {
            fallbackInteraction.update(translation.x / width)
            return
        }
        guard let renderer, let transitionContext else { return }
        let dx = translation.x >= 0 ? translation.x : 0.25 * translation.x
        pose = ProfileExpansionCardPose(dx: dx, dy: translation.y, anchor: anchor, weight: 1)
        renderer.update(time: 1, isOpening: false, pose: pose)
        transitionContext.updateInteractiveTransition(pose.fade(width: width))
    }

    func end(translation: CGPoint, velocity: CGPoint, isCancelled: Bool) {
        if let fallbackInteraction {
            let progress = max(0, min(1, translation.x / width))
            let shouldFinish = !isCancelled && (velocity.x > 1000 || progress > 0.2)
            fallbackInteraction.update(progress)
            fallbackInteraction.end(shouldFinish: shouldFinish, progressVelocity: velocity.x / width)
            return
        }
        guard let renderer, let transitionContext else {
            pendingEnd = (translation, velocity, isCancelled)
            return
        }
        update(translation: translation)
        let commits = !isCancelled && ProfileExpansionCardPose.commits(dx: translation.x, velocity: velocity.x, width: width)
        let released = pose
        if commits {
            transitionContext.finishInteractiveTransition()
            let times = ProfileExpansionSpring.close.samples(from: 1, to: 0)
            let poses = times.map { released.released(ProfileExpansionCardPose.releasedWeight(time: $0)) }
            renderer.animate(ProfileExpansionTimeline(times: times, poses: poses, isOpening: false)) {
                renderer.end(atTop: false)
                transitionContext.completeTransition(true)
            }
        } else {
            transitionContext.cancelInteractiveTransition()
            let weights = ProfileExpansionSpring.poseReturn.samples(from: 1, to: 0)
            let poses = weights.map { released.released($0) }
            let times = weights.map { _ in CGFloat(1) }
            renderer.animate(ProfileExpansionTimeline(times: times, poses: poses, isOpening: false)) {
                renderer.end(atTop: true)
                transitionContext.completeTransition(false)
            }
        }
    }
}
