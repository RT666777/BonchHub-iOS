import Combine
import Foundation

@MainActor
final class TeacherChatConversation {
    let threadID: String
    let store: TeacherChatsStore
    private(set) var userId: String

    private(set) var thread: TeacherChatThread?

    private var observers: [() -> Void] = []

    var canReply: Bool {
        thread?.counterparty.recipientID != nil
    }

    var teacherID: TeacherProfile.ID? {
        thread?.counterparty.teacherID
    }

    private var threadsSubscription: AnyCancellable?
    private var isLiveUpdatesActive = false
    private var isLoadingDetails = false

    init(threadID: String, store: TeacherChatsStore, userId: String) {
        self.threadID = threadID
        self.store = store
        self.userId = userId
        self.thread = store.thread(id: threadID)

        threadsSubscription = store.$threads
            .sink { [weak self] threads in
                guard let self else { return }
                self.apply(thread: threads.first { $0.id == self.threadID })
            }
    }

    func observe(_ handler: @escaping () -> Void) {
        observers.append(handler)
    }

    func beginLiveUpdates() {
        guard !isLiveUpdatesActive else { return }
        isLiveUpdatesActive = true
        store.beginLiveUpdates(userId: userId)
        store.beginViewing(threadID: threadID)
        loadDetailsIfNeeded()
    }

    func endLiveUpdates() {
        guard isLiveUpdatesActive else { return }
        isLiveUpdatesActive = false
        store.endLiveUpdates()
        store.endViewing(threadID: threadID)
    }

    private func apply(thread: TeacherChatThread?) {
        self.thread = thread
        for observer in observers {
            observer()
        }
        if isLiveUpdatesActive {
            loadDetailsIfNeeded()
        }
    }

    private func loadDetailsIfNeeded() {
        guard !isLoadingDetails else { return }
        isLoadingDetails = true
        let store = store
        let threadID = threadID
        let userId = userId
        Task { [weak self] in
            await store.loadThreadDetails(threadID: threadID, userId: userId)
            self?.isLoadingDetails = false
        }
    }

    @discardableResult
    func send(
        text: String,
        attachments: [TeacherMessageUploadFile],
        onFailure: @escaping @MainActor (Error) -> Void
    ) -> Bool {
        guard canReply,
              let localID = store.enqueueOptimisticMessage(
                  threadID: threadID,
                  text: text,
                  attachments: attachments
              )
        else {
            return false
        }

        let store = store
        let threadID = threadID
        let userId = userId
        Task { @MainActor in
            do {
                try await store.send(threadID: threadID, userId: userId, text: text, attachments: attachments)
            } catch {
                store.removePending(threadID: threadID, itemID: localID)
                onFailure(error)
            }
        }
        return true
    }
}
