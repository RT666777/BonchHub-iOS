import Combine
import UIKit

final class TeacherChatsFlowViewController: UIViewController {
    private let listController = TeacherChatsListViewController()

    private weak var store: TeacherChatsStore?
    private var userId = ""
    private weak var presentedChatNavigationController: TelegramLikeChatNavigationController?
    private var storeSubscription: AnyCancellable?
    private var letterRequestSubscription: AnyCancellable?

    var tabRootScrollView: UIScrollView? { listController.tabRootScrollView }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .clear

        addChild(listController)
        view.addSubview(listController.view)
        listController.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            listController.view.topAnchor.constraint(equalTo: view.topAnchor),
            listController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            listController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            listController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        listController.didMove(toParent: self)

        letterRequestSubscription = TeacherLetterRequest.shared.$pending
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.openRequestedLetterIfPossible() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        openRequestedLetterIfPossible()
    }

    private func openRequestedLetterIfPossible() {
        guard let store, let request = TeacherLetterRequest.shared.pending else { return }
        guard let thread = store.threads.first(where: { thread in
            thread.messages.contains { $0.message.id == request.letterID && $0.box.rawValue == request.box }
        }) else { return }
        TeacherLetterRequest.shared.clear()
        guard presentedChatNavigationController == nil else { return }
        presentChat(thread)
    }

    func update(store: TeacherChatsStore, userId: String) {
        if self.store !== store {
            storeSubscription = store.$threads
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.reloadList() }
        }
        self.store = store
        self.userId = userId
        reloadList()
    }

    private func reloadList() {
        guard let store else { return }
        openRequestedLetterIfPossible()
        listController.update(
            threads: store.threads,
            isLoading: store.isLoading,
            errorMessage: store.errorMessage,
            onSelectThread: { [weak self] thread in
                self?.presentChat(thread)
            },
            onRefresh: { [weak self] in
                guard let self, let store = self.store else { return }
                await store.load(userId: self.userId, forceRefresh: true)
            }
        )
    }

    private func presentChat(_ thread: TeacherChatThread) {
        guard presentedChatNavigationController == nil, let store else { return }

        presentedChatNavigationController = TeacherChatPresentation.present(
            threadID: thread.id,
            store: store,
            userId: userId,
            from: self
        ) { [weak self] in
            self?.presentedChatNavigationController = nil
        }
    }
}

@MainActor
final class TeacherLetterRequest: ObservableObject {
    struct Pending: Equatable {
        let letterID: String
        let box: String
        let requestedAt: Date
    }

    static let shared = TeacherLetterRequest()

    @Published private(set) var pending: Pending?
    private var expiryTask: Task<Void, Never>?

    private static let lifetime: Duration = .seconds(8)

    func request(letterID: String, box: String) {
        pending = Pending(letterID: letterID, box: box, requestedAt: Date())
        expiryTask?.cancel()
        expiryTask = Task { [weak self] in
            try? await Task.sleep(for: Self.lifetime)
            guard !Task.isCancelled else { return }
            self?.clear()
        }
    }

    func clear() {
        expiryTask?.cancel()
        expiryTask = nil
        pending = nil
    }
}
