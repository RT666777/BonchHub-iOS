import UIKit

@MainActor
protocol ChatHeaderContentFading: AnyObject {
    var topEdgeCoveredHeight: CGFloat { get set }
}

extension ChatScreenController: ChatHeaderContentFading {}

@MainActor
final class ChatHeaderChrome {
    let headerView = UserMessagingTelegramChatHeaderView()
    private weak var host: UIViewController?
    private weak var content: ChatHeaderContentFading?

    func install(in host: UIViewController, over content: ChatHeaderContentFading) {
        self.host = host
        self.content = content

        host.additionalSafeAreaInsets.top = UserMessagingTelegramChatHeaderView.nominalBarHeight

        host.view.addSubview(headerView)

        if #available(iOS 17.0, *) {
            host.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (_: UIViewController, _) in
                self?.headerView.setNeedsLayout()
            }
        }
    }

    func layout() {
        guard let host else { return }
        let bounds = host.view.bounds

        let topInset = max(host.view.safeAreaInsets.top - host.additionalSafeAreaInsets.top, 0.0)
        headerView.topInset = topInset
        let headerHeight = topInset + UserMessagingTelegramChatHeaderView.nominalBarHeight
        headerView.frame = CGRect(x: 0.0, y: 0.0, width: bounds.width, height: headerHeight)

        content?.topEdgeCoveredHeight = headerHeight
    }
}

extension UIViewController {
    func embedChatScreen(_ child: UIViewController) {
        addChild(child)
        view.addSubview(child.view)
        child.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            child.view.topAnchor.constraint(equalTo: view.topAnchor),
            child.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            child.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            child.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        child.didMove(toParent: self)
    }
}
