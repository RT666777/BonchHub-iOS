import UIKit

@MainActor
enum TeacherChatPresentation {
    @discardableResult
    static func present(
        threadID: String,
        store: TeacherChatsStore,
        userId: String,
        from source: UIViewController,
        onDismiss: @escaping () -> Void = {}
    ) -> TelegramLikeChatNavigationController {
        let controller = TeacherChatHostingController(
            store: store,
            threadID: threadID,
            userId: userId
        )
        let navigationController = TelegramLikeChatNavigationController(rootViewController: controller)
        navigationController.onDismiss = onDismiss

        ChatOverlayPresenter.shared.present(navigationController, from: source, onDismiss: onDismiss)
        return navigationController
    }
}
