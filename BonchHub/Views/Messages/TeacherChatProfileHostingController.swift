import SwiftUI
import UIKit

struct TeacherChatReturnAction {
    let threadID: String
    let perform: () -> Void
}

private struct TeacherChatReturnKey: EnvironmentKey {
    static let defaultValue: TeacherChatReturnAction? = nil
}

extension EnvironmentValues {
    var teacherChatReturn: TeacherChatReturnAction? {
        get { self[TeacherChatReturnKey.self] }
        set { self[TeacherChatReturnKey.self] = newValue }
    }
}

final class TeacherChatProfileHostingController: UIViewController {
    let teacherID: TeacherProfile.ID

    private let profileController: UIHostingController<AnyView>
    private let contentNavigationController: UINavigationController

    init(
        teacherID: TeacherProfile.ID,
        threadID: String,
        chatsStore: TeacherChatsStore,
        messagingStore: UserMessagingStore,
        onReturnToChat: @escaping () -> Void
    ) {
        self.teacherID = teacherID
        profileController = UIHostingController(
            rootView: AnyView(
                LinkedTeacherDetailView(teacherID: teacherID)
                    .environmentObject(messagingStore)
                    .environmentObject(chatsStore)
                    .environment(
                        \.teacherChatReturn,
                        TeacherChatReturnAction(threadID: threadID, perform: onReturnToChat)
                    )
            )
        )
        contentNavigationController = UINavigationController(rootViewController: profileController)
        super.init(nibName: nil, bundle: nil)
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
        profileController.navigationItem.leftBarButtonItem = backItem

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
}
