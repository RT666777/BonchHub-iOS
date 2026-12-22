import SwiftUI
import UIKit

struct AppTabBarView<Page: View>: UIViewControllerRepresentable {
    let tabs: [AppTab]
    let selection: AppTab
    let badges: [AppTab: Int]
    let onSelect: (AppTab) -> Void
    let onUpdate: (UITabBarController) -> Void
    @ViewBuilder let page: (AppTab) -> Page

    func makeUIViewController(context: Context) -> UITabBarController {
        let controller = CompactingTabBarController()
        controller.delegate = context.coordinator
        controller.tabBar.tintColor = .systemBlue
        return controller
    }

    func updateUIViewController(_ controller: UITabBarController, context: Context) {
        let coordinator = context.coordinator
        coordinator.onSelect = onSelect

        for tab in coordinator.hosts.keys where !tabs.contains(tab) {
            coordinator.hosts[tab] = nil
        }
        let titles = Self.equalWidthTitles(for: tabs)
        for tab in tabs {
            let host: UIHostingController<Page>
            if let existing = coordinator.hosts[tab] {
                host = existing
                host.rootView = page(tab)
            } else {
                host = UIHostingController(rootView: page(tab))
                host.extendedLayoutIncludesOpaqueBars = true
                host.tabBarItem = UITabBarItem(
                    title: nil,
                    image: UIImage(systemName: tab.systemImage),
                    selectedImage: nil
                )
                host.tabBarItem.accessibilityLabel = tab.title
                coordinator.hosts[tab] = host
            }
            if let title = titles[tab], host.tabBarItem.title != title {
                host.tabBarItem.title = title
            }
            let badge = badges[tab] ?? 0
            host.tabBarItem.badgeValue = badge > 0 ? String(badge) : nil
        }

        let ordered = tabs.compactMap { coordinator.hosts[$0] }
        if controller.viewControllers?.map(ObjectIdentifier.init) != ordered.map(ObjectIdentifier.init) {
            controller.setViewControllers(ordered, animated: false)
        }

        if let selected = coordinator.hosts[selection] {
            if controller.selectedViewController !== selected {
                controller.selectedViewController = selected
            }
        } else if let shown = coordinator.tab(of: controller.selectedViewController) {
            DispatchQueue.main.async { onSelect(shown) }
        }

        DispatchQueue.main.async { onUpdate(controller) }
    }

    static func equalWidthTitles(for tabs: [AppTab]) -> [AppTab: String] {
        let font = UIFont.systemFont(ofSize: 10, weight: .semibold)
        func width(_ text: String) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: font]).width
        }
        let hairSpace = "\u{200A}"
        let spaceWidth = width(hairSpace)
        let widest = tabs.map { width($0.title) }.max() ?? 0

        var titles: [AppTab: String] = [:]
        for tab in tabs {
            let total = Int(((widest - width(tab.title)) / spaceWidth).rounded())
            let leading = String(repeating: hairSpace, count: total / 2)
            let trailing = String(repeating: hairSpace, count: total - total / 2)
            titles[tab] = leading + tab.title + trailing
        }
        return titles
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelect: onSelect)
    }

    final class Coordinator: NSObject, UITabBarControllerDelegate {
        var hosts: [AppTab: UIHostingController<Page>] = [:]
        var onSelect: (AppTab) -> Void

        init(onSelect: @escaping (AppTab) -> Void) {
            self.onSelect = onSelect
        }

        func tab(of viewController: UIViewController?) -> AppTab? {
            hosts.first { $0.value === viewController }?.key
        }

        func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
            if let tab = tab(of: viewController) {
                onSelect(tab)
            }
        }
    }
}

final class CompactingTabBarController: UITabBarController {
    private static let platterMargin: CGFloat = 21
    private static let fullWidthCount = 5
    private static let compaction: CGFloat = 0.5

    private var frameObservations: [NSKeyValueObservation] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        let layer = tabBar.layer
        frameObservations = [
            layer.observe(\.bounds) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.compactTabBar() }
            },
            layer.observe(\.position) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.compactTabBar() }
            },
        ]
    }

    override func setViewControllers(_ viewControllers: [UIViewController]?, animated: Bool) {
        super.setViewControllers(viewControllers, animated: animated)
        view.setNeedsLayout()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        compactTabBar()
    }

    private func compactTabBar() {
        guard #available(iOS 26, *),
              isViewLoaded,
              traitCollection.userInterfaceIdiom == .phone,
              let count = viewControllers?.count, count > 0
        else { return }

        let container = view.bounds
        guard container.width > 0 else { return }
        var width = container.width
        if count < Self.fullWidthCount {
            let platter = container.width - 2 * Self.platterMargin
            let narrowed = platter * CGFloat(count) / (CGFloat(count) + Self.compaction)
            width = (narrowed + 2 * Self.platterMargin).rounded()
        }
        let x = ((container.width - width) / 2).rounded()
        var frame = tabBar.frame
        guard abs(frame.width - width) > 0.5 || abs(frame.minX - x) > 0.5 else { return }
        frame.origin.x = x
        frame.size.width = width
        tabBar.frame = frame
    }
}
