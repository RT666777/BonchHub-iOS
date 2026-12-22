import SwiftUI
import UIKit
import Combine

final class GroupInfoHostingController: UIViewController {
    let chatId: Int
    private let actions: GroupInfoActions
    private let contentController: UIHostingController<AnyView>
    private let contentNavigationController: UINavigationController

    init(store: UserMessagingStore, chatId: Int) {
        self.chatId = chatId
        let actions = GroupInfoActions(store: store, chatId: chatId)
        self.actions = actions
        contentController = UIHostingController(
            rootView: AnyView(
                GroupInfoView(store: store, actions: actions) { peer in
                    GroupInfoHostingController.openProfile(of: peer, store: store)
                }
            )
        )
        contentNavigationController = UINavigationController(rootViewController: contentController)
        super.init(nibName: nil, bundle: nil)
        hidesBottomBarWhenPushed = true
        actions.onLeft = { [weak self] in self?.closeAfterLeaving() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var childForStatusBarStyle: UIViewController? {
        contentNavigationController
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground

        let backItem = UIBarButtonItem(
            image: UIImage(systemName: "chevron.backward"),
            primaryAction: UIAction { [weak self] _ in self?.close() }
        )
        backItem.accessibilityLabel = "Назад"
        contentController.navigationItem.leftBarButtonItem = backItem

        contentNavigationController.additionalSafeAreaInsets.top = UserMessagingTelegramChatHeaderView.buttonRowInset
        addChild(contentNavigationController)
        view.addSubview(contentNavigationController.view)
        contentNavigationController.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            contentNavigationController.view.topAnchor.constraint(equalTo: view.topAnchor),
            contentNavigationController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            contentNavigationController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            contentNavigationController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        contentNavigationController.didMove(toParent: self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
    }

    private func close() {
        if let navigationController, navigationController.viewControllers.count > 1 {
            navigationController.popViewController(animated: true)
        } else if let navigationController = navigationController as? TelegramLikeChatNavigationController {
            ChatOverlayPresenter.shared.dismiss(navigationController, animated: true)
        } else {
            dismiss(animated: true)
        }
    }

    private func closeAfterLeaving() {
        if let navigationController = navigationController as? TelegramLikeChatNavigationController {
            ChatOverlayPresenter.shared.dismiss(navigationController, animated: true)
        } else {
            close()
        }
    }

    private static func openProfile(of peer: UserChatPeer, store: UserMessagingStore) {
        if let profile = store.publicProfilesByUserId[peer.userId] {
            UserProfilePresenter.shared.open(profile: profile)
        } else {
            UserProfilePresenter.shared.open(userID: peer.userId)
        }
    }
}

extension UserMessagingChatHostingController {
    func presentGroupInfo(chatId: Int, store: UserMessagingStore) {
        guard let navigationController else { return }
        if navigationController.viewControllers.contains(where: { ($0 as? GroupInfoHostingController)?.chatId == chatId }) {
            return
        }
        navigationController.pushViewController(GroupInfoHostingController(store: store, chatId: chatId), animated: true)
    }
}

enum GroupCreatePresenter {
    @MainActor
    static func present(
        from source: UIViewController,
        store: UserMessagingStore,
        onCreated: @escaping (UserMessagingRoute) -> Void
    ) {
        weak var hostingRef: UIViewController?
        let model = GroupCreateFlowModel(store: store) { route in
            hostingRef?.dismiss(animated: true) {
                onCreated(route)
            }
        }
        let hosting = UIHostingController(
            rootView: GroupCreateFlowView(model: model, onCancel: {
                hostingRef?.dismiss(animated: true)
            })
        )
        hostingRef = hosting
        if let sheet = hosting.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = false
        }
        source.present(hosting, animated: true)
    }
}
