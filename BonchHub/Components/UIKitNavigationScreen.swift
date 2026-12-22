import SwiftUI
import UIKit

struct UIKitNavigationScreen<Screen: UIViewController>: UIViewControllerRepresentable {
    let makeScreen: () -> Screen

    init(_ makeScreen: @escaping () -> Screen) {
        self.makeScreen = makeScreen
    }

    func makeUIViewController(context: Context) -> NavigationItemForwardingController {
        NavigationItemForwardingController(screen: makeScreen())
    }

    func updateUIViewController(_ uiViewController: NavigationItemForwardingController, context: Context) {}
}

final class NavigationItemForwardingController: UIViewController {
    private let screen: UIViewController

    init(screen: UIViewController) {
        self.screen = screen
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        addChild(screen)
        screen.view.frame = view.bounds
        screen.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(screen.view)
        screen.didMove(toParent: self)
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        forwardNavigationItem()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        forwardNavigationItem()
    }

    func refreshForwardedNavigationItem() {
        forwardNavigationItem()
    }

    private func forwardNavigationItem() {
        guard let host = parent else { return }
        screen.loadViewIfNeeded()

        let source = screen.navigationItem
        let target = host.navigationItem
        target.title = source.title ?? screen.title
        if #available(iOS 26.0, *) {
            target.subtitle = source.subtitle
        }
        target.largeTitleDisplayMode = source.largeTitleDisplayMode
        target.rightBarButtonItems = source.rightBarButtonItems
        target.searchController = source.searchController
        target.hidesSearchBarWhenScrolling = source.hidesSearchBarWhenScrolling
        target.preferredSearchBarPlacement = source.preferredSearchBarPlacement

        if let scrollView = screen.contentScrollView(for: .top) {
            host.setContentScrollView(scrollView, for: .top)
        }
    }
}
