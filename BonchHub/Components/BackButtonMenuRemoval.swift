import ObjectiveC
import UIKit

enum BackButtonMenuRemoval {
    private typealias LayoutSubviews = @convention(c) (AnyObject, Selector) -> Void

    static func install() {
        _ = installOnce
    }

    private static let installOnce: Void = {
        let selector = #selector(UINavigationBar.layoutSubviews)
        guard let method = class_getInstanceMethod(UINavigationBar.self, selector),
              let encoding = method_getTypeEncoding(method) else {
            return
        }

        let original = unsafeBitCast(method_getImplementation(method), to: LayoutSubviews.self)
        let replacement: @convention(block) @Sendable (AnyObject) -> Void = { bar in
            MainActor.assumeIsolated {
                (bar as? UINavigationBar)?.items?.forEach(applyMenulessBackButton)
            }
            original(bar, selector)
        }
        class_replaceMethod(
            UINavigationBar.self,
            selector,
            imp_implementationWithBlock(replacement),
            encoding
        )
    }()

    private static func applyMenulessBackButton(to item: UINavigationItem) {
        let name = item.title
        let title: String?
        if #available(iOS 26.0, *) {
            title = ""
        } else {
            title = name
        }

        let button: MenulessBackBarButtonItem
        if let existing = item.backBarButtonItem as? MenulessBackBarButtonItem {
            button = existing
        } else if item.backBarButtonItem == nil {
            button = MenulessBackBarButtonItem(title: title, style: .plain, target: nil, action: nil)
            item.backBarButtonItem = button
        } else {
            return
        }
        if button.title != title {
            button.title = title
        }
        if button.accessibilityLabel != name {
            button.accessibilityLabel = name
        }
    }
}

private final class MenulessBackBarButtonItem: UIBarButtonItem {
    override var menu: UIMenu? {
        get { nil }
        set {}
    }
}
