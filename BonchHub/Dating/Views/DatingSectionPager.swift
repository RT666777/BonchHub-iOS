import SwiftUI
import UIKit

@MainActor
@Observable
final class DatingPagerModel<Page: Hashable> {
    let pages: [Page]
    private(set) var heading: Page
    private(set) var resting: Page
    fileprivate(set) var position: CGFloat = 0
    @ObservationIgnored fileprivate weak var track: DatingPagerPanView?

    @ObservationIgnored fileprivate var presented: CGFloat = 0
    @ObservationIgnored private var dragOrigin: CGFloat?
    @ObservationIgnored private var settle = 0

    init(pages: [Page], initial: Page? = nil) {
        precondition(!pages.isEmpty)
        self.pages = pages
        let start = initial.flatMap { pages.firstIndex(of: $0) } ?? 0
        heading = pages[start]
        resting = pages[start]
        position = CGFloat(start)
        presented = CGFloat(start)
    }

    func select(_ page: Page) {
        guard let target = pages.firstIndex(of: page), page != heading || dragOrigin != nil else { return }
        dragOrigin = nil
        move(to: target, velocity: 0)
    }

    fileprivate func canBegin(isForward: Bool) -> Bool {
        isForward || presented > 0.01
    }

    fileprivate func drag(by translation: CGFloat) {
        let layerTrack = layerTrack
        let origin: CGFloat
        if let dragOrigin {
            origin = dragOrigin
        } else {
            settle += 1
            if let layerTrack { presented = position + layerTrack.haltShift() }
            origin = presented
            dragOrigin = origin
        }
        let last = CGFloat(pages.count - 1)
        var target = origin - translation
        if target < 0 {
            target = -Self.rubberBand(-target)
        } else if target > last {
            target = last + Self.rubberBand(target - last)
        }
        presented = target
        if let layerTrack {
            layerTrack.setShift(target - position)
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { position = target }
        }
        let nearest = pages[index(nearest: target)]
        if heading != nearest { heading = nearest }
    }

    fileprivate func endDrag(velocity: CGFloat) {
        guard let origin = dragOrigin else { return }
        dragOrigin = nil
        let projected = presented - velocity * 0.2
        let from = index(nearest: origin)
        var target = from
        if projected > CGFloat(from) + 0.5 { target += 1 } else if projected < CGFloat(from) - 0.5 { target -= 1 }
        move(to: min(max(target, 0), pages.count - 1), velocity: -velocity)
    }

    private func move(to target: Int, velocity: CGFloat) {
        settle += 1
        let token = settle
        let layerTrack = layerTrack
        if let layerTrack { presented = position + layerTrack.haltShift() }
        let remaining = CGFloat(target) - presented
        let relativeVelocity = abs(remaining) > 0.001 ? Double(velocity / remaining) : 0
        if heading != pages[target] { heading = pages[target] }

        guard let layerTrack else {
            let animation = Animation.interpolatingSpring(
                duration: Self.settleDuration, bounce: 0, initialVelocity: relativeVelocity
            )
            withAnimation(animation, completionCriteria: .logicallyComplete) {
                position = CGFloat(target)
            } completion: { [weak self] in
                guard let self, self.settle == token else { return }
                self.presented = CGFloat(target)
                self.rest(on: target)
            }
            return
        }

        layerTrack.animateShift(
            to: CGFloat(target) - position,
            duration: Self.settleDuration,
            relativeVelocity: relativeVelocity
        ) { [weak self] in
            guard let self, self.settle == token else { return }
            self.land(on: target)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDuration) { [weak self] in
            guard let self, self.settle == token else { return }
            self.rest(on: target)
        }
    }

    private static var settleDuration: Double { 0.45 }

    private func land(on target: Int) {
        presented = CGFloat(target)
        if position != CGFloat(target) {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { position = CGFloat(target) }
        }
        track?.clearShift()
    }

    private func rest(on target: Int) {
        guard resting != pages[target] else { return }
        withAnimation(.smooth(duration: 0.35)) {
            resting = pages[target]
        }
    }

    private var layerTrack: DatingPagerPanView? {
        guard let track, track.canShift else { return nil }
        return track
    }

    private func index(nearest position: CGFloat) -> Int {
        min(max(Int(position.rounded()), 0), pages.count - 1)
    }

    private static func rubberBand(_ offset: CGFloat) -> CGFloat {
        1 - 1 / (offset * 0.55 + 1)
    }
}

struct DatingSectionPager<Page: Hashable, PageContent: View>: View {
    let model: DatingPagerModel<Page>
    @ViewBuilder let content: (Page) -> PageContent

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            HStack(spacing: 0) {
                ForEach(model.pages, id: \.self) { page in
                    content(page)
                        .frame(width: width)
                        .modifier(DatingPagerPageAccessibility(model: model, page: page))
                }
            }
            .modifier(DatingPagerShift(model: model, width: width))
            .frame(width: width, height: proxy.size.height, alignment: .topLeading)
            .background(DatingPagerPan(model: model).accessibilityHidden(true))
        }
    }
}

struct DatingPagerPicker<Page: Hashable>: View {
    let title: String
    let model: DatingPagerModel<Page>
    let label: (Page) -> String

    var body: some View {
        Picker(title, selection: Binding(get: { model.heading }, set: { model.select($0) })) {
            ForEach(model.pages, id: \.self) { page in
                Text(label(page)).tag(page)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .sensoryFeedback(.selection, trigger: model.heading)
    }
}

private struct DatingPagerShift<Page: Hashable>: ViewModifier {
    let model: DatingPagerModel<Page>
    let width: CGFloat

    func body(content: Content) -> some View {
        content.modifier(DatingPagerOffset(position: model.position, width: width, track: model))
    }
}

private struct DatingPagerOffset<Page: Hashable>: ViewModifier, @MainActor Animatable {
    var position: CGFloat
    let width: CGFloat
    let track: DatingPagerModel<Page>

    var animatableData: CGFloat {
        get { position }
        set {
            position = newValue
            track.presented = newValue
        }
    }

    func body(content: Content) -> some View {
        content.offset(x: -position * width)
    }
}

private struct DatingPagerPageAccessibility<Page: Hashable>: ViewModifier {
    let model: DatingPagerModel<Page>
    let page: Page
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled

    func body(content: Content) -> some View {
        content.accessibilityHidden(isVoiceOverEnabled && page != model.resting)
    }
}

private struct DatingPagerPan<Page: Hashable>: UIViewRepresentable {
    let model: DatingPagerModel<Page>

    func makeUIView(context: Context) -> DatingPagerPanView {
        let view = DatingPagerPanView()
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ view: DatingPagerPanView, context: Context) {
        model.track = view
        view.canBegin = { [model] in model.canBegin(isForward: $0) }
        view.onChange = { [model] in model.drag(by: $0) }
        view.onEnd = { [model] in model.endDrag(velocity: $0) }
    }

    static func dismantleUIView(_ view: DatingPagerPanView, coordinator: ()) {
        view.uninstall()
    }
}

private final class DatingPagerPanView: UIView, UIGestureRecognizerDelegate {
    var canBegin: (Bool) -> Bool = { _ in false }
    var onChange: (CGFloat) -> Void = { _ in }
    var onEnd: (CGFloat) -> Void = { _ in }

    private static let backEdgeWidth: CGFloat = 24

    private lazy var recognizer: UIPanGestureRecognizer = {
        let recognizer = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = self
        return recognizer
    }()
    private weak var host: UIView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        let newHost = window == nil ? nil : screenRoot
        guard newHost !== host else { return }
        uninstall()
        guard let newHost else { return }
        newHost.addGestureRecognizer(recognizer)
        host = newHost
    }

    func uninstall() {
        clearShift()
        host?.removeGestureRecognizer(recognizer)
        host = nil
    }

    private static let shiftKey = "datingPagerShift"
    private var shifted: [ShiftTarget] = []

    private struct ShiftTarget {
        weak var layer: CALayer?
        let keyPath: String

        func set(_ x: CGFloat) {
            layer?.setValue(CATransform3DMakeTranslation(x, 0, 0), forKeyPath: keyPath)
        }

        var presentedX: CGFloat {
            guard let layer else { return 0 }
            let source = layer.presentation() ?? layer
            return (source.value(forKeyPath: keyPath) as? CATransform3D)?.m41 ?? 0
        }
    }

    private var pagesContainer: UIView? {
        guard #available(iOS 26.0, *) else { return nil }
        guard let host, let container = superview?.superview,
              container !== host, container.isDescendant(of: host) else { return nil }
        return container
    }

    private var shiftTargets: [ShiftTarget] {
        guard #available(iOS 26.0, *), bounds.width > 0 else { return [] }
        if let container = pagesContainer {
            return [ShiftTarget(layer: container.layer, keyPath: "sublayerTransform")]
        }
        guard let platformHost = superview, let parent = platformHost.superview else { return [] }
        let minHeight = bounds.height - 1
        return parent.subviews
            .filter { $0 !== platformHost && $0.frame.height >= minHeight }
            .map { ShiftTarget(layer: $0.layer, keyPath: "transform") }
    }

    var canShift: Bool { !shiftTargets.isEmpty }

    func haltShift() -> CGFloat {
        let targets = shifted.isEmpty ? shiftTargets : shifted
        guard let first = targets.first, bounds.width > 0 else { return 0 }
        let x = first.presentedX
        apply(x, to: targets)
        return -x / bounds.width
    }

    func setShift(_ pages: CGFloat) {
        apply(-pages * bounds.width, to: shiftTargets)
    }

    func animateShift(to pages: CGFloat, duration: Double, relativeVelocity: Double, completion: @escaping () -> Void) {
        let targets = shiftTargets
        guard let first = targets.first else {
            completion()
            return
        }
        let from = first.presentedX
        let to = -pages * bounds.width
        apply(to, to: targets)
        let end = DatingPagerShiftEnd(completion)
        for (index, target) in targets.enumerated() {
            let spring = CASpringAnimation(perceptualDuration: duration, bounce: 0)
            spring.keyPath = target.keyPath + ".translation.x"
            spring.fromValue = from
            spring.toValue = to
            spring.initialVelocity = relativeVelocity
            spring.duration = min(spring.settlingDuration, duration + 0.2)
            if index == 0 { spring.delegate = end }
            target.layer?.add(spring, forKey: Self.shiftKey)
        }
    }

    func clearShift() {
        guard !shifted.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for target in shifted {
            target.layer?.removeAnimation(forKey: Self.shiftKey)
            target.set(0)
        }
        host?.setNeedsLayout()
        host?.layoutIfNeeded()
        CATransaction.commit()
        shifted = []
    }

    private func pagerPoint(_ location: (UIView) -> CGPoint) -> CGPoint {
        guard let container = pagesContainer, let platformHost = superview else { return location(self) }
        let point = location(container)
        return CGPoint(
            x: point.x - platformHost.frame.minX - frame.minX,
            y: point.y - platformHost.frame.minY - frame.minY
        )
    }

    private func apply(_ x: CGFloat, to targets: [ShiftTarget]) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for target in targets {
            target.layer?.removeAnimation(forKey: Self.shiftKey)
            target.set(x)
        }
        CATransaction.commit()
        shifted = targets
    }

    private var screenRoot: UIView? {
        var current = superview
        while let view = current {
            if view.next is UIViewController { return view }
            current = view.superview
        }
        return nil
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        let width = bounds.width
        guard width > 0 else { return }
        switch recognizer.state {
        case .began, .changed:
            onChange(recognizer.translation(in: recognizer.view).x / width)
        case .ended:
            onEnd(recognizer.velocity(in: recognizer.view).x / width)
        case .cancelled, .failed:
            onEnd(0)
        default:
            break
        }
    }

    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let pan = recognizer as? UIPanGestureRecognizer, let view = pan.view else { return false }
        let translation = pan.translation(in: view)
        let velocity = pan.velocity(in: view)
        let usesPath = abs(translation.x) + abs(translation.y) > 1
        let dx = usesPath ? translation.x : velocity.x
        let dy = usesPath ? translation.y : velocity.y
        guard abs(dx) > abs(dy) else { return false }
        let start = pagerPoint { pan.location(in: $0) }.x - translation.x
        if dx > 0, start < Self.backEdgeWidth { return false }
        return canBegin(dx < 0)
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard bounds.contains(pagerPoint { touch.location(in: $0) }) else { return false }
        return !Self.isInHorizontalScroll(touch.view, below: host)
    }

    func gestureRecognizer(
        _ recognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        if let scrollView = other.view as? UIScrollView, other === scrollView.panGestureRecognizer {
            return !Self.scrollsHorizontally(scrollView)
        }
        guard let navigation = Self.navigationController(of: self) else { return false }
        if #available(iOS 26.0, *), other === navigation.interactiveContentPopGestureRecognizer {
            return true
        }
        return other === navigation.interactivePopGestureRecognizer
    }

    private static func scrollsHorizontally(_ scrollView: UIScrollView) -> Bool {
        let insets = scrollView.adjustedContentInset
        return scrollView.contentSize.width + insets.left + insets.right > scrollView.bounds.width + 1
    }

    private static func isInHorizontalScroll(_ view: UIView?, below root: UIView?) -> Bool {
        var current = view
        while let view = current, view !== root {
            if let scrollView = view as? UIScrollView, scrollsHorizontally(scrollView) { return true }
            current = view.superview
        }
        return false
    }

    private static func navigationController(of view: UIView) -> UINavigationController? {
        var responder: UIResponder? = view
        while let current = responder {
            if let navigation = current as? UINavigationController { return navigation }
            responder = current.next
        }
        return nil
    }
}

private final class DatingPagerShiftEnd: NSObject, CAAnimationDelegate {
    private let completion: () -> Void

    init(_ completion: @escaping () -> Void) {
        self.completion = completion
    }

    func animationDidStop(_ animation: CAAnimation, finished: Bool) {
        completion()
    }
}
