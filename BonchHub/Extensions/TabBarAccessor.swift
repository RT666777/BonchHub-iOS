import SwiftUI
import UIKit

final class TabBarReselectDelegate: NSObject, UITabBarControllerDelegate {
    weak var originalDelegate: UITabBarControllerDelegate?
    var onReselect: () -> Void

    private var isDeepLinkTransitionArmed = false

    init(
        originalDelegate: UITabBarControllerDelegate?,
        onReselect: @escaping () -> Void
    ) {
        self.originalDelegate = originalDelegate
        self.onReselect = onReselect
        super.init()
    }

    func armDeepLinkTransition() {
        isDeepLinkTransitionArmed = true
    }

    func tabBarController(
        _ tabBarController: UITabBarController,
        animationControllerForTransitionFrom fromVC: UIViewController,
        to toVC: UIViewController
    ) -> UIViewControllerAnimatedTransitioning? {
        guard isDeepLinkTransitionArmed else {
            return originalDelegate?.tabBarController?(
                tabBarController,
                animationControllerForTransitionFrom: fromVC,
                to: toVC
            )
        }

        isDeepLinkTransitionArmed = false
        return SystemNavigationTransition.makePushAnimator() ?? DeepLinkTabSlideAnimator()
    }

    override func responds(to aSelector: Selector!) -> Bool {
        if super.responds(to: aSelector) { return true }
        return originalDelegate?.responds(to: aSelector) ?? false
    }

    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        if let originalDelegate, originalDelegate.responds(to: aSelector) {
            return originalDelegate
        }
        return super.forwardingTarget(for: aSelector)
    }

    func tabBarController(_ tabBarController: UITabBarController, shouldSelectTab tab: UITab) -> Bool {
        guard tabBarController.selectedTab?.identifier != tab.identifier else {
            onReselect()
            return false
        }

        return originalDelegate?.tabBarController?(tabBarController, shouldSelectTab: tab) ?? true
    }

    func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
        guard tabBarController.selectedViewController !== viewController else {
            onReselect()
            return false
        }

        return originalDelegate?.tabBarController?(tabBarController, shouldSelect: viewController) ?? true
    }
}

extension UIScrollView {
    var isScrolledToTop: Bool {
        contentOffset.y <= -adjustedContentInset.top + 1
    }

    var canScrollVertically: Bool {
        contentSize.height + adjustedContentInset.top + adjustedContentInset.bottom > bounds.height + 1
    }

    func scrollToTop(animated: Bool = true) {
        setContentOffset(
            CGPoint(x: contentOffset.x, y: -adjustedContentInset.top),
            animated: animated
        )
    }
}
