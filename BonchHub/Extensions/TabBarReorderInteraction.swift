import UIKit

@MainActor
final class TabBarReorderInteraction: NSObject, UIGestureRecognizerDelegate {
    var onMove: (_ from: Int, _ to: Int) -> Void = { _, _ in }

    private weak var controller: UITabBarController?
    private weak var tabBar: UITabBar?
    private var session: Session?
    private var displayLink: CADisplayLink?
    private var layoutObserver: CFRunLoopObserver?
    private var lastFrameTime: CFTimeInterval = 0

    private lazy var press: UILongPressGestureRecognizer = {
        let press = UILongPressGestureRecognizer(target: self, action: #selector(handlePress(_:)))
        press.minimumPressDuration = 0.4
        press.delegate = self
        return press
    }()

    private let selection = UISelectionFeedbackGenerator()

    private static let liftedScale: CGFloat = 1.12
    private static let settleDuration: TimeInterval = 0.3
    private static let floatingBarReleaseDuration: TimeInterval = 0.7
    private static let lensLoweringTimeout: TimeInterval = 1

    func attach(to controller: UITabBarController) {
        self.controller = controller
        let tabBar = controller.tabBar
        if self.tabBar !== tabBar {
            finish()
            self.tabBar?.removeGestureRecognizer(press)
            self.tabBar = tabBar
            tabBar.addGestureRecognizer(press)
        }
        refreshAccessibilityActions()
    }

    @objc private func handlePress(_ press: UILongPressGestureRecognizer) {
        switch press.state {
        case .began:
            lift(at: press)
        case .changed:
            guard let session, !session.isReleased, let space = session.space else { return }
            let x = press.location(in: space).x
            session.track(fingerX: x, at: CACurrentMediaTime())
            let target = session.slots.target(from: session.from, offset: session.fingerOffset)
            if target != session.target {
                session.target = target
                selection.selectionChanged()
                selection.prepare()
            }
        case .ended, .cancelled, .failed:
            release()
        default:
            break
        }
    }

    private func lift(at press: UILongPressGestureRecognizer) {
        finish()
        guard let tabBar, let session = Session(tabBar: tabBar) else { return }
        guard let space = session.space else { return }

        let x = press.location(in: space).x
        guard let from = session.slots.centers.indices.min(by: {
            abs(session.slots.centers[$0] - x) < abs(session.slots.centers[$1] - x)
        }) else { return }
        session.begin(from: from, fingerX: x, at: CACurrentMediaTime())
        session.installLayoutProbes()
        self.session = session

        cancelSystemGestures(on: tabBar)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        selection.prepare()

        UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0) {
            for view in session.columns[from].views {
                view.view.transform = CGAffineTransform(scaleX: Self.liftedScale, y: Self.liftedScale)
            }
        }
        startDisplayLink()
    }

    private func release() {
        guard let session, !session.isReleased else { return }
        session.isReleased = true
        session.releaseTime = CACurrentMediaTime()
        session.lowerLens()
        session.target = session.slots.target(from: session.from, offset: session.fingerOffset)
        if session.target != session.from {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        UIView.animate(withDuration: Self.settleDuration, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0) {
            for view in session.columns[session.from].views {
                view.view.transform = .identity
            }
        }
    }

    private func cancelSystemGestures(on tabBar: UITabBar) {
        for recognizer in tabBar.gestureRecognizers ?? [] where recognizer !== press && recognizer.isEnabled {
            guard recognizer.state == .began || recognizer.state == .changed || recognizer.state == .possible else { continue }
            recognizer.isEnabled = false
            recognizer.isEnabled = true
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if let session, session.isReleased {
            commit(session)
        }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    private func startDisplayLink() {
        guard displayLink == nil else { return }
        lastFrameTime = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link

        let observer = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 1_999_000
        ) { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.session?.armLayoutProbes()
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        layoutObserver = observer
    }

    @objc private func step(_ link: CADisplayLink) {
        guard let session, tabBar != nil else {
            finish()
            return
        }
        let now = CACurrentMediaTime()
        let dt = min(max(now - lastFrameTime, 0), 1.0 / 30)
        lastFrameTime = now

        session.advance(by: dt)
        session.apply()
        guard session.isReleased, session.isSettled else { return }
        let elapsed = now - session.releaseTime
        if elapsed >= (session.hasLens ? Self.floatingBarReleaseDuration : Self.settleDuration),
           session.isLensLowered || elapsed >= Self.lensLoweringTimeout {
            commit(session)
        }
    }

    private func commit(_ session: Session) {
        session.snapToTargets()
        session.apply()
        session.removeLayoutProbes()
        if session.target != session.from {
            onMove(session.from, session.target)
        }
        UIView.animate(
            withDuration: Self.settleDuration,
            delay: 0,
            usingSpringWithDamping: 1,
            initialSpringVelocity: 0,
            options: [.allowUserInteraction]
        ) { [self] in
            if session.target != session.from, let controller, let viewControllers = controller.viewControllers {
                controller.setViewControllers(
                    viewControllers.moved(from: session.from, to: session.target),
                    animated: false
                )
            }
            tabBar?.setNeedsLayout()
            tabBar?.layoutIfNeeded()
        }
        finish()
    }

    private func finish() {
        displayLink?.invalidate()
        displayLink = nil
        if let layoutObserver {
            CFRunLoopObserverInvalidate(layoutObserver)
            self.layoutObserver = nil
        }
        guard let session else { return }
        self.session = nil
        session.reset()
        tabBar?.setNeedsLayout()
        tabBar?.layoutIfNeeded()
        refreshAccessibilityActions()
    }

    private func refreshAccessibilityActions() {
        guard session == nil, let tabBar, let groups = Session.buttonGroups(in: tabBar) else { return }
        for group in groups {
            for (index, button) in group.enumerated() {
                var actions: [UIAccessibilityCustomAction] = []
                if index > 0 {
                    actions.append(UIAccessibilityCustomAction(name: "Переместить влево") { [weak self] _ in
                        self?.onMove(index, index - 1)
                        return true
                    })
                }
                if index < group.count - 1 {
                    actions.append(UIAccessibilityCustomAction(name: "Переместить вправо") { [weak self] _ in
                        self?.onMove(index, index + 1)
                        return true
                    })
                }
                button.accessibilityCustomActions = actions
            }
        }
    }
}

@MainActor
private final class AfterLayoutProbe: UIView {
    private let onLayout: () -> Void

    init(onLayout: @escaping () -> Void) {
        self.onLayout = onLayout
        super.init(frame: .zero)
        alpha = 0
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
private final class Session {
    struct Placed {
        let view: UIView
        let base: CGPoint
    }

    struct Column {
        var views: [Placed]
        var x: CGFloat = 0
        var velocity: CGFloat = 0
    }

    var columns: [Column]
    let slots: TabSlots
    private(set) weak var space: UIView?
    private let lens: (placed: Placed, column: Int)?
    private var probes: [AfterLayoutProbe] = []

    private(set) var from = 0
    var target = 0
    private(set) var fingerOffset: CGFloat = 0
    var isReleased = false
    var releaseTime: CFTimeInterval = 0
    private(set) var isLensLowered = false
    var hasLens: Bool { lens != nil }

    private var fingerStartX: CGFloat = 0
    private var fingerVelocity: CGFloat = 0
    private var lastFinger: (x: CGFloat, time: CFTimeInterval) = (0, 0)

    init?(tabBar: UITabBar) {
        guard let groups = Self.buttonGroups(in: tabBar), let first = groups.first else { return nil }
        let count = first.count
        columns = (0..<count).map { index in
            Column(views: groups.map { Placed(view: $0[index], base: $0[index].center) })
        }
        slots = TabSlots(centers: first.map(\.center.x))
        space = first.first?.superview

        if let lensView = Self.findLens(in: tabBar),
           let selected = tabBar.selectedItem.flatMap({ tabBar.items?.firstIndex(of: $0) }),
           first.indices.contains(selected),
           let lensSuperview = lensView.superview,
           let buttonSuperview = first[selected].superview {
            let home = buttonSuperview.convert(first[selected].center, to: lensSuperview)
            lens = (Placed(view: lensView, base: home), selected)
        } else {
            lens = nil
        }
    }

    func begin(from: Int, fingerX: CGFloat, at time: CFTimeInterval) {
        self.from = from
        target = from
        fingerStartX = fingerX
        lastFinger = (fingerX, time)
    }

    func track(fingerX: CGFloat, at time: CFTimeInterval) {
        let dt = time - lastFinger.time
        if dt > 0 {
            let instant = (fingerX - lastFinger.x) / CGFloat(dt)
            fingerVelocity = fingerVelocity * 0.4 + instant * 0.6
        }
        lastFinger = (fingerX, time)
        fingerOffset = fingerX - fingerStartX
    }

    private func targetOffset(of column: Int) -> CGFloat {
        let order = Array(slots.centers.indices).moved(from: from, to: target)
        guard let slot = order.firstIndex(of: column) else { return 0 }
        return slots.centers[slot] - slots.centers[column]
    }

    func advance(by dt: CFTimeInterval) {
        let omega: CGFloat = 2 * .pi / 0.32
        let substep: CGFloat = 1.0 / 240
        for index in columns.indices {
            if index == from && !isReleased {
                let position = slots.clamped(slots.centers[from] + fingerOffset)
                columns[index].x = position - slots.centers[from]
                columns[index].velocity = fingerVelocity
                continue
            }
            let goal = targetOffset(of: index)
            var remaining = CGFloat(dt)
            var x = columns[index].x
            var velocity = columns[index].velocity
            while remaining > 0 {
                let h = min(substep, remaining)
                let acceleration = -omega * omega * (x - goal) - 2 * omega * velocity
                velocity += acceleration * h
                x += velocity * h
                remaining -= h
            }
            columns[index].x = x
            columns[index].velocity = velocity
        }
    }

    var isSettled: Bool {
        columns.indices.allSatisfy { index in
            abs(columns[index].x - targetOffset(of: index)) < 0.3 && abs(columns[index].velocity) < 8
        }
    }

    func snapToTargets() {
        for index in columns.indices {
            columns[index].x = targetOffset(of: index)
            columns[index].velocity = 0
        }
    }

    func apply() {
        for column in columns {
            for placed in column.views {
                placed.view.center = CGPoint(x: placed.base.x + column.x, y: placed.base.y)
            }
        }
        if let lens {
            let x = columns[lens.column].x
            lens.placed.view.center = CGPoint(x: lens.placed.base.x + x, y: lens.placed.base.y)
        }
    }

    func lowerLens() {
        typealias SetLifted = @convention(c) (
            AnyObject, Selector, Bool, Bool,
            (@convention(block) () -> Void)?, (@convention(block) () -> Void)?
        ) -> Void

        let selector = NSSelectorFromString("setLifted:animated:alongsideAnimations:completion:")
        guard let lensView = lens?.placed.view,
              lensView.responds(to: NSSelectorFromString("lifted")),
              lensView.value(forKey: "lifted") as? Bool == true,
              let method = class_getInstanceMethod(type(of: lensView), selector),
              let encoding = method_getTypeEncoding(method),
              String(cString: encoding).filter({ !$0.isNumber }) == "v@:BB@?@?"
        else {
            isLensLowered = true
            return
        }
        let setLifted = unsafeBitCast(method_getImplementation(method), to: SetLifted.self)
        setLifted(lensView, selector, false, true, nil) { [weak self] in
            MainActor.assumeIsolated {
                self?.isLensLowered = true
            }
        }
    }

    func installLayoutProbes() {
        var parents = columns.flatMap { $0.views.compactMap(\.view.superview) }
        if let lensParent = lens?.placed.view.superview {
            parents.append(lensParent)
        }
        var seen = Set<ObjectIdentifier>()
        for parent in parents where seen.insert(ObjectIdentifier(parent)).inserted {
            let probe = AfterLayoutProbe { [weak self] in self?.apply() }
            parent.addSubview(probe)
            probes.append(probe)
        }
    }

    func armLayoutProbes() {
        for probe in probes {
            probe.setNeedsLayout()
        }
    }

    func removeLayoutProbes() {
        for probe in probes {
            probe.removeFromSuperview()
        }
        probes = []
    }

    func reset() {
        removeLayoutProbes()
        for column in columns {
            for placed in column.views {
                placed.view.transform = .identity
            }
        }
    }

    static func buttonGroups(in tabBar: UITabBar) -> [[UIView]]? {
        let count = tabBar.items?.count ?? 0
        guard count > 1 else { return nil }
        var groups: [[UIView]] = []
        var keys: [ObjectIdentifier] = []

        func visit(_ view: UIView) {
            for subview in view.subviews {
                if subview is UIControl, isTabButton(subview), let parent = subview.superview {
                    let key = ObjectIdentifier(parent)
                    if let index = keys.firstIndex(of: key) {
                        groups[index].append(subview)
                    } else {
                        keys.append(key)
                        groups.append([subview])
                    }
                } else {
                    visit(subview)
                }
            }
        }
        visit(tabBar)

        let matching = groups
            .map { $0.filter { !$0.isHidden }.sorted { $0.frame.midX < $1.frame.midX } }
            .filter { $0.count == count }
        return matching.isEmpty ? nil : matching
    }

    private static func isTabButton(_ view: UIView) -> Bool {
        let name = NSStringFromClass(type(of: view))
        return name.contains("TabButton") || name.contains("TabBarButton")
    }

    private static func findLens(in view: UIView) -> UIView? {
        for subview in view.subviews {
            if NSStringFromClass(type(of: subview)) == "_UILiquidLensView" { return subview }
            if let lens = findLens(in: subview) { return lens }
        }
        return nil
    }
}
