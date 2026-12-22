import UIKit

final class TeacherChatHostingController: UIViewController, ChatOverlayDismissAware {
    private let conversation: TeacherChatConversation
    private let screenController: TeacherChatScreenController
    private let headerChrome = ChatHeaderChrome()
    private var headerView: UserMessagingTelegramChatHeaderView { headerChrome.headerView }

    private struct HeaderContent: Equatable {
        let name: String
        let avatarURL: String?
    }

    private var currentHeaderContent: HeaderContent?

    init(store: TeacherChatsStore, threadID: String, userId: String) {
        conversation = TeacherChatConversation(threadID: threadID, store: store, userId: userId)
        screenController = TeacherChatScreenController(conversation: conversation)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var threadID: String { conversation.threadID }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = ChatPalette.chatBackground

        embedChatScreen(screenController)
        headerChrome.install(in: self, over: screenController)

        headerView.backButtonView.addTarget(self, action: #selector(handleClose), for: .touchUpInside)
        headerView.titleView.addTarget(self, action: #selector(handleOpenTeacherProfile), for: .touchUpInside)
        headerView.avatarButtonView.addTarget(self, action: #selector(handleOpenTeacherProfile), for: .touchUpInside)

        conversation.observe { [weak self] in
            self?.updateHeaderContent()
        }
        updateHeaderContent()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
        conversation.beginLiveUpdates()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        conversation.endLiveUpdates()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        headerChrome.layout()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        headerChrome.layout()
    }

    func prepareForOverlayDismissal() {
        UIView.performWithoutAnimation {
            view.endEditing(true)
        }
    }

    private func updateHeaderContent() {
        let thread = conversation.thread
        let content = HeaderContent(
            name: Self.trimmedNonEmpty(thread?.counterpartyName) ?? "Чат",
            avatarURL: Self.trimmedNonEmpty(thread?.avatarURL)
        )
        guard currentHeaderContent != content else { return }
        currentHeaderContent = content

        headerView.configure(
            title: content.name,
            subtitle: nil,
            emojiId: nil,
            name: content.name,
            avatarURL: content.avatarURL,
            colorSeed: content.name
        )
    }

    private static func trimmedNonEmpty(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    @objc
    private func handleOpenTeacherProfile() {
        guard let navigationController,
              let teacherID = conversation.teacherID,
              let messagingStore = UserProfilePresenter.shared.messagingStore
        else { return }

        if let existing = navigationController.topViewController as? TeacherChatProfileHostingController,
           existing.teacherID == teacherID {
            return
        }

        view.endEditing(true)

        let controller = TeacherChatProfileHostingController(
            teacherID: teacherID,
            threadID: conversation.threadID,
            chatsStore: conversation.store,
            messagingStore: messagingStore,
            onReturnToChat: { [weak self] in
                guard let self, let navigationController = self.navigationController else { return }
                navigationController.popToViewController(self, animated: true)
            }
        )
        controller.hidesBottomBarWhenPushed = true
        navigationController.pushViewController(controller, animated: true)
    }

    @objc
    private func handleClose() {
        UIView.performWithoutAnimation {
            view.endEditing(true)
        }
        if let navigationController = navigationController as? TelegramLikeChatNavigationController {
            ChatOverlayPresenter.shared.dismiss(navigationController, animated: true)
        } else {
            dismiss(animated: true)
        }
    }
}
