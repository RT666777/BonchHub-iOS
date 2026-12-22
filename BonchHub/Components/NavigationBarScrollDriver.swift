import SwiftUI
import UIKit

extension View {
    func drivesNavigationBar(_ isActive: Bool) -> some View {
        background(NavigationBarScrollDriver(isActive: isActive).accessibilityHidden(true))
    }
}

private struct NavigationBarScrollDriver: UIViewRepresentable {
    let isActive: Bool

    func makeUIView(context: Context) -> DriverView {
        DriverView()
    }

    func updateUIView(_ view: DriverView, context: Context) {
        view.isActive = isActive
        view.apply()
    }

    final class DriverView: UIView {
        var isActive = false
        private weak var scrollView: UIScrollView?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            apply()
        }

        func apply() {
            guard isActive, window != nil, let controller = owningController else { return }
            guard let scrollView = scrollView ?? findScrollView() else { return }
            self.scrollView = scrollView
            let previous = controller.contentScrollView(for: .top)
            guard previous !== scrollView else { return }
            guard previous != nil, let navigationBar = controller.navigationController?.navigationBar else {
                controller.setContentScrollView(scrollView, for: .top)
                return
            }
            UIView.animate(withDuration: 0.3, delay: 0, options: [.beginFromCurrentState, .curveEaseInOut]) {
                controller.setContentScrollView(scrollView, for: .top)
                navigationBar.layoutIfNeeded()
                controller.view.layoutIfNeeded()
            }
        }

        private func findScrollView() -> UIScrollView? {
            guard let window, bounds.width > 0, bounds.height > 0 else { return nil }
            let target = convert(bounds, to: window)
            var ancestor = superview
            for _ in 0..<5 {
                guard let current = ancestor else { break }
                if let match = Self.scrollView(in: current, matching: target, window: window, skipping: self) {
                    return match
                }
                ancestor = current.superview
            }
            return nil
        }

        private static func scrollView(
            in root: UIView,
            matching target: CGRect,
            window: UIWindow,
            skipping driver: UIView
        ) -> UIScrollView? {
            var queue: [(UIView, Int)] = [(root, 0)]
            while !queue.isEmpty {
                let (view, depth) = queue.removeFirst()
                if view === driver { continue }
                if let scrollView = view as? UIScrollView, !driver.isDescendant(of: scrollView) {
                    let frame = scrollView.convert(scrollView.bounds, to: window)
                    if abs(frame.minX - target.minX) < 1, abs(frame.width - target.width) < 1 {
                        return scrollView
                    }
                    continue
                }
                if depth < 6 {
                    queue.append(contentsOf: view.subviews.map { ($0, depth + 1) })
                }
            }
            return nil
        }

        private var owningController: UIViewController? {
            var responder: UIResponder? = self
            while let next = responder?.next {
                if let controller = next as? UIViewController, controller.navigationController != nil,
                   controller.parent is UINavigationController {
                    return controller
                }
                responder = next
            }
            return nil
        }
    }
}

extension View {
    func onNavigationTransitionEnd(perform action: @escaping () -> Void) -> some View {
        background(NavigationTransitionEndProbe(action: action).accessibilityHidden(true))
    }
}

private struct NavigationTransitionEndProbe: UIViewRepresentable {
    let action: () -> Void

    func makeUIView(context: Context) -> ProbeView {
        ProbeView()
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        view.action = action
    }

    final class ProbeView: UIView {
        var action: (() -> Void)?
        private var didFire = false

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, !didFire else { return }
            didFire = true
            let coordinator = sequence(first: self as UIResponder, next: { $0.next })
                .lazy
                .compactMap { $0 as? UIViewController }
                .first?
                .transitionCoordinator
            if let coordinator {
                coordinator.animate(alongsideTransition: nil) { [weak self] context in
                    guard !context.isCancelled else {
                        self?.didFire = false
                        return
                    }
                    self?.action?()
                }
            } else {
                DispatchQueue.main.async { [weak self] in self?.action?() }
            }
        }
    }
}
