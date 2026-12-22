import SwiftUI
import UIKit

extension View {
    func hidesTabBarAlongsideTransition() -> some View {
        modifier(TabBarHiddenAlongsideTransition())
    }
}

private struct TabBarHiddenAlongsideTransition: ViewModifier {
    @State private var isHidden = false

    func body(content: Content) -> some View {
        content
            .toolbar(isHidden ? .hidden : .automatic, for: .tabBar)
            .background(
                TabBarVisibilityDriver { isHidden = $0 }
                    .accessibilityHidden(true)
            )
    }
}

private struct TabBarVisibilityDriver: UIViewControllerRepresentable {
    let onChange: (Bool) -> Void

    func makeUIViewController(context: Context) -> Controller {
        Controller(onChange: onChange)
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.onChange = onChange
    }

    final class Controller: UIViewController {
        var onChange: (Bool) -> Void
        private var wantsHidden = false
        private weak var tabBarOwner: UITabBarController?

        private static let hiders = NSHashTable<Controller>.weakObjects()

        private var isAppearing = false

        private var isActiveHider: Bool {
            isAppearing || viewIfLoaded?.window != nil
        }

        private var isHiddenByAnother: Bool {
            Self.hiders.allObjects.contains { other in
                other !== self && other.tabBarOwner === tabBarOwner && other.isActiveHider
            }
        }

        isolated deinit {
            guard wantsHidden, let owner = tabBarOwner else { return }
            DispatchQueue.main.async {
                Self.restoreTabBarIfUnclaimed(in: owner)
            }
        }

        private static func restoreTabBarIfUnclaimed(in owner: UITabBarController) {
            guard owner.isTabBarHidden else { return }
            let isClaimed = hiders.allObjects.contains { $0.tabBarOwner === owner && $0.isActiveHider }
            guard !isClaimed else { return }
            showTabBar(in: owner, animated: true)
        }

        init(onChange: @escaping (Bool) -> Void) {
            self.onChange = onChange
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func loadView() {
            let view = UIView()
            view.isUserInteractionEnabled = false
            self.view = view
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            isAppearing = true
            Self.hiders.add(self)
            setTabBarHidden(true)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            isAppearing = false
            Self.hiders.remove(self)
            setTabBarHidden(false)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            isAppearing = false
            Self.hiders.add(self)
            settleTabBar(hidden: true)
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            isAppearing = false
            Self.hiders.remove(self)
            settleTabBar(hidden: false)
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            if parent == nil {
                isAppearing = false
                Self.hiders.remove(self)
            }
            if parent == nil, wantsHidden {
                settleTabBar(hidden: false)
            }
        }

        private func setTabBarHidden(_ hidden: Bool) {
            if let tabBarController { tabBarOwner = tabBarController }
            guard let tabBarController = tabBarOwner else { return }
            wantsHidden = hidden
            guard let coordinator = transitionCoordinator, coordinator.isAnimated else {
                if !hidden, isHiddenByAnother { return }
                moveTabBar(in: tabBarController, hidden: hidden, animated: false)
                DispatchQueue.main.async { self.onChange(hidden) }
                return
            }
            if coordinator.isInteractive {
                coordinator.notifyWhenInteractionChanges { context in
                    guard !context.isCancelled else { return }
                    self.apply(hidden, to: tabBarController, animated: true)
                }
                return
            }
            let isQueued = coordinator.animate(alongsideTransition: { _ in
                DispatchQueue.main.async {
                    self.apply(hidden, to: tabBarController, animated: true)
                }
            })
            if !isQueued {
                apply(hidden, to: tabBarController, animated: true)
            }
        }

        private func apply(_ hidden: Bool, to tabBarController: UITabBarController, animated: Bool) {
            guard hidden == wantsHidden else { return }
            if !hidden, isHiddenByAnother { return }
            moveTabBar(in: tabBarController, hidden: hidden, animated: animated)
            onChange(hidden)
        }

        private final class Compensation {
            weak var screen: UIViewController?
            weak var owner: UITabBarController?
            let inset: CGFloat

            init(screen: UIViewController, owner: UITabBarController, inset: CGFloat) {
                self.screen = screen
                self.owner = owner
                self.inset = inset
            }
        }

        private static var compensations: [Compensation] = []

        private func moveTabBar(in owner: UITabBarController, hidden: Bool, animated: Bool) {
            if hidden {
                guard !owner.isTabBarHidden else { return }
                keepLayoutOfCoveredScreens(in: owner)
                owner.setTabBarHidden(true, animated: animated)
            } else {
                Self.showTabBar(in: owner, animated: animated)
            }
        }

        private func keepLayoutOfCoveredScreens(in owner: UITabBarController) {
            guard let navigation = navigationController else { return }
            var screen: UIViewController = self
            while let parent = screen.parent, parent !== navigation {
                screen = parent
            }
            guard let index = navigation.viewControllers.firstIndex(of: screen) else { return }
            let base = owner.view.safeAreaInsets.bottom
            for covered in navigation.viewControllers[..<index] where covered.isViewLoaded {
                let system = covered.view.safeAreaInsets.bottom - covered.additionalSafeAreaInsets.bottom
                let inset = system - base
                guard inset > 0 else { continue }
                covered.additionalSafeAreaInsets.bottom += inset
                Self.compensations.append(Compensation(screen: covered, owner: owner, inset: inset))
            }
        }

        private static func showTabBar(in owner: UITabBarController, animated: Bool) {
            owner.setTabBarHidden(false, animated: animated)
            compensations.removeAll { compensation in
                guard compensation.owner === owner || compensation.owner == nil else { return false }
                if let screen = compensation.screen {
                    screen.additionalSafeAreaInsets.bottom = max(
                        0, screen.additionalSafeAreaInsets.bottom - compensation.inset
                    )
                }
                return true
            }
        }

        private func settleTabBar(hidden: Bool) {
            wantsHidden = hidden
            guard let tabBarOwner, tabBarOwner.isTabBarHidden != hidden else { return }
            apply(hidden, to: tabBarOwner, animated: true)
        }
    }
}
