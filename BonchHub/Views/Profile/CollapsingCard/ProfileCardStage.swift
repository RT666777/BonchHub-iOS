import Combine
import SwiftUI
import UIKit

@MainActor
final class ProfileCardStage: ObservableObject {
    private(set) var isCardMinimized = false

    var minimizedChanges: AnyPublisher<Bool, Never> {
        minimizedSubject.eraseToAnyPublisher()
    }
    private let minimizedSubject = PassthroughSubject<Bool, Never>()

    let header: ProfileCardHeader

    var isCardCollapsed: Bool { header.isCardCollapsed }

    private var card = AnyView(EmptyView())
    private let finishMask = UniversityCardFinishMask()
    private var mounts: [ObjectIdentifier: Mount] = [:]
    private let clock = ApplyClock()
    private var needsApply = false

    private weak var scrollView: UIScrollView?
    private var offsetObservation: NSKeyValueObservation?
    private var insetObservation: NSKeyValueObservation?
    private var contentSizeObservation: NSKeyValueObservation?
    private var motionObserver: (any NSObjectProtocol)?

    private var slots: [ObjectIdentifier: Slot] = [:]

    private var floating: Floating?
    private var liftedMount: Mount?
    private weak var liftHolder: UIView?
    private weak var parentController: UIViewController?

    let scrollEdge = ProfileCardScrollEdge()

    private var snapAnchor: CGFloat?
    private var snapDrive: ProfileCardCollapse.SnapDrive?

    private var transition = ProfileCardCollapse.Transition()

    private var displayLink: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    private var settledFrames = 0

    init(header: ProfileCardHeader? = nil) {
        self.header = header ?? ProfileCardHeader()
        clock.onLayout = { [weak self] in self?.applyIfNeeded() }
        finishMask.traits = { [weak self] in self?.parentController?.traitCollection }
        finishMask.onChange = { [weak self] in self?.applyFinishMask() }
        motionObserver = NotificationCenter.default.addObserver(
            forName: UIAccessibility.reduceMotionStatusDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.apply() }
        }
    }

    private static func resize(_ view: UIView, to size: CGSize) {
        guard view.bounds.size != size else { return }
        view.bounds.size = size
        view.layer.shadowPath = UIBezierPath(
            roundedRect: CGRect(origin: .zero, size: size),
            cornerRadius: 18
        ).cgPath
    }

    fileprivate static func prepareCardLayer(_ layer: CALayer) {
        layer.anchorPoint = CGPoint(x: 0.5, y: 0)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOffset = CGSize(width: 0, height: 12)
        layer.shadowRadius = 22
        layer.shadowOpacity = 0
    }

    deinit {
        displayLink?.invalidate()
        if let motionObserver {
            NotificationCenter.default.removeObserver(motionObserver)
        }
    }

    func setCard(_ card: AnyView, stickerPasses: UniversityCardStickerPasses = .noStickers) {
        self.card = card
        for mount in mounts.values {
            mount.host.rootView = card
        }
        liftedMount?.host.rootView = card
        finishMask.update(card: card, stickerPasses: stickerPasses)
    }

    private var finishSeed: Float = 0

    func setFinishIdentity(_ identity: String?) {
        let seed = ProfileCardFinishUniforms.seed(for: identity)
        guard seed != finishSeed else { return }
        finishSeed = seed
        for mount in Array(mounts.values) + [liftedMount].compactMap({ $0 }) {
            mount.tilt.setFinishSeed(seed)
        }
    }

    private func applyFinishMask() {
        for mount in Array(mounts.values) + [liftedMount].compactMap({ $0 }) {
            mount.tilt.setMask(finishMask.textures, size: finishMask.size)
        }
    }

    private func prepareFinish(of mount: Mount) {
        mount.tilt.setMask(finishMask.textures, size: finishMask.size)
        mount.tilt.setFinishSeed(finishSeed)
        mount.tilt.onTraitsChange = { [weak self] in self?.finishMask.traitsDidChange() }
    }

    func attach(to scrollView: UIScrollView, parent: UIViewController?) {
        slots[ObjectIdentifier(scrollView)] = slots[ObjectIdentifier(scrollView)] ?? Slot(scrollView: scrollView)
        slots = slots.filter { $0.value.scrollView != nil }
        let mount = mount(on: scrollView)

        if self.scrollView == nil {
            activate(scrollView)
        }

        if let parent {
            parentController = parent
            mount.adopt(by: parent)
            liftedMount?.adopt(by: parent)
        }
    }

    func liftCard(into holder: UIView) {
        guard liftedMount == nil || liftHolder !== holder else { return }
        liftedMount?.remove()
        let mount = Mount(in: holder, scrollView: nil, card: card)
        prepareFinish(of: mount)
        mount.view.isUserInteractionEnabled = false
        mount.view.accessibilityElementsHidden = true
        if let parentController { mount.adopt(by: parentController) }
        if let scrollView { Self.resize(mount.view, to: cardRect(of: scrollView).size) }
        liftedMount = mount
        liftHolder = holder
        setNeedsApply()
    }

    private func mount(on scrollView: UIScrollView) -> Mount {
        for (key, mount) in mounts where mount.scrollView == nil {
            mount.remove()
            mounts[key] = nil
        }
        let key = ObjectIdentifier(scrollView)
        if let mount = mounts[key] { return mount }
        let mount = Mount(in: scrollView, scrollView: scrollView, card: card)
        prepareFinish(of: mount)
        mounts[key] = mount
        return mount
    }

    private var activeMount: Mount? {
        scrollView.flatMap { mounts[ObjectIdentifier($0)] }
    }

    func activate(_ scrollView: UIScrollView) {
        _ = mount(on: scrollView)
        if self.scrollView !== scrollView {
            endSnap()
            activeMount?.view.isHidden = true
            self.scrollView?.panGestureRecognizer.removeTarget(self, action: #selector(handlePan))
            self.scrollView = scrollView
            observe(scrollView)
            scrollView.panGestureRecognizer.addTarget(self, action: #selector(handlePan))
        }
        apply()
    }

    func float(from: UIScrollView, to: UIScrollView, progress: CGFloat) {
        if floating == nil { endSnap() }
        floating = Floating(from: from, to: to, progress: progress)
        apply()
    }

    func dock() {
        guard floating != nil else { return }
        floating = nil
        apply()
    }

    var minimizedRestScrolled: CGFloat? {
        guard let scrollView, scrollView.window != nil, cardRect(of: scrollView).height > 0 else { return nil }
        let metrics = currentMetrics(offsetY: scrollView.contentOffset.y, in: scrollView)
        return ProfileCardCollapse.Stops(metrics: metrics).holdUntil
    }

    func scrollViewDidReturnToWindow() {
        setNeedsApply()
    }

    func updateCardRect(_ rect: CGRect, in scrollView: UIScrollView) {
        guard rect.width > 0, rect.height > 0 else { return }
        let key = ObjectIdentifier(scrollView)
        guard slots[key]?.cardRect != rect else { return }
        slots[key] = Slot(scrollView: scrollView, cardRect: rect, contentBelowTop: nil)
        if let mount = mounts[key] { Self.resize(mount.view, to: rect.size) }
        finishMask.update(size: rect.size)
        if scrollView === self.scrollView, let liftedMount { Self.resize(liftedMount.view, to: rect.size) }
        setNeedsApply()
    }

    private func cardRect(of scrollView: UIScrollView) -> CGRect {
        slots[ObjectIdentifier(scrollView)]?.cardRect ?? .zero
    }

    private func observe(_ scrollView: UIScrollView) {
        offsetObservation = scrollView.observe(\.contentOffset, options: [.initial, .new]) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.setNeedsApply() }
        }
        insetObservation = scrollView.observe(\.adjustedContentInset) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.setNeedsApply() }
        }
        contentSizeObservation = scrollView.observe(\.contentSize) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.setNeedsApply() }
        }
    }

    private func setNeedsApply() {
        needsApply = true
        guard let scrollView, scrollView.window != nil else { return applyIfNeeded() }
        if clock.superview !== scrollView {
            scrollView.insertSubview(clock, at: 0)
        }
        clock.setNeedsLayout()
    }

    private func applyIfNeeded() {
        guard needsApply else { return }
        apply()
    }

    private func apply() {
        needsApply = false
        guard let scrollView, scrollView.window != nil, cardRect(of: scrollView).height > 0 else { return }
        apply(offsetY: scrollView.contentOffset.y, in: scrollView, deltaTime: 0)
    }

    @discardableResult
    private func apply(offsetY: CGFloat, in scrollView: UIScrollView, deltaTime: TimeInterval) -> Bool {
        let geometry = geometry(offsetY: offsetY, in: scrollView)
        let metrics = geometry.metrics
        let scrolled = geometry.scrolled
        let cardRect = geometry.cardRect
        let forced: Bool? = snapAnchor.flatMap {
            $0 >= ProfileCardCollapse.Stops(metrics: metrics).holdUntil ? true : nil
        }
        let isMoving = transition.update(
            scrolled: scrolled,
            metrics: metrics,
            deltaTime: deltaTime,
            forced: forced
        )

        let placement = ProfileCardCollapse.placement(
            scrolled: scrolled,
            progress: transition.progress,
            metrics: metrics
        )

        if isCardMinimized != transition.isMinimized {
            isCardMinimized = transition.isMinimized
            minimizedSubject.send(isCardMinimized)
        }

        let isGone = ProfileCardCollapse.isHeaderGone(
            wasGone: isCardCollapsed,
            alpha: transition.isCollapsed ? placement.alpha : 1
        )
        header.update(isCardCollapsed: isGone)
        scrollEdge.update(isVisible: transition.isMinimized || isGone)
        if isMoving || animatingOffset(of: scrollView) != nil { startTicking() }

        let listMount = mounts[ObjectIdentifier(scrollView)]
        let lifted = liftedMount.flatMap { mount in
            floating != nil || scrollEdge.isVisible ? mount : nil
        }
        guard let view = (lifted ?? listMount)?.view else { return isMoving }
        if lifted != nil {
            listMount?.view.isHidden = true
        } else {
            liftedMount?.view.isHidden = true
        }
        let visibleTop = lifted != nil ? liftedTop(geometry) : geometry.visibleTop
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        Self.resize(view, to: cardRect.size)

        view.isHidden = placement.isHidden
        if !placement.isHidden {
            view.center = CGPoint(x: cardRect.midX, y: placement.top + visibleTop)
            view.transform = CGAffineTransform(scaleX: placement.scale, y: placement.scale)
            view.alpha = placement.alpha
            view.layer.shadowOpacity = Float(0.16 * placement.elevation)
            (lifted ?? listMount)?.tilt.setStrength(1 - transition.progress)
            if !isMoving, lifted == nil { keepInFront(of: scrollView) }
        }

        CATransaction.commit()
        return isMoving
    }

    private struct Geometry {
        var scrolled: CGFloat
        var metrics: ProfileCardCollapse.Metrics
        var cardRect: CGRect
        var visibleTop: CGFloat
        var list: UIScrollView
    }

    private func liftedTop(_ geometry: Geometry) -> CGFloat {
        guard let liftHolder else { return geometry.visibleTop }
        let list = geometry.list
        return list.convert(CGPoint(x: 0, y: list.bounds.minY), to: liftHolder).y
    }

    private func geometry(offsetY: CGFloat, in scrollView: UIScrollView) -> Geometry {
        guard let floating, let from = floating.from, let to = floating.to else {
            return Geometry(
                scrolled: offsetY + scrollView.adjustedContentInset.top,
                metrics: currentMetrics(offsetY: offsetY, in: scrollView),
                cardRect: cardRect(of: scrollView),
                visibleTop: offsetY,
                list: scrollView
            )
        }
        let near = floating.progress < 0.5 ? from : to
        let fromScrolled = from.contentOffset.y + from.adjustedContentInset.top
        let toScrolled = to.contentOffset.y + to.adjustedContentInset.top
        return Geometry(
            scrolled: fromScrolled + (toScrolled - fromScrolled) * floating.progress,
            metrics: currentMetrics(offsetY: near.contentOffset.y, in: near),
            cardRect: cardRect(of: near),
            visibleTop: near.bounds.minY,
            list: near
        )
    }

    private func keepInFront(of scrollView: UIScrollView) {
        guard let cardView = mounts[ObjectIdentifier(scrollView)]?.view,
              scrollView.subviews.last !== cardView
        else { return }
        scrollView.bringSubviewToFront(cardView)
    }

    private func islandLine(in scrollView: UIScrollView, offsetY: CGFloat) -> CGFloat {
        guard let window = scrollView.window else { return scrollView.safeAreaInsets.top }
        let inContent = scrollView.convert(CGPoint(x: 0, y: window.safeAreaInsets.top), from: nil)
        return inContent.y - offsetY
    }

    @objc private func handlePan(_ pan: UIPanGestureRecognizer) {
        if pan.state == .began { endSnap() }
        applyIfNeeded()
        guard pan.state == .ended, let scrollView, floating == nil,
              cardRect(of: scrollView).height > 0
        else { return }
        guard !scrollView.isZooming, !scrollView.isZoomBouncing else { return }

        let scrolled = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
        let metrics = currentMetrics(offsetY: scrollView.contentOffset.y, in: scrollView)
        let velocity = -pan.velocity(in: scrollView.superview ?? scrollView).y
        let projected = ProfileCardCollapse.projectedStop(
            from: scrolled,
            velocity: velocity,
            decelerationRate: scrollView.decelerationRate.rawValue
        )
        guard let target = ProfileCardCollapse.snapTarget(
            current: scrolled,
            projected: projected,
            velocity: velocity,
            isCollapsed: transition.isCollapsed,
            metrics: metrics
        ) else { return }

        guard target <= metrics.maxScrolled + 0.5 else { return }
        guard abs(target - scrolled) > 0.5 else { return }

        snapAnchor = target
        snapDrive = ProfileCardCollapse.SnapDrive(
            offset: scrollView.contentOffset.y,
            velocity: velocity,
            edge: target <= 0,
            reach: ProfileCardCollapse.Stops(metrics: metrics).holdUntil,
            decelerationRate: scrollView.decelerationRate.rawValue
        )
        startTicking()
    }

    private func stepSnap(in scrollView: UIScrollView, deltaTime: TimeInterval) -> Bool {
        guard let anchor = snapAnchor, var drive = snapDrive else { return false }
        guard !scrollView.isTracking else {
            endSnap()
            return false
        }

        let target = anchor - scrollView.adjustedContentInset.top
        let step = drive.step(
            offset: scrollView.contentOffset.y,
            target: target,
            deltaTime: deltaTime
        )
        snapDrive = drive

        switch step {
        case .wait:
            return true
        case let .take(offset):
            scrollView.setContentOffset(
                CGPoint(x: scrollView.contentOffset.x, y: offset),
                animated: false
            )
            return true
        case let .drive(value):
            scrollView.contentOffset.y = value
            return true
        case let .finish(value):
            scrollView.contentOffset.y = value
            endSnap()
            return false
        case .yield:
            endSnap()
            return false
        }
    }

    private func endSnap() {
        snapAnchor = nil
        snapDrive = nil
    }

    private func measureContentBelowIfNeeded(in scrollView: UIScrollView) {
        let key = ObjectIdentifier(scrollView)
        guard var slot = slots[key], slot.contentBelowTop == nil, slot.cardRect.height > 0 else { return }
        let cardBottom = slot.cardRect.maxY
        let cardView = mounts[key]?.view
        let below = scrollView.subviews.lazy
            .filter { $0 !== cardView }
            .filter { $0 is UICollectionReusableView || $0 is UITableViewCell }
            .map(\.frame)
            .filter { $0.height > 1 && $0.minY > cardBottom + 1 }
            .map(\.minY)
            .min()
        guard let below else { return }
        slot.contentBelowTop = below
        slots[key] = slot
    }

    private func currentMetrics(offsetY: CGFloat, in scrollView: UIScrollView) -> ProfileCardCollapse.Metrics {
        measureContentBelowIfNeeded(in: scrollView)
        let slot = slots[ObjectIdentifier(scrollView)]
        let cardRect = slot?.cardRect ?? .zero
        let contentBelowTop = slot?.contentBelowTop
        return ProfileCardCollapse.Metrics(
            cardHeight: cardRect.height,
            cardWidth: cardRect.width,
            restingTop: cardRect.minY + scrollView.adjustedContentInset.top,
            barLine: scrollView.adjustedContentInset.top,
            islandLine: islandLine(in: scrollView, offsetY: offsetY),
            contentBelowTop: contentBelowTop.map { $0 + scrollView.adjustedContentInset.top },
            maxScrolled: maxScrolled(of: scrollView),
            reduceMotion: UIAccessibility.isReduceMotionEnabled
        )
    }

    private func maxScrolled(of scrollView: UIScrollView) -> CGFloat? {
        guard scrollView.contentSize.height > 0, scrollView.bounds.height > 0 else { return nil }
        let insets = scrollView.adjustedContentInset
        return max(0, scrollView.contentSize.height + insets.top + insets.bottom - scrollView.bounds.height)
    }

    private func startTicking() {
        guard displayLink == nil else { return }
        settledFrames = 0
        lastTick = 0
        let link = CADisplayLink(target: self, selector: #selector(tick))
        let maximum = Float(scrollView?.window?.screen.maximumFramesPerSecond ?? 60)
        link.preferredFrameRateRange = CAFrameRateRange(
            minimum: max(30, maximum / 2),
            maximum: maximum,
            preferred: maximum
        )
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func animatingOffset(of scrollView: UIScrollView) -> CGFloat? {
        guard snapAnchor == nil, floating == nil else { return nil }
        guard scrollView.layer.animationKeys()?.isEmpty == false else { return nil }
        guard let presented = scrollView.layer.presentation()?.bounds.origin.y else { return nil }
        return abs(presented - scrollView.contentOffset.y) > 0.5 ? presented : nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let scrollView, scrollView.window != nil else { return stopTicking() }

        let now = link.targetTimestamp
        let delta = lastTick > 0 ? max(0, now - lastTick) : now - link.timestamp
        lastTick = now

        let isSnapping = stepSnap(in: scrollView, deltaTime: delta)

        let animating = animatingOffset(of: scrollView)
        let isSpringMoving = apply(
            offsetY: animating ?? scrollView.contentOffset.y,
            in: scrollView,
            deltaTime: delta
        )

        if animating != nil || isSpringMoving || isSnapping {
            settledFrames = 0
            return
        }
        settledFrames += 1
        if settledFrames >= 2 { stopTicking() }
    }

    private func stopTicking() {
        displayLink?.invalidate()
        displayLink = nil
    }
}

private extension ProfileCardStage {
    final class ApplyClock: UIView {
        var onLayout: () -> Void = {}

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            onLayout()
        }
    }

    @MainActor
    final class Mount {
        weak var scrollView: UIScrollView?
        let view = ProfileCardMountView()
        let host = UIHostingController<AnyView>(rootView: AnyView(EmptyView()))
        let tilt: ProfileCardTiltController

        init(in superview: UIView, scrollView: UIScrollView?, card: AnyView) {
            self.scrollView = scrollView
            host.rootView = card
            host.view.backgroundColor = .clear
            host.safeAreaRegions = []
            host.view.insetsLayoutMarginsFromSafeArea = false
            tilt = ProfileCardTiltController(mountView: view, content: host.view, interactive: scrollView != nil)
            view.tilt = tilt
            ProfileCardStage.prepareCardLayer(view.layer)
            view.isHidden = true
            superview.addSubview(view)
        }

        func adopt(by parent: UIViewController) {
            guard host.parent !== parent else { return }
            host.willMove(toParent: parent)
            parent.addChild(host)
            host.didMove(toParent: parent)
        }

        func remove() {
            host.willMove(toParent: nil)
            view.removeFromSuperview()
            host.removeFromParent()
        }
    }

    struct Slot {
        weak var scrollView: UIScrollView?
        var cardRect: CGRect = .zero
        var contentBelowTop: CGFloat?
    }

    struct Floating {
        weak var from: UIScrollView?
        weak var to: UIScrollView?
        var progress: CGFloat
    }
}

final class ProfileCardMountView: UIView {
    fileprivate weak var tilt: ProfileCardTiltController?

    override func layoutSubviews() {
        super.layoutSubviews()
        tilt?.boundsDidChange()
    }

    override var isHidden: Bool {
        didSet {
            if isHidden != oldValue { tilt?.visibilityDidChange() }
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        tilt?.visibilityDidChange()
    }
}

@MainActor
final class ProfileCardHeader: ObservableObject {
    @Published private(set) var isCardCollapsed = false

    private let animation: Animation?

    init(animation: Animation? = nil) {
        self.animation = animation
    }

    fileprivate func update(isCardCollapsed newValue: Bool) {
        guard isCardCollapsed != newValue else { return }
        if let animation {
            withAnimation(animation) { isCardCollapsed = newValue }
        } else {
            isCardCollapsed = newValue
        }
    }
}

@MainActor
final class ProfileCardScrollEdge: ObservableObject {
    @Published private(set) var isVisible = false

    fileprivate func update(isVisible newValue: Bool) {
        guard isVisible != newValue else { return }
        isVisible = newValue
    }
}

struct ProfileCardBarBackground: ViewModifier {
    @ObservedObject var header: ProfileCardHeader

    func body(content: Content) -> some View {
        content.toolbarBackground(header.isCardCollapsed ? .visible : .hidden, for: .navigationBar)
    }
}

struct ProfileCardBarTitle: View {
    let title: String
    @ObservedObject var header: ProfileCardHeader
    var animation: Animation = .snappy

    var body: some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(.primary)
            .opacity(header.isCardCollapsed ? 1 : 0)
            .animation(animation, value: header.isCardCollapsed)
    }
}
