import Combine
import Foundation

@MainActor
final class TeacherChatsStore: ObservableObject {
    @Published private(set) var threads: [TeacherChatThread] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var recipients: [TeacherMessageRecipient]?
    @Published private(set) var totalUnreadCount = 0

    private let repository = TeacherChatsRepository()

    private var rawThreads: [TeacherChatThread] = []
    private var pendingByThread: [String: [TeacherChatMessageItem]] = [:]
    private var timelineAliases: [String: String] = [:]
    private var readMarks: TeacherChatReadMarks?
    private var viewingThreadIDs: [String: Int] = [:]

    private var hydratedUserID: String?
    private var refreshedUserID: String?
    private var needsAttachmentRefresh = false
    private var loadingDetailThreadIDs: Set<String> = []
    private var cacheHydrationTask: Task<Void, Never>?

    private var liveUpdateSubscribers = 0
    private var liveUpdatesUserID: String?
    private var updatesCancellable: AnyCancellable?
    private var quietRefreshTask: Task<Void, Never>?

    private static let mailboxResources: [LKResource] = [.messages, .sentMessages]

    func reset() {
        cacheHydrationTask?.cancel()
        cacheHydrationTask = nil
        stopLiveUpdates()
        liveUpdateSubscribers = 0

        applyState {
            rawThreads = []
            pendingByThread = [:]
            timelineAliases = [:]
            readMarks = nil
            recompute()
            recipients = nil
            isLoading = false
            errorMessage = nil
            hydratedUserID = nil
            refreshedUserID = nil
            needsAttachmentRefresh = false
            loadingDetailThreadIDs = []
        }
    }

    func thread(id: String) -> TeacherChatThread? {
        threads.first(where: { $0.id == id })
    }

    func prime(userId: String) {
        let cleanedUserID = userId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedUserID.isEmpty else { return }
        useReadMarks(of: cleanedUserID)
        guard hydratedUserID != cleanedUserID || threads.isEmpty else { return }

        if hydratedUserID != cleanedUserID {
            cacheHydrationTask?.cancel()
            cacheHydrationTask = nil
            hydratedUserID = nil
            refreshedUserID = nil
            loadingDetailThreadIDs = []
        }

        cacheHydrationTask = Task { [weak self] in
            guard let self else { return }
            await self.hydrateFromCacheIfNeeded(userId: cleanedUserID)
        }
    }

    func load(userId: String, forceRefresh: Bool = false) async {
        let cleanedUserID = userId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedUserID.isEmpty else {
            reset()
            return
        }
        useReadMarks(of: cleanedUserID)

        if hydratedUserID != cleanedUserID {
            cacheHydrationTask?.cancel()
            cacheHydrationTask = nil
            hydratedUserID = nil
            refreshedUserID = nil
            loadingDetailThreadIDs = []
        }

        if !forceRefresh,
           refreshedUserID == cleanedUserID,
           !threads.isEmpty {
            return
        }

        if isLoading {
            return
        }

        if hydratedUserID != cleanedUserID || threads.isEmpty {
            await hydrateFromCacheIfNeeded(userId: cleanedUserID)
        }

        if !forceRefresh,
           !threads.isEmpty,
           !needsAttachmentRefresh,
           await !LKUpdatesStore.shared.shouldReload(anyOf: Self.mailboxResources + [.recipients]) {
            applyState {
                hydratedUserID = cleanedUserID
                refreshedUserID = cleanedUserID
            }
            return
        }

        let shouldShowLoadingState = threads.isEmpty
        applyState {
            isLoading = shouldShowLoadingState
            errorMessage = nil
        }

        defer {
            if shouldShowLoadingState {
                applyState {
                    isLoading = false
                }
            }
        }

        let tickets = LKUpdatesStore.shared.beginLoad(of: Self.mailboxResources + [.recipients])

        do {
            let snapshot = try await repository.loadSnapshot(userId: cleanedUserID, forceRefresh: forceRefresh)
            LKUpdatesStore.shared.finishLoad(tickets)

            applyState {
                needsAttachmentRefresh = false
                rawThreads = snapshot.threads
                readMarks?.establishBaseline(with: rawThreads, isAuthoritative: true)
                readMarks?.save()
                recompute()
                setRecipients(snapshot.recipients)
                hydratedUserID = cleanedUserID
                refreshedUserID = cleanedUserID
            }
        } catch {
            if threads.isEmpty {
                applyState {
                    errorMessage = "Не удалось обновить сообщения преподавателей."
                }
            }
            print("[TeacherChatsStore] Failed to load messages: \(error)")
        }
    }

    func refreshAfterCompose(userId: String) async {
        await load(userId: userId, forceRefresh: true)
    }

    func beginLiveUpdates(userId: String) {
        let cleanedUserID = userId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedUserID.isEmpty else { return }

        if liveUpdatesUserID != cleanedUserID {
            stopLiveUpdates()
            liveUpdatesUserID = cleanedUserID
        }

        liveUpdateSubscribers += 1
        startLiveUpdatesIfNeeded()
    }

    func endLiveUpdates() {
        guard liveUpdateSubscribers > 0 else { return }
        liveUpdateSubscribers -= 1
        guard liveUpdateSubscribers == 0 else { return }
        stopLiveUpdates()
    }

    private func startLiveUpdatesIfNeeded() {
        guard updatesCancellable == nil, let liveUpdatesUserID else { return }

        LKUpdatesStore.shared.retainLive()

        updatesCancellable = LKUpdatesStore.shared.changes
            .filter { $0 == .messages || $0 == .sentMessages }
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, let userID = self.liveUpdatesUserID else { return }
                    await self.refreshQuietly(userId: userID)
                }
            }

        Task { [weak self] in
            let isStale = await LKUpdatesStore.shared.shouldReload(anyOf: Self.mailboxResources)
            guard let self else { return }
            guard self.needsAttachmentRefresh || isStale else { return }
            await self.refreshQuietly(userId: liveUpdatesUserID)
        }
    }

    private func stopLiveUpdates() {
        if updatesCancellable != nil {
            updatesCancellable = nil
            LKUpdatesStore.shared.releaseLive()
        }
        liveUpdatesUserID = nil
    }

    func refreshQuietly(userId: String) async {
        let cleanedUserID = userId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedUserID.isEmpty else { return }
        useReadMarks(of: cleanedUserID)
        guard !isLoading else { return }

        if let quietRefreshTask {
            await quietRefreshTask.value
            return
        }

        let repository = repository
        let tickets = LKUpdatesStore.shared.beginLoad(of: Self.mailboxResources)
        let task = Task { @MainActor [weak self] in
            do {
                let snapshot = try await repository.refreshMessages(userId: cleanedUserID)
                LKUpdatesStore.shared.finishLoad(tickets)
                guard let self else { return }
                self.applyState {
                    self.needsAttachmentRefresh = false
                    self.rawThreads = snapshot.threads
                    self.readMarks?.establishBaseline(with: self.rawThreads, isAuthoritative: true)
                    self.readMarks?.save()
                    self.recompute()
                    self.setRecipients(snapshot.recipients)
                    self.hydratedUserID = cleanedUserID
                    self.refreshedUserID = cleanedUserID
                    if !self.threads.isEmpty {
                        self.errorMessage = nil
                    }
                }
            } catch {
                print("[TeacherChatsStore] Quiet refresh failed: \(error)")
            }
        }

        quietRefreshTask = task
        await task.value
        quietRefreshTask = nil
    }

    func recipientID(forThreadID id: String) -> String? {
        thread(id: id)?.counterparty.recipientID
    }

    func canReply(toThreadID id: String) -> Bool {
        recipientID(forThreadID: id) != nil
    }

    func enqueueOptimisticMessage(
        threadID: String,
        text: String,
        attachments: [TeacherMessageUploadFile]
    ) -> String? {
        guard let thread = thread(id: threadID) else { return nil }
        guard let item = TeacherChatTimelineReducer.makeOptimisticMessage(
            thread: thread,
            text: text,
            attachments: attachments
        ) else {
            return nil
        }

        applyState {
            pendingByThread[threadID, default: []].append(item)
            recompute()
        }
        return item.id
    }

    func removePending(threadID: String, itemID: String) {
        applyState {
            guard var items = pendingByThread[threadID] else { return }
            items.removeAll { $0.id == itemID }
            pendingByThread[threadID] = items.isEmpty ? nil : items
            recompute()
        }
    }

    func send(
        threadID: String,
        userId: String,
        text: String,
        attachments: [TeacherMessageUploadFile]
    ) async throws {
        guard let recipientID = recipientID(forThreadID: threadID) else {
            throw TeacherChatSendError.missingRecipient
        }

        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty || !attachments.isEmpty else {
            throw TeacherChatSendError.emptyMessage
        }

        let title = TeacherChatTimelineReducer.deriveTitle(from: trimmedText, hasAttachments: !attachments.isEmpty)

        let response = try await repository.send(
            userId: userId,
            recipientID: recipientID,
            title: title,
            messageText: trimmedText,
            files: attachments
        )

        guard response.success else {
            throw TeacherChatSendError.serverRejected(message: response.message)
        }

        await load(userId: userId, forceRefresh: true)
    }

    private func recompute() {
        let result = TeacherChatTimelineReducer.reconcile(
            rawThreads: rawThreads,
            pendingByThread: pendingByThread
        )
        pendingByThread = result.pendingByThread
        timelineAliases.merge(result.confirmedTimelineIDs) { _, new in new }
        for write in result.cacheWrites {
            MessageCache.shared.cacheMessageDetail(
                id: write.messageID,
                content: write.content,
                markdown: "",
                box: write.box
            )
        }
        let overlaid = TeacherChatTimelineReducer.overlay(
            rawThreads: rawThreads,
            pendingByThread: pendingByThread,
            timelineAliases: timelineAliases
        )
        threads = applyingUnread(to: overlaid)
        let total = threads.reduce(0) { $0 + $1.unreadCount }
        if totalUnreadCount != total { totalUnreadCount = total }
    }

    func beginViewing(threadID: String) {
        viewingThreadIDs[threadID, default: 0] += 1
        applyState { recompute() }
    }

    func endViewing(threadID: String) {
        guard let count = viewingThreadIDs[threadID] else { return }
        viewingThreadIDs[threadID] = count > 1 ? count - 1 : nil
    }

    private func useReadMarks(of userID: String) {
        guard readMarks?.userID != userID else { return }
        readMarks = TeacherChatReadMarks.load(userID: userID)
    }

    private func applyingUnread(to threads: [TeacherChatThread]) -> [TeacherChatThread] {
        guard var marks = readMarks else {
            return threads.map { thread in
                var thread = thread
                thread.unreadCount = 0
                return thread
            }
        }

        let wasBaselinePending = marks.needsBaseline
        marks.establishBaseline(with: rawThreads)
        var changed = wasBaselinePending != marks.needsBaseline
        for thread in threads where viewingThreadIDs[thread.id] != nil {
            changed = marks.markRead(thread) || changed
        }
        if changed { marks.save() }
        readMarks = marks

        return threads.map { thread in
            var thread = thread
            thread.unreadCount = marks.needsBaseline
                ? 0
                : TeacherChatReadMarks.unreadCount(in: thread, seen: marks.seenInboxIDs)
            return thread
        }
    }

    func loadThreadDetails(threadID: String, userId: String) async {
        guard !loadingDetailThreadIDs.contains(threadID) else { return }
        guard let thread = thread(id: threadID) else { return }

        let missingItems = thread.messages.filter(\.needsRemoteDetail)
        guard !missingItems.isEmpty else { return }

        let cleanedUserID = userId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedUserID.isEmpty else { return }

        loadingDetailThreadIDs.insert(threadID)
        defer {
            loadingDetailThreadIDs.remove(threadID)
        }

        let repository = repository
        var iterator = missingItems.makeIterator()

        await withTaskGroup(of: TeacherChatDetailFetchResult.self) { group in
            func schedule(_ item: TeacherChatMessageItem) {
                let messageID = item.message.id
                let box = item.box

                group.addTask {
                    do {
                        let content = try await repository.fetchDetail(
                            userId: cleanedUserID,
                            messageId: messageID,
                            box: box
                        )
                        return TeacherChatDetailFetchResult(
                            threadID: threadID,
                            messageID: messageID,
                            box: box,
                            content: content
                        )
                    } catch {
                        print("[TeacherChatsStore] Failed to load detail for \(messageID): \(error)")
                        return TeacherChatDetailFetchResult(
                            threadID: threadID,
                            messageID: messageID,
                            box: box,
                            content: nil
                        )
                    }
                }
            }

            for _ in 0..<4 {
                guard let nextItem = iterator.next() else { break }
                schedule(nextItem)
            }

            while let result = await group.next() {
                refreshThread(
                    result.threadID,
                    messageID: result.messageID,
                    box: result.box,
                    content: result.content
                )

                if let nextItem = iterator.next() {
                    schedule(nextItem)
                }
            }
        }
    }

    private func refreshThread(_ threadID: String, messageID: String, box: MessageBox, content: String?) {
        applyState {
            rawThreads = rawThreads.map { thread in
                guard thread.id == threadID else { return thread }
                return thread.updatingMessageContent(
                    messageID: messageID,
                    box: box,
                    content: content
                )
            }
            recompute()
        }
    }

    private func hydrateFromCacheIfNeeded(userId: String) async {
        guard let snapshot = await repository.cachedSnapshot(userId: userId) else {
            return
        }

        guard !Task.isCancelled else { return }
        guard hydratedUserID != userId || threads.isEmpty else { return }

        applyState {
            rawThreads = snapshot.threads
            needsAttachmentRefresh = snapshot.needsAttachmentRefresh
            recompute()
            if recipients == nil {
                setRecipients(snapshot.recipients)
            }
            hydratedUserID = userId
        }
    }

    private func setRecipients(_ value: [TeacherMessageRecipient]) {
        if recipients != value { recipients = value }
    }

    private func applyState(_ updates: @MainActor () -> Void) {
        MainActor.assumeIsolated {
            updates()
        }
    }
}

enum TeacherChatSendError: LocalizedError {
    case missingRecipient
    case emptyMessage
    case serverRejected(message: String)

    var errorDescription: String? {
        switch self {
        case .missingRecipient:
            return "Этому преподавателю нельзя ответить из чата."
        case .emptyMessage:
            return "Введите сообщение или прикрепите файл."
        case let .serverRejected(message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Сервер отклонил сообщение." : trimmed
        }
    }
}

private struct TeacherChatDetailFetchResult {
    let threadID: String
    let messageID: String
    let box: MessageBox
    let content: String?
}
