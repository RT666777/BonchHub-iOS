import SwiftUI
import UIKit

extension View {
    func reactionDoubleTap(
        isEnabled: Bool,
        mine: @escaping () -> String?,
        toggle: @escaping (String) -> Void
    ) -> some View {
        background(ReactionDoubleTap(
            action: isEnabled
                ? { point, window in
                    let emoji = ChatReactionCatalog.doubleTap
                    let isSetting = mine() != ChatReactionCatalog.canonical(emoji)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    if isSetting {
                        ReactionHeartBurst.play(at: point, in: window)
                    }
                    toggle(emoji)
                }
                : nil
        ))
    }
}

private struct ReactionDoubleTap: UIViewRepresentable {
    let action: ((CGPoint, UIWindow) -> Void)?

    func makeUIView(context: Context) -> ReactionDoubleTapView {
        let view = ReactionDoubleTapView()
        view.action = action
        return view
    }

    func updateUIView(_ uiView: ReactionDoubleTapView, context: Context) {
        uiView.action = action
    }

    static func dismantleUIView(_ uiView: ReactionDoubleTapView, coordinator: ()) {
        uiView.uninstall()
    }
}

private final class ReactionDoubleTapView: UIView, UIGestureRecognizerDelegate {
    var action: ((CGPoint, UIWindow) -> Void)? {
        didSet { recognizer.isEnabled = action != nil }
    }

    private lazy var recognizer: UITapGestureRecognizer = {
        let recognizer = QuickDoubleTapRecognizer(target: self, action: #selector(handle(_:)))
        recognizer.numberOfTapsRequired = 2
        recognizer.delaysTouchesEnded = false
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

    @objc private func handle(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended, let window = installedWindow else { return }
        action?(recognizer.location(in: window), window)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard action != nil, window != nil, !isHidden,
              bounds.contains(touch.location(in: self)),
              let touched = touch.view else { return false }
        let root = cardContentRoot
        guard touched.isDescendant(of: root), !CardMenuPassThroughView.passesThrough(touch, in: root) else {
            return false
        }
        var candidate: UIView? = touched
        while let current = candidate, current !== root {
            if let control = current as? UIControl, control.isEnabled, control.isUserInteractionEnabled {
                return false
            }
            candidate = current.superview
        }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        guard let other = otherGestureRecognizer.view, !(other is UIScrollView) else { return false }
        return other.isDescendant(of: cardContentRoot)
    }
}

private final class QuickDoubleTapRecognizer: UITapGestureRecognizer {
    private static let secondTapWindow: TimeInterval = 0.25
    private var failWork: DispatchWorkItem?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        failWork?.cancel()
        failWork = nil
        super.touchesBegan(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        guard state == .possible else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.state == .possible else { return }
            self.state = .failed
        }
        failWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.secondTapWindow, execute: work)
    }

    override func reset() {
        super.reset()
        failWork?.cancel()
        failWork = nil
    }
}

@MainActor
enum ReactionHeartBurst {
    private static let pointSize: CGFloat = 84

    static func play(at point: CGPoint, in window: UIWindow) {
        let configuration = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        let heart = UIImageView(image: UIImage(systemName: "heart.fill", withConfiguration: configuration))
        heart.tintColor = .systemRed
        heart.sizeToFit()
        heart.center = point
        heart.isUserInteractionEnabled = false
        heart.isAccessibilityElement = false
        heart.layer.shadowColor = UIColor.black.cgColor
        heart.layer.shadowOpacity = 0.18
        heart.layer.shadowRadius = 10
        heart.layer.shadowOffset = CGSize(width: 0, height: 4)
        heart.alpha = 0
        window.addSubview(heart)

        guard !UIAccessibility.isReduceMotionEnabled else {
            UIView.animate(withDuration: 0.15) {
                heart.alpha = 1
            } completion: { _ in
                UIView.animate(withDuration: 0.25, delay: 0.35) {
                    heart.alpha = 0
                } completion: { _ in
                    heart.removeFromSuperview()
                }
            }
            return
        }

        let tilt = CGAffineTransform(rotationAngle: .random(in: -0.25...0.25))
        heart.transform = tilt.scaledBy(x: 0.3, y: 0.3)
        UIView.animate(springDuration: 0.4, bounce: 0.45) {
            heart.alpha = 1
            heart.transform = tilt
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseIn, .beginFromCurrentState]) {
                heart.alpha = 0
                heart.transform = tilt
                    .concatenating(CGAffineTransform(scaleX: 0.7, y: 0.7))
                    .concatenating(CGAffineTransform(translationX: 0, y: -60))
            } completion: { _ in
                heart.removeFromSuperview()
            }
        }
    }
}
