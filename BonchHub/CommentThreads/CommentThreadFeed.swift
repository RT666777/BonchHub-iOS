import Foundation

@MainActor
final class CommentThreadFeed {
    enum State: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    private static let pageSize = 30
    private static let catchUpPageCap = 3

    let source: any CommentThreadSource
    private let blockedUserIDs: Set<String>
    private nonisolated let socket = UserMessagingWebSocketClient.shared
    private nonisolated let subscriberID = UUID()

    private var ledger = CommentThreadLedger()
    private var isSubscribed = false
    private var reactionRequestsInFlight: Set<Int> = []

    private(set) var state: State = .loading
    private(set) var isLoadingHistory = false

    private(set) var comments: [ThreadComment] = []

    var onChange: (() -> Void)?
    var onFailure: ((String) -> Void)?

    var canLoadHistory: Bool { ledger.hasMoreHistory && ledger.nextHistoryBeforeID != nil }

    init(source: any CommentThreadSource, blockedUserIDs: Set<String>) {
        self.source = source
        self.blockedUserIDs = blockedUserIDs
    }

    func start() {
        subscribeToTopic()
        Task { await source.refreshSubject() }
        Task { await loadFirstPage() }
    }

    nonisolated func stop() {
        socket.removeTopicSubscriber(id: subscriberID)
    }

    private func subscribeToTopic() {
        guard !isSubscribed, !DemoModeStore.isEnabled else { return }
        isSubscribed = true

        socket.registerTopicSubscriber(
            id: subscriberID,
            topics: [source.topic],
            handler: { [weak self] _, data in
                await self?.applyTopicFrame(data)
            },
            onResubscribed: { [weak self] in
                guard let self else { return }
                Task { await self.source.refreshSubject() }
                await self.catchUpAfterReconnect()
            }
        )
    }

    func loadFirstPage() async {
        state = .loading
        publish()

        do {
            let page = try await source.page(beforeID: nil, limit: Self.pageSize)
            ledger.reset(to: page)
            state = .loaded
            publish()
        } catch {
            guard let message = message(for: error) else { return }
            state = .failed(message)
            publish()
        }
    }

    func loadHistory() async {
        guard canLoadHistory, !isLoadingHistory, let beforeID = ledger.nextHistoryBeforeID else {
            return
        }
        isLoadingHistory = true
        defer { isLoadingHistory = false }

        do {
            let page = try await source.page(beforeID: beforeID, limit: Self.pageSize)
            ledger.prependHistory(page)
            publish()
        } catch {
        }
    }

    func catchUpAfterReconnect() async {
        guard state != .loading else { return }

        var collected: [ThreadComment] = []
        var beforeID: Int?
        var oldestPage: CommentThreadPage?

        for _ in 0..<Self.catchUpPageCap {
            guard let page = try? await source.page(beforeID: beforeID, limit: Self.pageSize) else {
                return
            }
            oldestPage = page
            collected = page.comments + collected

            if ledger.intersects(page.comments) || !page.hasMore {
                ledger.merge(collected)
                publish()
                return
            }
            guard let nextBeforeID = page.nextBeforeID else { break }
            beforeID = nextBeforeID
        }

        guard let oldestPage else { return }
        ledger.reset(
            to: CommentThreadPage(
                comments: collected,
                nextBeforeID: oldestPage.nextBeforeID,
                hasMore: oldestPage.hasMore
            )
        )
        publish()
    }

    private func applyTopicFrame(_ data: Data) {
        guard let event = source.event(
            fromTopicFrame: data,
            currentUserID: APIClient.shared.authenticatedUserId
        ) else {
            return
        }

        switch event {
        case let .created(comment, commentsCount):
            ledger.upsert(comment)
            source.commentsCountDidChange(commentsCount)
        case let .deleted(commentID, commentsCount):
            ledger.markDeleted(serverID: commentID)
            source.commentsCountDidChange(commentsCount)
        case let .reactions(commentID, reactions):
            ledger.applyBroadcastReactions(serverID: commentID, reactions: reactions)
        }
        publish()
    }

    func stagePhoto(_ prepared: PreparedPhoto) throws -> CommentPhotoDraft {
        let draft = try CommentPhotoDraft(prepared: prepared, uploader: source)
        draft.startUpload()
        return draft
    }

    func send(body: String, photo draft: CommentPhotoDraft?, isAnonymous: Bool) async {
        guard let authorUserID = APIClient.shared.authenticatedUserId else { return }

        let pending = ThreadComment.pending(
            threadID: source.threadID,
            clientCommentID: UUID().uuidString,
            authorUserID: authorUserID,
            body: body,
            isAnonymous: isAnonymous,
            photo: draft?.pendingPhoto
        )
        ledger.upsert(pending)
        publish()

        await confirm(pending, draft: draft)
    }

    private func confirm(_ pending: ThreadComment, draft: CommentPhotoDraft?) async {
        guard let clientCommentID = pending.clientCommentID else { return }

        do {
            let photoID = try await draft?.uploadedPhoto().photoID
            let created = try await source.create(
                body: pending.body,
                isAnonymous: pending.isAnonymous,
                clientCommentID: clientCommentID,
                photoID: photoID
            )
            let countCameFromRealtime = ledger.containsConfirmed(id: created.id)
            ledger.upsert(created)
            if !countCameFromRealtime {
                source.commentsCountDidChange((source.commentsCount ?? 0) + 1)
            }
            publish()
            draft?.removeTemporaryFile()
        } catch {
            ledger.removeIfPending(id: pending.id)
            publish()
            draft?.cancel()
            draft?.removeTemporaryFile()
            if let message = actionFailureMessage(for: error, hasPhoto: draft != nil) {
                onFailure?(message)
            }
        }
    }

    func toggleReaction(_ emoji: String, onCommentWithID rowID: String) {
        guard APIClient.shared.authenticatedUserId != nil,
              let comment = ledger.comments.first(where: { $0.id == rowID }),
              let serverID = comment.serverID,
              !comment.isDeleted else {
            return
        }
        let canonical = ChatReactionCatalog.canonical(emoji)
        let current = comment.reactions.isMineKnown ? comment.reactions.mine : nil
        let desired: String? = current == canonical ? nil : canonical

        ledger.beginReaction(serverID: serverID, desired: desired)
        publish()

        guard !reactionRequestsInFlight.contains(serverID) else { return }
        reactionRequestsInFlight.insert(serverID)
        Task { await self.syncReaction(serverID: serverID) }
    }

    private func syncReaction(serverID: Int) async {
        defer { reactionRequestsInFlight.remove(serverID) }

        while let desired = ledger.desiredReaction(serverID: serverID) {
            do {
                let update = try await source.setReaction(
                    commentID: serverID,
                    emoji: desired.map(ChatReactionCatalog.display(for:))
                )
                let isSettled = ledger.applyReactionResponse(serverID: serverID, reactions: update.reactions)
                publish()
                if isSettled { return }
            } catch {
                ledger.abandonReaction(serverID: serverID)
                publish()
                if let message = Self.reactionFailureMessage(for: error) {
                    onFailure?(message)
                }
                return
            }
        }
    }

    func delete(_ comment: ThreadComment) {
        guard let serverID = comment.serverID else { return }

        Task {
            do {
                let deletion = try await source.delete(commentID: serverID)
                ledger.markDeleted(serverID: deletion.commentID)
                source.commentsCountDidChange(deletion.commentsCount)
                publish()
            } catch {
                if let message = actionFailureMessage(for: error) {
                    onFailure?(message)
                }
            }
        }
    }

    private func publish() {
        comments = ledger.comments.filter { comment in
            guard let authorUserID = comment.authorUserID else { return true }
            return !blockedUserIDs.contains(authorUserID)
        }
        onChange?()
    }

    private func actionFailureMessage(for error: Error, hasPhoto: Bool = false) -> String? {
        guard !error.isShownAsRateLimitAlert else { return nil }
        if hasPhoto, (error as? APIClientError)?.statusCode == 409 {
            return "Фото больше недоступно. Выберите его ещё раз."
        }
        if hasPhoto, error is PhotoPreparation.Failure {
            return "Не удалось подготовить фото."
        }
        return message(for: error)
    }

    private static func reactionFailureMessage(for error: Error) -> String? {
        guard !error.isShownAsRateLimitAlert, !error.isCancellation else { return nil }
        if let status = (error as? APIClientError)?.statusCode, status == 404 || status == 409 {
            return nil
        }
        if (error as? APIClientError)?.statusCode == 401 {
            return "Войдите в аккаунт, чтобы ставить реакции."
        }
        return "Не удалось поставить реакцию. Проверьте подключение."
    }

    private func message(for error: Error) -> String? {
        if error.isCancellation {
            return nil
        }
        if let userFacing = error as? any UserFacingError, let description = userFacing.errorDescription {
            return description
        }
        if let apiError = error as? APIClientError {
            switch apiError.statusCode {
            case 401:
                return "Войдите в аккаунт, чтобы комментировать."
            case 403:
                return "Удалить можно только свой комментарий."
            case 404:
                return source.missingSubjectMessage
            default:
                return apiError.errorDescription ?? "Не удалось выполнить действие."
            }
        }
        return "Нет связи с сервером. Проверьте подключение."
    }
}
