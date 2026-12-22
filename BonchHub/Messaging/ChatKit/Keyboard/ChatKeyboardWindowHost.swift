import UIKit

final class ChatKeyboardWindowHost {
    let handle: UIView = {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.autoresizingMask = .flexibleWidth
        return view
    }()

    init() {}

    var isAvailable: Bool {
        keyboardView != nil
    }

    var keyboardHeight: CGFloat {
        keyboardView?.bounds.height ?? 0
    }

    var keyboardView: UIView? {
        guard let found = resolveKeyboardView(), found.bounds.height > 1 else {
            return nil
        }
        return found
    }

    private func resolveKeyboardView() -> UIView? {
        if let window = Self.remoteKeyboardWindow(),
           let view = Self.descendToHostView(in: window) {
            return view
        }

        var candidate: UIView? = handle.superview
        while let view = candidate {
            if Self.hasClassSuffix(view, "InputSetHostView") {
                return view
            }
            candidate = view.superview
        }

        guard let window = handle.window else { return nil }
        return Self.descendToHostView(in: window)
    }

    private static func descendToHostView(in window: UIWindow) -> UIView? {
        for container in window.subviews
        where hasClassSuffix(container, "InputSetContainerView") {
            for view in container.subviews where hasClassSuffix(view, "InputSetHostView") {
                return view
            }
        }
        return nil
    }

    private static func remoteKeyboardWindow() -> UIWindow? {
        guard let keyboardsClass = NSClassFromString("_UIRemoteKeyboards") else { return nil }
        let classObject = keyboardsClass as AnyObject
        guard classObject.responds(to: Selector.sharedRemoteKeyboards) else { return nil }
        guard let shared = unsafeBitCast(classObject, to: RemoteKeyboardsSPI.self)
            .sharedRemoteKeyboards(),
            (shared as? NSObject)?.responds(to: Selector.keyboardWindow) == true else {
            return nil
        }
        return unsafeBitCast(shared, to: RemoteKeyboardsSPI.self).keyboardWindow()
    }

    private static func hasClassSuffix(_ object: NSObject, _ suffix: String) -> Bool {
        let name = NSStringFromClass(type(of: object))
        return name.hasPrefix("UI") && name.hasSuffix(suffix)
    }

    private(set) var interactiveOffset: CGFloat = 0

    var presentedInteractiveOffset: CGFloat {
        guard let keyboardView else { return 0 }
        let layer = keyboardView.layer.presentation() ?? keyboardView.layer
        return -layer.bounds.origin.y
    }

    func setInteractiveOffset(_ offset: CGFloat) {
        guard let keyboardView else { return }
        interactiveOffset = offset
        let bounds = CGRect(
            origin: CGPoint(x: 0, y: -offset),
            size: keyboardView.bounds.size
        )
        guard keyboardView.layer.bounds != bounds else { return }
        keyboardView.layer.removeAnimation(forKey: Self.offsetAnimationKey)
        UIView.performWithoutAnimation {
            keyboardView.layer.bounds = bounds
        }
    }

    func animateInteractiveOffset(
        to offset: CGFloat,
        duration: Double,
        completion: (() -> Void)? = nil
    ) {
        guard let keyboardView else {
            completion?()
            return
        }
        let previous = interactiveOffset
        setInteractiveOffset(offset)

        let animation = ChatKeyboardSpring.animation(
            keyPath: "bounds.origin.y",
            from: -previous,
            to: -offset,
            duration: duration
        )
        ChatAnimationFrameRate.request(animation, for: keyboardView)
        if let completion {
            animation.delegate = ChatAnimationCompletion(completion)
        }
        keyboardView.layer.add(animation, forKey: Self.offsetAnimationKey)
    }

    private static let offsetAnimationKey = "chat.keyboardInteractiveOffset"
}

@objc private protocol RemoteKeyboardsSPI {
    @objc(sharedRemoteKeyboards)
    func sharedRemoteKeyboards() -> AnyObject?

    @objc(keyboardWindow)
    func keyboardWindow() -> UIWindow?
}

private extension Selector {
    static let sharedRemoteKeyboards = NSSelectorFromString("sharedRemoteKeyboards")
    static let keyboardWindow = NSSelectorFromString("keyboardWindow")
}

enum ChatKeyboardSpring {
    static func animation(
        keyPath: String,
        from: CGFloat,
        to: CGFloat,
        duration: Double
    ) -> CASpringAnimation {
        let animation = CASpringAnimation(keyPath: keyPath)
        animation.mass = 1
        animation.stiffness = stiffness
        animation.damping = 47.118
        if #available(iOS 17.0, *) {
            animation.allowsOverdamping = false
        }
        animation.timingFunction = CAMediaTimingFunction(name: .linear)
        animation.fromValue = from
        animation.toValue = to
        animation.isRemovedOnCompletion = true
        animation.fillMode = .forwards

        let natural = animation.settlingDuration
        animation.duration = natural
        if natural > 0.001 {
            animation.speed = Float(natural / max(duration, 1.0 / 120.0))
        }
        return animation
    }

    static func perceptualDuration(settlingIn duration: Double) -> Double {
        let omega = sqrt(stiffness)
        let speed = naturalSettlingDuration / max(duration, 1.0 / 120.0)
        return 2 * Double.pi / (omega * speed)
    }

    private static let stiffness = 555.027

    private static let naturalSettlingDuration: Double = {
        let probe = CASpringAnimation()
        probe.mass = 1
        probe.stiffness = stiffness
        probe.damping = 47.118
        return probe.settlingDuration
    }()
}
