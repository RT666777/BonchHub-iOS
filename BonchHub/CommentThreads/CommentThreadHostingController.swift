import Combine
import SwiftUI
import UIKit

final class CommentThreadHostingController: UIViewController, ChatOverlayDismissAware {
    private let source: any CommentThreadSource

    private let commentsController: CommentThreadViewController
    private let headerChrome = ChatHeaderChrome()
    private var headerView: UserMessagingTelegramChatHeaderView { headerChrome.headerView }
    private var subjectSubscription: AnyCancellable?

    init(source: any CommentThreadSource, blockedUserIDs: Set<String>) {
        self.source = source
        self.commentsController = CommentThreadViewController(
            feed: CommentThreadFeed(source: source, blockedUserIDs: blockedUserIDs)
        )
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = ChatPalette.chatBackground

        embedChatScreen(commentsController)
        headerChrome.install(in: self, over: commentsController)

        headerView.backButtonView.addTarget(self, action: #selector(handleClose), for: .touchUpInside)

        subjectSubscription = source.subjectChanges
            .sink { [weak self] in self?.updateHeaderContent() }
        updateHeaderContent()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        headerChrome.layout()
    }

    func prepareForOverlayDismissal() {
        UIView.performWithoutAnimation {
            view.endEditing(true)
        }
    }

    private func updateHeaderContent() {
        let header = source.header
        headerView.configure(
            title: header.title,
            subtitle: subtitle(for: source.commentsCount ?? 0, empty: header.emptySubtitle),
            emojiId: nil,
            name: header.name,
            avatarURL: header.avatarURL,
            colorSeed: header.name
        )
    }

    private func subtitle(for count: Int, empty: String) -> String {
        count > 0 ? CommentsCountPhrase.text(for: count) : empty
    }

    @objc
    private func handleClose() {
        if let navigationController, navigationController.viewControllers.first !== self {
            navigationController.popViewController(animated: true)
        } else if let navigationController = navigationController as? TelegramLikeChatNavigationController {
            ChatOverlayPresenter.shared.dismiss(navigationController, animated: true)
        } else {
            dismiss(animated: true)
        }
    }
}

enum CommentThreadPresenter {
    @MainActor
    static func present(
        source: any CommentThreadSource,
        blockedUserIDs: Set<String>,
        from sourceViewController: UIViewController
    ) {
        let controller = CommentThreadHostingController(source: source, blockedUserIDs: blockedUserIDs)
        if let overlayNavigation = ChatOverlayPresenter.shared.presentedNavigationController,
           let window = sourceViewController.view.window,
           window === overlayNavigation.view.window {
            overlayNavigation.pushViewController(controller, animated: true)
            return
        }
        let navigationController = TelegramLikeChatNavigationController(rootViewController: controller)
        ChatOverlayPresenter.shared.present(navigationController, from: sourceViewController) {}
    }
}

struct CommentThreadPresentationBridge: UIViewControllerRepresentable {
    final class Handle {
        fileprivate weak var host: UIViewController?

        @MainActor
        @discardableResult
        func present(source: @autoclosure () -> any CommentThreadSource, blockedUserIDs: Set<String>) -> Bool {
            guard let host, host.view.window != nil else { return false }
            CommentThreadPresenter.present(source: source(), blockedUserIDs: blockedUserIDs, from: host)
            return true
        }
    }

    let handle: Handle

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.isUserInteractionEnabled = false
        controller.view.backgroundColor = .clear
        handle.host = controller
        return controller
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        handle.host = uiViewController
    }
}
