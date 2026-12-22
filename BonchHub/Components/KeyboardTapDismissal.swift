import SwiftUI
import UIKit

extension View {
    func dismissesKeyboardOnTap<Field: Hashable>(_ focus: FocusState<Field?>.Binding) -> some View {
        background(KeyboardTapDismissal(focus: KeyboardFocusControl(
            isFocused: { focus.wrappedValue != nil },
            unfocus: { focus.wrappedValue = nil }
        )))
    }

    func dismissesKeyboardOnTap(_ focus: FocusState<Bool>.Binding, unfocus: (() -> Void)? = nil) -> some View {
        background(KeyboardTapDismissal(focus: KeyboardFocusControl(
            isFocused: { focus.wrappedValue },
            unfocus: unfocus ?? { focus.wrappedValue = false }
        )))
    }

    func keepsKeyboardOnTap(extendedBy margins: EdgeInsets = EdgeInsets()) -> some View {
        background(
            KeyboardTapZone()
                .padding(EdgeInsets(
                    top: -margins.top,
                    leading: -margins.leading,
                    bottom: -margins.bottom,
                    trailing: -margins.trailing
                ))
        )
    }
}

private struct KeyboardFocusControl {
    let isFocused: () -> Bool
    let unfocus: () -> Void
}

private struct KeyboardTapDismissal: UIViewRepresentable {
    var focus: KeyboardFocusControl

    func makeUIView(context: Context) -> KeyboardTapDismissalView {
        let view = KeyboardTapDismissalView()
        view.focus = focus
        return view
    }

    func updateUIView(_ uiView: KeyboardTapDismissalView, context: Context) {
        uiView.focus = focus
    }

    static func dismantleUIView(_ uiView: KeyboardTapDismissalView, coordinator: ()) {
        uiView.uninstall()
    }
}

private final class KeyboardTapDismissalView: UIView, UIGestureRecognizerDelegate {
    var focus: KeyboardFocusControl?

    private lazy var recognizer: UITapGestureRecognizer = {
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        recognizer.cancelsTouchesInView = false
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

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        focus?.unfocus()
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard focus?.isFocused() == true, let window = installedWindow else { return false }
        if Self.isInsideTextInput(touch.view) { return false }
        let location = touch.location(in: window)
        return !KeyboardTapZone.contains(location, in: window)
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    private static func isInsideTextInput(_ view: UIView?) -> Bool {
        var current = view
        while let view = current {
            if view is UITextField || view is UITextView { return true }
            current = view.superview
        }
        return false
    }
}

private struct KeyboardTapZone: UIViewRepresentable {
    func makeUIView(context: Context) -> KeyboardTapZoneView {
        KeyboardTapZoneView()
    }

    func updateUIView(_ uiView: KeyboardTapZoneView, context: Context) {}

    @MainActor
    static func contains(_ location: CGPoint, in window: UIWindow) -> Bool {
        KeyboardTapZoneView.all.allObjects.contains { zone in
            zone.window === window && zone.convert(zone.bounds, to: window).contains(location)
        }
    }
}

private final class KeyboardTapZoneView: UIView {
    static let all = NSHashTable<KeyboardTapZoneView>.weakObjects()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        Self.all.add(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
