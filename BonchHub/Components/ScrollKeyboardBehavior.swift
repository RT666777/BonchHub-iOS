import ObjectiveC
import SwiftUI
import UIKit

extension View {
    func managesScrollKeyboard() -> some View {
        background(ScrollKeyboardProbe())
    }
}

private struct ScrollKeyboardProbe: UIViewRepresentable {
    func makeUIView(context: Context) -> ProbeView {
        ProbeView()
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {}

    final class ProbeView: UIView {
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
            guard window != nil else { return }
            let scrollView = sequence(first: superview, next: { $0?.superview })
                .lazy
                .compactMap { $0 is UITextView ? nil : $0 as? UIScrollView }
                .first
            if let scrollView {
                ScrollKeyboardBehavior.install(on: scrollView)
            }
        }
    }
}

@MainActor
final class ScrollKeyboardBehavior: NSObject {
    private static var key: UInt8 = 0

    static func install(on scrollView: UIScrollView) {
        guard objc_getAssociatedObject(scrollView, &key) == nil else { return }
        let behavior = ScrollKeyboardBehavior(scrollView: scrollView)
        objc_setAssociatedObject(scrollView, &key, behavior, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    private weak var scrollView: UIScrollView?
    private var appliedInset: CGFloat = 0
    private var keyboardTop: CGFloat?
    private var gestureKeyboardTop: CGFloat?
    private var isDraggingKeyboard = false
    private var fingerTranslation: CGPoint?
    private var isRestoringOffset = false
    private var keyboardObserver: (any NSObjectProtocol)?
    private var offsetObservation: NSKeyValueObservation?

    private init(scrollView: UIScrollView) {
        self.scrollView = scrollView
        super.init()
        keyboardObserver = NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillChangeFrameNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let change = KeyboardChange(notification)
            MainActor.assumeIsolated { self?.keyboardWillChange(change) }
        }
        offsetObservation = scrollView.observe(\.contentOffset, options: [.old, .new]) { [weak self] _, change in
            guard let old = change.oldValue, let new = change.newValue, old != new else { return }
            MainActor.assumeIsolated { self?.offsetChanged(from: old, to: new) }
        }
        scrollView.panGestureRecognizer.addTarget(self, action: #selector(handlePan(_:)))
    }

    deinit {
        if let keyboardObserver {
            NotificationCenter.default.removeObserver(keyboardObserver)
        }
    }

    private func keyboardWillChange(_ change: KeyboardChange) {
        guard let scrollView else { return }
        let target: CGFloat
        if let window = scrollView.window, let superview = scrollView.superview {
            let keyboard = window.convert(change.endFrame, from: window.screen.coordinateSpace)
            let frame = superview.convert(scrollView.frame, to: window)
            let isShown = keyboard.minY < window.bounds.maxY - 0.5 && keyboard.intersects(frame)
            keyboardTop = isShown ? keyboard.minY : nil
            let overlap = isShown ? max(0, frame.maxY - keyboard.minY) : 0
            target = max(0, overlap - scrollView.safeAreaInsets.bottom).rounded()
        } else {
            keyboardTop = nil
            target = 0
        }

        let delta = target - appliedInset
        guard abs(delta) > 0.5 else { return }
        appliedInset = target
        let update = {
            scrollView.contentInset.bottom += delta
            scrollView.verticalScrollIndicatorInsets.bottom += delta
        }
        guard change.duration > 0 else { return update() }
        UIView.animate(
            withDuration: change.duration,
            delay: 0,
            options: [UIView.AnimationOptions(rawValue: change.curve << 16), .beginFromCurrentState],
            animations: update
        )
    }

    private func offsetChanged(from old: CGPoint, to new: CGPoint) {
        guard !isRestoringOffset, let scrollView, scrollView.isTracking else { return }
        let translation = scrollView.panGestureRecognizer.translation(in: nil)
        guard translation == fingerTranslation else {
            fingerTranslation = translation
            return
        }
        guard isDraggingKeyboard, isOverscrolled(old.y, in: scrollView) else { return }
        isRestoringOffset = true
        scrollView.contentOffset = old
        isRestoringOffset = false
    }

    @objc private func handlePan(_ pan: UIPanGestureRecognizer) {
        guard let scrollView, let window = scrollView.window else { return }
        switch pan.state {
        case .began:
            gestureKeyboardTop = Self.isInteractive(scrollView.keyboardDismissMode) ? keyboardTop : nil
            isDraggingKeyboard = false
            fallthrough
        case .changed:
            if let top = gestureKeyboardTop, pan.location(in: window).y > top {
                isDraggingKeyboard = true
            }
        case .ended:
            defer { resetFinger() }
            guard let top = gestureKeyboardTop,
                  pan.location(in: window).y > top,
                  scrollView.isDecelerating,
                  !isOverscrolled(scrollView.contentOffset.y, in: scrollView)
            else { return }
            scrollView.setContentOffset(scrollView.contentOffset, animated: false)
        default:
            resetFinger()
        }
    }

    private func resetFinger() {
        fingerTranslation = nil
        gestureKeyboardTop = nil
        isDraggingKeyboard = false
    }

    private func isOverscrolled(_ offset: CGFloat, in scrollView: UIScrollView) -> Bool {
        let insets = scrollView.adjustedContentInset
        let minOffset = -insets.top
        let maxOffset = max(minOffset, scrollView.contentSize.height + insets.bottom - scrollView.bounds.height)
        return offset < minOffset - 0.5 || offset > maxOffset + 0.5
    }

    private static func isInteractive(_ mode: UIScrollView.KeyboardDismissMode) -> Bool {
        mode == .interactive || mode == .interactiveWithAccessory
    }
}

private struct KeyboardChange: Sendable {
    let endFrame: CGRect
    let duration: TimeInterval
    let curve: UInt

    init(_ notification: Notification) {
        let info = notification.userInfo
        endFrame = (info?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .zero
        duration = (info?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0
        curve = (info?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt) ?? UInt(UIView.AnimationCurve.easeInOut.rawValue)
    }
}
