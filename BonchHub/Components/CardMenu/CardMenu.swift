import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

@MainActor
final class CardMenuAnchorHandle {
    fileprivate(set) weak var view: CardMenuAnchorView?
}

final class CardMenuAnchorView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func makeCapture(cornerRadius: CGFloat) -> CardMenuCapture? {
        guard let window else { return nil }
        let container: UIView = enclosingScrollContent ?? window
        guard let snapshot = container.resizableSnapshotView(
            from: convert(bounds, to: container),
            afterScreenUpdates: false,
            withCapInsets: .zero
        ) else {
            return nil
        }
        snapshot.layer.cornerRadius = cornerRadius
        snapshot.layer.cornerCurve = .continuous
        snapshot.layer.masksToBounds = true
        return CardMenuCapture(snapshot: snapshot, frameInWindow: convert(bounds, to: window))
    }

    func makeCapture(cornerRadius: CGFloat, margin: CGFloat, background: UIColor) -> CardMenuCapture? {
        guard margin > 0 else { return makeCapture(cornerRadius: cornerRadius) }
        guard let inner = makeCapture(cornerRadius: 0) else { return nil }
        let size = inner.frameInWindow.size
        let card = UIView(frame: CGRect(x: 0, y: 0, width: size.width + margin * 2, height: size.height))
        card.backgroundColor = background
        inner.snapshot.layer.masksToBounds = false
        inner.snapshot.frame = CGRect(x: margin, y: 0, width: size.width, height: size.height)
        card.addSubview(inner.snapshot)
        card.layer.cornerRadius = cornerRadius
        card.layer.cornerCurve = .continuous
        card.layer.masksToBounds = true
        return CardMenuCapture(snapshot: card, frameInWindow: inner.frameInWindow.insetBy(dx: -margin, dy: 0))
    }

    private var enclosingScrollContent: UIView? {
        var candidate: UIView = self
        while let parent = candidate.superview {
            if parent is UIScrollView { return candidate }
            candidate = parent
        }
        return nil
    }
}

extension CardMenuAnchorView {
    var enclosingCell: UIView? {
        var candidate = superview
        while let view = candidate {
            if view is UICollectionViewCell || view is UITableViewCell {
                return view
            }
            candidate = view.superview
        }
        return nil
    }

    var enclosingCellCornerRadius: CGFloat {
        guard let cell = enclosingCell else { return 0 }
        if #available(iOS 26.0, *) {
            return cell.effectiveRadius(corner: .topLeft)
        }
        return 10
    }

    var enclosingCellFrameInWindow: CGRect? {
        guard let cell = enclosingCell, let window = cell.window, let superview = cell.superview else { return nil }
        let frame = CGRect(
            x: cell.center.x - cell.bounds.width / 2,
            y: cell.center.y - cell.bounds.height / 2,
            width: cell.bounds.width,
            height: cell.bounds.height
        )
        return superview.convert(frame, to: window)
    }

    func makeCellCapture() -> CardMenuCapture? {
        guard let cell = enclosingCell,
              let frame = enclosingCellFrameInWindow,
              let snapshot = cell.snapshotView(afterScreenUpdates: false) else {
            return nil
        }
        snapshot.frame = CGRect(origin: .zero, size: frame.size)
        let cornerRadius = enclosingCellCornerRadius
        snapshot.layer.cornerRadius = cornerRadius
        snapshot.layer.cornerCurve = .continuous
        snapshot.layer.masksToBounds = cornerRadius > 0
        return CardMenuCapture(snapshot: snapshot, frameInWindow: frame)
    }

    func setEnclosingCellPressed(_ pressed: Bool, scale: CGFloat, animation: Animation?) {
        guard let cell = enclosingCell else { return }
        let transform: CGAffineTransform = pressed ? CGAffineTransform(scaleX: scale, y: scale) : .identity
        guard cell.transform != transform else { return }
        if let animation {
            UIView.animate(animation) { cell.transform = transform }
        } else {
            UIView.performWithoutAnimation { cell.transform = transform }
        }
    }
}

struct CardMenuCapture {
    let snapshot: UIView
    let frameInWindow: CGRect
}

extension ChatContextMenuSource {
    static func card(
        _ capture: CardMenuCapture,
        pressedScale: CGFloat,
        setSourceHidden: @escaping (Bool) -> Void,
        currentFrameInWindow: @escaping () -> CGRect?
    ) -> ChatContextMenuSource {
        var source = ChatContextMenuSource(
            snapshot: capture.snapshot,
            frameInWindow: capture.frameInWindow,
            isOutgoing: false,
            setSourceHidden: setSourceHidden,
            currentFrameInWindow: currentFrameInWindow,
            pressedScale: pressedScale
        )
        source.shrinksToFit = true
        return source
    }
}

struct CardMenuAnchor: UIViewRepresentable {
    let handle: CardMenuAnchorHandle

    func makeUIView(context: Context) -> CardMenuAnchorView {
        let view = CardMenuAnchorView()
        handle.view = view
        return view
    }

    func updateUIView(_ uiView: CardMenuAnchorView, context: Context) {
        handle.view = uiView
    }
}

@MainActor
final class CardMenuPress {
    nonisolated static let minimumPressDuration: TimeInterval = 0.3
    nonisolated static let feedbackDelay: TimeInterval = 0.1
    static let pressAnimation = Timing.standard.pressAnimation
    static let releaseAnimation = Animation.timingCurve(0.2, 0, 0, 1, duration: 0.3)

    static func pressedScale(for size: CGSize) -> CGFloat {
        let longest = max(size.width, size.height)
        guard longest > 0 else { return 1 }
        return 1 - min(0.03, 12 / longest)
    }

    nonisolated struct Timing {
        let minimumPressDuration: TimeInterval
        let feedbackDelay: TimeInterval

        var pressAnimation: Animation {
            .timingCurve(0.25, 0.1, 0.25, 1, duration: minimumPressDuration - feedbackDelay)
        }

        static let standard = Timing(minimumPressDuration: CardMenuPress.minimumPressDuration, feedbackDelay: CardMenuPress.feedbackDelay)
        static let deliberate = Timing(minimumPressDuration: 0.5, feedbackDelay: 0.25)
    }

    let timing: Timing

    init(timing: Timing = .standard) {
        self.timing = timing
    }

    private(set) var capture: CardMenuCapture?
    private var pendingFeedback: DispatchWorkItem?

    func touchBegan(capture makeCapture: @escaping () -> CardMenuCapture?, start: @escaping (CardMenuCapture) -> Void) {
        cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let capture = makeCapture() else { return }
            self.pendingFeedback = nil
            self.capture = capture
            start(capture)
        }
        pendingFeedback = work
        DispatchQueue.main.asyncAfter(deadline: .now() + timing.feedbackDelay, execute: work)
    }

    func takeCapture() -> CardMenuCapture? {
        defer { cancel() }
        return capture
    }

    func cancel() {
        pendingFeedback?.cancel()
        pendingFeedback = nil
        capture = nil
    }
}

final class CardMenuPressRecognizer: UILongPressGestureRecognizer {
    var onTouchChanged: ((Bool) -> Void)?
    private var isTouching = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if !isTouching, state == .possible, touches.contains(where: isOwnedByControl) {
            state = .failed
            return
        }
        super.touchesBegan(touches, with: event)
        guard !isTouching, state == .possible else { return }
        isTouching = true
        onTouchChanged?(true)
    }

    private func isOwnedByControl(_ touch: UITouch) -> Bool {
        var candidate = touch.view
        while let current = candidate, current !== view {
            if let control = current as? UIControl, control.isEnabled, control.isUserInteractionEnabled {
                return true
            }
            candidate = current.superview
        }
        return false
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        endTouchIfLifted(event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        endTouchIfLifted(event)
    }

    private func endTouchIfLifted(_ event: UIEvent) {
        guard isTouching else { return }
        let remaining = event.touches(for: self)?.filter { $0.phase != .ended && $0.phase != .cancelled } ?? []
        guard remaining.isEmpty else { return }
        isTouching = false
        onTouchChanged?(false)
    }

    override func reset() {
        super.reset()
        guard isTouching else { return }
        isTouching = false
        onTouchChanged?(false)
    }
}

struct CardMenuLongPress: UIGestureRecognizerRepresentable {
    let onTouchChanged: (Bool) -> Void
    let onBegan: () -> Void

    func makeUIGestureRecognizer(context: Context) -> CardMenuPressRecognizer {
        let recognizer = CardMenuPressRecognizer()
        recognizer.minimumPressDuration = CardMenuPress.minimumPressDuration
        recognizer.onTouchChanged = onTouchChanged
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: CardMenuPressRecognizer, context: Context) {
        recognizer.onTouchChanged = onTouchChanged
    }

    func handleUIGestureRecognizerAction(_ recognizer: CardMenuPressRecognizer, context: Context) {
        guard recognizer.state == .began else { return }
        onBegan()
    }
}

struct CardMenuWindowLongPress: UIViewRepresentable {
    let onTouchChanged: (Bool) -> Void
    let onBegan: () -> Void
    var onMoved: ((CGPoint) -> Void)?
    var onEnded: ((CGPoint?) -> Void)?
    var minimumPressDuration = CardMenuPress.minimumPressDuration

    func makeUIView(context: Context) -> CardMenuWindowPressView {
        let view = CardMenuWindowPressView()
        update(view)
        return view
    }

    func updateUIView(_ uiView: CardMenuWindowPressView, context: Context) {
        update(uiView)
    }

    static func dismantleUIView(_ uiView: CardMenuWindowPressView, coordinator: ()) {
        uiView.uninstall()
    }

    private func update(_ view: CardMenuWindowPressView) {
        view.recognizer.onTouchChanged = onTouchChanged
        view.recognizer.minimumPressDuration = minimumPressDuration
        view.onBegan = onBegan
        view.onMoved = onMoved
        view.onEnded = onEnded
    }
}

final class CardMenuWindowPressView: UIView, UIGestureRecognizerDelegate {
    var onBegan: (() -> Void)?
    var onMoved: ((CGPoint) -> Void)?
    var onEnded: ((CGPoint?) -> Void)?

    private(set) lazy var recognizer: CardMenuPressRecognizer = {
        let recognizer = CardMenuPressRecognizer(target: self, action: #selector(handle(_:)))
        recognizer.minimumPressDuration = CardMenuPress.minimumPressDuration
        recognizer.delegate = self
        return recognizer
    }()
    private weak var installedWindow: UIWindow?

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
        guard installedWindow !== window else { return }
        uninstall()
        guard let window else { return }
        window.addGestureRecognizer(recognizer)
        installedWindow = window
    }

    func uninstall() {
        installedWindow?.removeGestureRecognizer(recognizer)
        installedWindow = nil
    }

    @objc private func handle(_ recognizer: CardMenuPressRecognizer) {
        let location = recognizer.location(in: installedWindow)
        switch recognizer.state {
        case .began:
            onBegan?()
            onMoved?(location)
        case .changed:
            onMoved?(location)
        case .ended:
            onEnded?(location)
        case .cancelled, .failed:
            onEnded?(nil)
        default:
            break
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard window != nil, !isHidden, alpha > 0,
              bounds.contains(touch.location(in: self)),
              let touched = touch.view else { return false }
        let root = cardContentRoot
        return touched.isDescendant(of: root) && !CardMenuPassThroughView.passesThrough(touch, in: root)
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        guard let other = otherGestureRecognizer.view, !(other is UIScrollView) else { return false }
        return other.isDescendant(of: cardContentRoot)
    }
}

extension UIView {
    var cardContentRoot: UIView {
        var candidate = superview
        var scrollView: UIScrollView?
        while let view = candidate {
            if view is UICollectionViewCell || view is UITableViewCell { return view }
            if scrollView == nil, let scroll = view as? UIScrollView { scrollView = scroll }
            candidate = view.superview
        }
        return scrollView ?? superview ?? self
    }
}

final class CardMenuPassThroughView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    static func passesThrough(_ touch: UITouch, in view: UIView) -> Bool {
        if view is CardMenuPassThroughView, !view.isHidden, view.bounds.contains(touch.location(in: view)) {
            return true
        }
        return view.subviews.contains { passesThrough(touch, in: $0) }
    }
}

private struct CardMenuPassThroughMarker: UIViewRepresentable {
    func makeUIView(context: Context) -> CardMenuPassThroughView {
        CardMenuPassThroughView()
    }

    func updateUIView(_ uiView: CardMenuPassThroughView, context: Context) {}
}

extension View {
    func cardMenuPassThrough() -> some View {
        background(CardMenuPassThroughMarker().accessibilityHidden(true))
    }
}
