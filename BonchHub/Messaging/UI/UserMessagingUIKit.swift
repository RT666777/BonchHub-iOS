import SwiftUI
import UIKit

final class UserMessagingChatViewController: ChatScreenController<UserMessagingTimelineItem> {
    private enum Layout {
        static let maxInitialUnreadBoundaryFetchAttempts = 8
        static let bottomPreservationTolerance: CGFloat = 120
        static let navigationHighlightDuration: TimeInterval = TimelineScrollPhysics.systemSpringSettlingDuration + 0.7
    }

    private struct StoredScrollPosition {
        let localMessageId: String?
        let serverMessageId: Int?
        let relativeOffset: CGFloat
        let distanceFromBottom: CGFloat
        let isAtBottom: Bool
    }

    private enum InitialChatOpenTarget {
        case focused(serverMessageId: Int)
        case unread(localMessageId: String, serverMessageId: Int?)
        case restored(StoredScrollPosition)
        case bottom
    }

    private static var storedScrollPositionsByChatId: [Int: StoredScrollPosition] = [:]

    private var store: UserMessagingStore?
    private var route: UserMessagingRoute?

    private let loadingHeaderView = UserMessagingLoadingHeaderView()

    private var currentChatId: Int?
    private var isLoadingMore = false
    private var canLoadMore = false
    private var hasRequestedLoadMore = false
    private var pendingInitialChatOpenTarget: InitialChatOpenTarget?
    private var pendingInitialHistoryLoadAttempts = 0
    private var isWaitingForInitialHistoryLoad = false
    private var hasResolvedInitialChatOpenTarget = false
    private var hasCapturedDismissalScrollPosition = false
    private var pendingFocusMessageId: Int?
    private var focusedRowIDAwaitingFlash: String?
    private var hasAppeared = false

    private var draftText = "" {
        didSet { TextDrafts.save(draftText, for: draftKey) }
    }
    private var draftKey: TextDrafts.Key?
    private var editingMessage: UserMessage?
    private var editingText = ""
    private var replyTarget: UserMessage?
    private var canComposeMessages = true
    private var highlightedRowID: String?
    private var highlightClearWorkItem: DispatchWorkItem?
    private var currentUserId: String? { APIClient.shared.authenticatedUserId }
    var onOpenMemberProfile: ((String) -> Void)?
    private let photoPicker = PhotoAttachmentPicker()
    private weak var photoPreview: ChatPhotoSendPreviewController?

    override func viewDidLoad() {
        super.viewDidLoad()

        listView.headerView = loadingHeaderView

        composerAccessoryPanel.onClose = { [weak self] in
            self?.dismissComposerAccessory()
        }
        composerAccessoryPanel.onTap = { [weak self] in
            self?.revealComposerAccessoryTarget()
        }

        composerView.onTextChanged = { [weak self] text in
            self?.handleComposerTextChanged(text)
        }
        configurePhotoAttachments()

        if store != nil, route != nil {
            updateState()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if !hasCapturedDismissalScrollPosition {
            preserveCurrentScrollPosition()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasCapturedDismissalScrollPosition = false
        hasAppeared = true
        flashFocusedRowIfReady()
    }

    func focusMessage(serverMessageId: Int) {
        if hasResolvedInitialChatOpenTarget {
            revealMessage(serverMessageId: serverMessageId)
            return
        }
        pendingFocusMessageId = serverMessageId
        if pendingInitialChatOpenTarget != nil {
            pendingInitialChatOpenTarget = .focused(serverMessageId: serverMessageId)
        }
        if isViewLoaded {
            updateState()
        }
    }

    private func flashFocusedRowIfReady() {
        guard hasAppeared, let id = focusedRowIDAwaitingFlash else { return }
        focusedRowIDAwaitingFlash = nil
        setHighlightedRow(id)
    }

    func setup(store: UserMessagingStore, route: UserMessagingRoute) {
        let nextChatId = store.chat(for: route)?.id ?? store.draftChatsByPeerUserId[route.peerUserId]?.localChatId
        if let currentChatId = self.currentChatId, currentChatId != nextChatId {
            preserveCurrentScrollPosition(for: currentChatId)
        }
        let previousPeerUserId = self.route?.peerUserId
        self.store = store
        self.route = route
        if previousPeerUserId != route.peerUserId {
            restoreDraft(forPeerUserId: route.peerUserId)
        }
        if isViewLoaded {
            updateState()
        }
    }

    private func restoreDraft(forPeerUserId peerUserId: String) {
        draftKey = nil
        draftText = ""
        draftKey = TextDrafts.key("chat.\(peerUserId)")
        draftText = TextDrafts.text(for: draftKey)
        guard editingMessage == nil else { return }
        composerView.textView.text = draftText
        composerView.updateUITextState()
    }

    func prepareForDismissal() {
        preserveCurrentScrollPosition()
        hasCapturedDismissalScrollPosition = true
    }

    func updateState() {
        guard let store = store, let route else { return }

        let effectiveChatId = store.chat(for: route)?.id ?? store.draftChatsByPeerUserId[route.peerUserId]?.localChatId
        let messages = store.messages(for: route)
        let canSendMessages = store.canSendMessages(to: route.peerUserId)
        let peer = store.peer(for: route) ?? route.initialPeer
        let peerName = peer?.displayName ?? ""
        let chat = store.chat(for: route)
        let currentUserId = self.currentUserId
        let newItems: [UserMessagingTimelineItem]
        if let chat, chat.isGroup {
            newItems = Self.groupTimelineItems(
                chat: chat,
                messages: messages,
                store: store,
                currentUserId: currentUserId
            )
        } else {
            newItems = UserMessagingTimelineBuilder.makeItems(
                messages: messages,
                pendingOperations: store.pendingOperations,
                currentUserId: currentUserId,
                authorName: { userId in userId == currentUserId ? "Вы" : peerName },
                reactor: { userId in
                    let member = chat?.member(withId: userId)
                        ?? (userId == peer?.userId ? peer : nil)
                    return ChatReactionPeer(
                        id: userId,
                        name: member?.displayName ?? (userId == currentUserId ? "Вы" : peerName),
                        avatarURL: member?.avatarURL
                    )
                }
            )
        }
        let pagination = effectiveChatId.flatMap { store.paginationByChat[$0] } ?? .empty

        if currentChatId != effectiveChatId {
            pendingInitialChatOpenTarget = nil
            pendingInitialHistoryLoadAttempts = 0
            isWaitingForInitialHistoryLoad = false
            hasResolvedInitialChatOpenTarget = false
            cancelPreservedHistoryAnchor()
        }
        currentChatId = effectiveChatId

        isLoadingMore = pagination.isLoadingMore
        canLoadMore = !pagination.reachedHistoryEnd
        if !isLoadingMore {
            hasRequestedLoadMore = false
            isWaitingForInitialHistoryLoad = false
        }

        let wasChatAlreadyOpen = hasResolvedInitialChatOpenTarget

        loadingHeaderView.setActive(isLoadingMore)
        applyTimeline(items: newItems, isScreenSettled: wasChatAlreadyOpen)

        if canComposeMessages != canSendMessages {
            canComposeMessages = canSendMessages
            listView.reconfigureMountedRows()
            if !canSendMessages {
                cancelReply()
            }
        }
        composerView.setInteractionEnabled(canSendMessages)
        composerView.apply(
            text: editingMessage != nil ? editingText : draftText,
            placeholder: chat?.isGroup == true ? "Сообщение" : store.composerPlaceholder(for: route),
            isEditing: editingMessage != nil
        )
    }

    private static func groupTimelineItems(
        chat: UserChat,
        messages: [UserMessage],
        store: UserMessagingStore,
        currentUserId: String?
    ) -> [UserMessagingTimelineItem] {
        func name(_ userId: String) -> String? {
            userId == currentUserId ? "Вы" : store.memberDisplayName(userId, in: chat)
        }
        return UserMessagingTimelineBuilder.makeItems(
            messages: messages,
            pendingOperations: store.pendingOperations,
            currentUserId: currentUserId,
            authorName: { name($0) ?? "Участник" },
            reactor: { userId in
                let peer = store.memberPeer(userId, in: chat)
                return ChatReactionPeer(
                    id: userId,
                    name: peer?.displayName ?? name(userId) ?? "Участник",
                    avatarURL: peer?.avatarURL
                )
            },
            group: UserMessagingTimelineGroupContext(
                sender: { userId in
                    let peer = store.memberPeer(userId, in: chat)
                    return UserMessagingTimelineSender(
                        userId: userId,
                        name: peer?.displayName ?? "Участник",
                        avatarURL: peer?.avatarURL
                    )
                },
                serviceText: { message in
                    store.serviceText(for: message, in: chat) ?? message.previewText
                }
            )
        )
    }

    override func timelineRowKind(for item: UserMessagingTimelineItem) -> String {
        switch item {
        case .dateHeader:
            return ChatDateHeaderRowView.kind
        case .message:
            return ChatMessageRowView.kind
        case .service:
            return ChatServiceMessageRowView.kind
        }
    }

    override func timelineMakeRowView(kind: String) -> TimelineRowView {
        if kind == ChatDateHeaderRowView.kind {
            return ChatDateHeaderRowView()
        }
        if kind == ChatServiceMessageRowView.kind {
            return ChatServiceMessageRowView()
        }
        return ChatMessageRowView()
    }

    override func timelineConfigureRowView(
        _ view: TimelineRowView,
        item: UserMessagingTimelineItem,
        width: CGFloat
    ) {
        switch item {
        case let .dateHeader(_, title):
            (view as? ChatDateHeaderRowView)?.configure(title: title)
        case let .message(messageItem):
            guard let rowView = view as? ChatMessageRowView else { return }
            rowView.mediaImageProvider = ImageCacheService.shared
            rowView.configure(
                with: ChatBubbleViewModel(userItem: messageItem, canReact: canReact(to: messageItem.message)),
                maxBubbleWidth: ChatMessageRowView.maximumBubbleWidth(
                    forAvailableWidth: width,
                    reservesAvatarLane: messageItem.groupSender != nil
                )
            )
            rowView.setAvatarLane(messageItem.groupSender.map { groupSender in
                guard groupSender.showsAvatar else { return .empty }
                return .avatar(
                    name: groupSender.sender.name,
                    avatarURL: groupSender.sender.avatarURL,
                    colorSeed: groupSender.sender.name
                )
            })
            if presentation == .interactive, let sender = messageItem.groupSender?.sender {
                rowView.onAvatarTap = { [weak self] in
                    self?.onOpenMemberProfile?(sender.userId)
                }
            } else {
                rowView.onAvatarTap = nil
            }
            let message = messageItem.message
            let rowID = messageItem.id
            if presentation == .interactive {
                rowView.onLongPress = { [weak self, weak rowView] in
                    guard let self, let rowView else { return }
                    self.presentContextMenu(for: rowView)
                }
                rowView.accessibilityCustomActions = [
                    UIAccessibilityCustomAction(name: "Реакции и действия") { [weak self, weak rowView] _ in
                        guard let self, let rowView else { return false }
                        self.presentContextMenu(for: rowView)
                        return true
                    }
                ]
            } else {
                rowView.onLongPress = nil
                rowView.accessibilityCustomActions = nil
            }
            if canReact(to: message) {
                rowView.onReactionTap = { [weak self] key in
                    UISelectionFeedbackGenerator().selectionChanged()
                    self?.toggleReaction(key, inRowWithID: rowID)
                }
                rowView.onDoubleTap = { [weak self] in
                    self?.toggleReaction(ChatReactionCatalog.doubleTap, inRowWithID: rowID)
                }
            } else {
                rowView.onReactionTap = nil
                rowView.onDoubleTap = nil
            }
            rowView.canSwipeToReply = canReply(to: message)
            rowView.onSwipeToReply = { [weak self] in
                self?.beginReply(to: message)
            }
            rowView.onReplyTap = presentation == .preview ? nil : messageItem.reply.map { reply in
                { [weak self] in self?.revealMessage(serverMessageId: reply.messageId) }
            }
            rowView.onMediaTap = presentation == .preview ? nil : { [weak self, weak rowView] index in
                guard let self, let rowView else { return }
                self.openPhotos(inRowWithID: rowID, startingAt: index, rowView: rowView)
            }
            rowView.setNavigationHighlight(highlightedRowID == messageItem.id, animated: false)
        case let .service(serviceItem):
            (view as? ChatServiceMessageRowView)?.configure(
                text: serviceItem.text,
                photo: serviceItem.photo.map { ChatBubbleThumbnail(url: $0.previewURL, placeholder: $0.placeholder) },
                imageProvider: ImageCacheService.shared
            )
        }
    }

    override func timelineRowHeight(for item: UserMessagingTimelineItem, width: CGFloat) -> CGFloat {
        UserMessagingTimelineGeometry.height(for: item, availableWidth: width)
    }

    override func animateOrdinaryRowAppearance(
        _ view: TimelineRowView,
        item: UserMessagingTimelineItem,
        remaining: CFTimeInterval
    ) {
        switch item {
        case .dateHeader:
            (view as? ChatDateHeaderRowView)?.animateAppearance(duration: remaining)
        case .message:
            (view as? ChatMessageRowView)?.animateAppearance(duration: remaining)
        case .service:
            (view as? ChatServiceMessageRowView)?.animateAppearance(duration: remaining)
        }
    }

    override var timelineHeaderHeight: CGFloat {
        isLoadingMore ? UserMessagingLoadingHeaderView.height : 0.0
    }

    override var canLoadMoreHistory: Bool {
        canLoadMore && !isLoadingMore && !hasRequestedLoadMore
    }

    override func loadMoreHistory() {
        hasRequestedLoadMore = true
        guard let store, let route else { return }
        Task {
            await store.loadOlderMessages(route: route)
        }
    }

    override func isOutgoingRow(_ item: UserMessagingTimelineItem) -> Bool {
        guard case let .message(messageItem) = item else { return false }
        return messageItem.isOutgoing
    }

    override func resolveAnchor(items: [UserMessagingTimelineItem]) -> TimelineAnchor {
        guard let store, let route else { return .auto }
        let effectiveChatId = store.chat(for: route)?.id ?? store.draftChatsByPeerUserId[route.peerUserId]?.localChatId
        return resolveChatAnchor(
            items: items,
            messages: store.messages(for: route),
            chatId: effectiveChatId,
            unreadCount: store.chat(for: route)?.unreadCount ?? 0,
            pagination: effectiveChatId.flatMap { store.paginationByChat[$0] } ?? .empty
        )
    }

    private func resolveChatAnchor(
        items: [UserMessagingTimelineItem],
        messages: [UserMessage],
        chatId: Int?,
        unreadCount: Int,
        pagination: UserChatPaginationState
    ) -> TimelineAnchor {
        if !hasResolvedInitialChatOpenTarget {
            if pendingInitialChatOpenTarget == nil {
                let hasStoredPosition = chatId.flatMap { Self.storedScrollPositionsByChatId[$0] } != nil
                if !hasStoredPosition,
                   shouldDeferInitialChatOpenTargetResolution(
                        messages: messages,
                        unreadCount: unreadCount,
                        pagination: pagination
                   ) {
                    maybeRequestHistoryForUnreadBoundary(
                        messages: messages,
                        unreadCount: unreadCount,
                        pagination: pagination
                    )
                    return .pinToBottom
                }
                pendingInitialChatOpenTarget = initialChatOpenTarget(
                    chatId: chatId,
                    messages: messages,
                    unreadCount: unreadCount
                )
            }

            if let target = pendingInitialChatOpenTarget {
                if let anchor = anchor(for: target, in: items) {
                    pendingInitialChatOpenTarget = nil
                    hasResolvedInitialChatOpenTarget = true
                    return anchor
                }
                if isWaitingForInitialHistoryLoad || isLoadingMore {
                    return .pinToBottom
                }
                if requestAdditionalHistoryForInitialTargetIfNeeded() {
                    return .pinToBottom
                }
                pendingFocusMessageId = nil
                pendingInitialChatOpenTarget = nil
                hasResolvedInitialChatOpenTarget = true
                return .pinToBottom
            }
        }

        return .auto
    }

    private func anchor(
        for target: InitialChatOpenTarget,
        in items: [UserMessagingTimelineItem]
    ) -> TimelineAnchor? {
        switch target {
        case .bottom:
            return .pinToBottom

        case let .focused(serverMessageId):
            guard let row = items.firstIndex(where: { item in
                guard case let .message(messageItem) = item else { return false }
                return messageItem.message.messageId == serverMessageId
            }) else {
                return nil
            }
            pendingFocusMessageId = nil
            focusedRowIDAwaitingFlash = items[row].id
            DispatchQueue.main.async { [weak self] in self?.flashFocusedRowIfReady() }
            return .item(id: items[row].id, alignment: .center)

        case let .unread(localMessageId, serverMessageId):
            guard let row = rowForMessage(
                localMessageId: localMessageId,
                serverMessageId: serverMessageId,
                in: items
            ) else {
                return nil
            }
            if row <= 1 && canLoadMore {
                return nil
            }
            return .item(id: items[row].id, alignment: .top)

        case let .restored(position):
            guard let localMessageId = position.localMessageId,
                  let row = rowForMessage(
                    localMessageId: localMessageId,
                    serverMessageId: position.serverMessageId,
                    in: items
                  ) else {
                return nil
            }
            return .content(
                TimelineVisibleAnchor(
                    id: items[row].id,
                    contentDelta: position.relativeOffset
                )
            )
        }
    }

    private func cancelEditing() {
        editingMessage = nil
        editingText = ""
        composerView.hasAttachment = false
        composerView.textView.text = draftText
        composerView.updateUITextState()
        composerView.textView.resignFirstResponder()
        hideComposerAccessory(animated: true)
    }

    private func beginEditing(message: UserMessage) {
        replyTarget = nil
        if editingMessage == nil {
            draftText = composerView.textView.text ?? ""
        }
        editingMessage = message
        editingText = message.body ?? ""
        composerView.hasAttachment = message.hasPhotos

        focusComposer { [weak self] in
            guard let self, self.editingMessage?.localId == message.localId else { return }
            self.showComposerAccessory(
                ChatComposerAccessoryContent(
                    kind: .edit,
                    title: message.hasPhotos ? "Редактирование подписи" : "Редактирование",
                    text: Self.accessoryPreview(for: message),
                    thumbnail: self.accessoryThumbnail(for: message)
                ),
                animated: true
            )
            self.composerView.textView.text = self.editingText
            self.composerView.updateUITextState()
        }
    }

    private func canReply(to message: UserMessage) -> Bool {
        presentation == .interactive && canComposeMessages && editingMessage == nil && message.canBeRepliedTo
    }

    private func authorName(of message: UserMessage) -> String {
        if message.senderUserId == currentUserId { return "Вы" }
        if let store, let route, let chat = store.chat(for: route), chat.isGroup {
            return store.memberDisplayName(message.senderUserId, in: chat) ?? "Участник"
        }
        let peer = route.flatMap { store?.peer(for: $0) } ?? route?.initialPeer
        return peer?.displayName ?? "Пользователь"
    }

    private func beginReply(to message: UserMessage) {
        guard canReply(to: message) else { return }
        replyTarget = message
        focusComposer { [weak self] in
            guard let self, self.replyTarget?.localId == message.localId else { return }
            self.showComposerAccessory(
                ChatComposerAccessoryContent(
                    kind: .reply,
                    title: self.authorName(of: message),
                    text: Self.accessoryPreview(for: message),
                    thumbnail: self.accessoryThumbnail(for: message)
                ),
                animated: true
            )
        }
    }

    private func focusComposer(then: @escaping () -> Void) {
        let textView = composerView.textView
        guard !textView.isFirstResponder else {
            then()
            return
        }
        textView.becomeFirstResponder()
        NextDisplayFrame.perform(then)
    }

    private func cancelReply() {
        guard replyTarget != nil else { return }
        replyTarget = nil
        hideComposerAccessory(animated: true)
    }

    private func dismissComposerAccessory() {
        if editingMessage != nil {
            cancelEditing()
        } else {
            cancelReply()
        }
    }

    private func revealComposerAccessoryTarget() {
        guard let replyTarget, let messageId = replyTarget.messageId else { return }
        revealMessage(serverMessageId: messageId)
    }

    private func accessoryThumbnail(for message: UserMessage) -> UIImage? {
        guard !message.isDeleted, let photo = message.album.first else { return nil }
        let cache = ImageCacheService.shared
        if let image = cache.memoryImage(for: photo.previewURL) ?? cache.memoryImage(for: photo.thumbnailURL) {
            return image
        }
        let localId = message.localId
        Task { [weak self] in
            guard let image = await cache.image(for: photo.thumbnailURL),
                  let self,
                  let content = self.composerAccessoryPanel.content,
                  self.editingMessage?.localId == localId || self.replyTarget?.localId == localId else {
                return
            }
            var updated = content
            updated.thumbnail = image
            self.composerAccessoryPanel.configure(updated)
        }
        return nil
    }

    private static func accessoryPreview(for message: UserMessage) -> String {
        message.previewText
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func revealMessage(serverMessageId: Int) {
        revealRow { item in
            guard case let .message(messageItem) = item else { return false }
            return messageItem.message.messageId == serverMessageId
        }
    }

    override func didRevealRow(_ item: UserMessagingTimelineItem) {
        setHighlightedRow(item.id)
    }

    private func setHighlightedRow(_ id: String?) {
        highlightClearWorkItem?.cancel()
        highlightClearWorkItem = nil

        if let previous = highlightedRowID, previous != id {
            (listView.mountedRowView(forID: previous) as? ChatMessageRowView)?
                .setNavigationHighlight(false, animated: true)
        }
        highlightedRowID = id
        guard let id else { return }

        (listView.mountedRowView(forID: id) as? ChatMessageRowView)?
            .setNavigationHighlight(true, animated: true)

        let workItem = DispatchWorkItem { [weak self] in
            guard let self, self.highlightedRowID == id else { return }
            self.highlightedRowID = nil
            (self.listView.mountedRowView(forID: id) as? ChatMessageRowView)?
                .setNavigationHighlight(false, animated: true)
        }
        highlightClearWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Layout.navigationHighlightDuration, execute: workItem)
    }

    override var sendCreatesNewRow: Bool { editingMessage == nil }

    override var hasComposerAttachment: Bool { editingMessage?.hasPhotos == true }

    override func handleSend(body: String) {
        guard let store, let route else { return }

        if let editingMessage, let messageId = editingMessage.messageId {
            self.editingMessage = nil
            self.editingText = ""
            composerView.hasAttachment = false
            composerView.textView.text = draftText
            composerView.updateUITextState()
            hideComposerAccessory(animated: true)

            Task {
                await store.editMessage(messageId: messageId, body: body)
                await store.markChatReadIfNeeded(route: route)
            }
            return
        }

        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        draftText = ""

        let replyTarget = self.replyTarget
        self.replyTarget = nil
        hideComposerAccessory(animated: true)

        Task {
            await store.sendMessage(route: route, body: trimmed, replyTo: replyTarget)
            await store.markChatReadIfNeeded(route: route)
        }
    }

    private func handleComposerTextChanged(_ text: String) {
        if editingMessage != nil {
            editingText = text
            return
        }
        draftText = text
    }

    private func rowForMessage(
        localMessageId: String,
        serverMessageId: Int?,
        in items: [UserMessagingTimelineItem]
    ) -> Int? {
        if let exactRow = items.firstIndex(where: { item in
            guard case let .message(messageItem) = item else { return false }
            return messageItem.message.localId == localMessageId
        }) {
            return exactRow
        }
        guard let serverMessageId else { return nil }
        return items.firstIndex(where: { item in
            guard case let .message(messageItem) = item else { return false }
            return messageItem.message.messageId == serverMessageId
        })
    }

    private func preserveCurrentScrollPosition(for chatId: Int? = nil) {
        guard presentation == .interactive,
              let targetChatId = chatId ?? currentChatId,
              !listView.items.isEmpty else {
            return
        }

        if listView.isNearBottom(tolerance: Layout.bottomPreservationTolerance) {
            Self.storedScrollPositionsByChatId[targetChatId] = StoredScrollPosition(
                localMessageId: nil,
                serverMessageId: nil,
                relativeOffset: 0.0,
                distanceFromBottom: 0.0,
                isAtBottom: true
            )
            return
        }

        guard let scrollPosition = currentVisibleScrollPosition() else { return }
        Self.storedScrollPositionsByChatId[targetChatId] = scrollPosition
    }

    private func currentVisibleScrollPosition() -> StoredScrollPosition? {
        for id in listView.visibleRowIDs {
            guard let item = listView.items.first(where: { $0.id == id }),
                  case let .message(messageItem) = item,
                  let frame = listView.rowFrame(forID: id) else {
                continue
            }
            return StoredScrollPosition(
                localMessageId: messageItem.message.localId,
                serverMessageId: messageItem.message.messageId,
                relativeOffset: frame.minY - listView.contentOffset.y,
                distanceFromBottom: listView.distanceFromBottom,
                isAtBottom: false
            )
        }
        return nil
    }
    private func initialChatOpenTarget(
        chatId: Int?,
        messages: [UserMessage],
        unreadCount: Int
    ) -> InitialChatOpenTarget {
        if let focus = pendingFocusMessageId {
            return .focused(serverMessageId: focus)
        }
        if let chatId,
           let preservedPosition = Self.storedScrollPositionsByChatId[chatId] {
            if preservedPosition.isAtBottom || preservedPosition.distanceFromBottom <= Layout.bottomPreservationTolerance {
                return .bottom
            }
            return .restored(preservedPosition)
        }
        if let unreadAnchor = firstUnreadAnchor(in: messages, unreadCount: unreadCount) {
            return .unread(localMessageId: unreadAnchor.localMessageId, serverMessageId: unreadAnchor.serverMessageId)
        }
        return .bottom
    }

    private func shouldDeferInitialChatOpenTargetResolution(
        messages: [UserMessage],
        unreadCount: Int,
        pagination: UserChatPaginationState
    ) -> Bool {
        if messages.isEmpty && !pagination.hasLoadedInitialPage {
            return true
        }
        if pendingFocusMessageId != nil {
            return false
        }

        if unreadCount > 0,
           !pagination.reachedHistoryEnd,
           pendingInitialHistoryLoadAttempts < Layout.maxInitialUnreadBoundaryFetchAttempts {
            let incomingCount = incomingNonDeletedMessageCount(in: messages)
            if incomingCount < unreadCount {
                return true
            }
        }

        return false
    }

    private func firstUnreadAnchor(
        in messages: [UserMessage],
        unreadCount: Int
    ) -> (localMessageId: String, serverMessageId: Int?)? {
        guard let currentUserId else { return nil }
        guard unreadCount > 0 else { return nil }

        let incomingMessages = messages.filter { message in
            message.senderUserId != currentUserId && !message.isDeleted
        }
        guard !incomingMessages.isEmpty else {
            return nil
        }

        guard incomingMessages.count > unreadCount else {
            return nil
        }

        let firstUnread = incomingMessages[incomingMessages.count - unreadCount]
        return (firstUnread.localId, firstUnread.messageId)
    }

    private func requestAdditionalHistoryForInitialTargetIfNeeded() -> Bool {
        guard let pendingInitialChatOpenTarget else { return false }
        switch pendingInitialChatOpenTarget {
        case .bottom:
            return false
        case .focused, .unread, .restored:
            break
        }
        guard canLoadMore,
              !isLoadingMore,
              !isWaitingForInitialHistoryLoad,
              pendingInitialHistoryLoadAttempts < Layout.maxInitialUnreadBoundaryFetchAttempts,
              let store,
              let route else {
            return false
        }
        pendingInitialHistoryLoadAttempts += 1
        isWaitingForInitialHistoryLoad = true
        Task {
            await store.loadOlderMessages(route: route)
        }
        return true
    }

    private func maybeRequestHistoryForUnreadBoundary(
        messages: [UserMessage],
        unreadCount: Int,
        pagination: UserChatPaginationState
    ) {
        guard unreadCount > 0 else { return }
        let incomingCount = incomingNonDeletedMessageCount(in: messages)
        guard incomingCount < unreadCount,
              !pagination.reachedHistoryEnd,
              canLoadMore,
              !isLoadingMore,
              !isWaitingForInitialHistoryLoad,
              pendingInitialHistoryLoadAttempts < Layout.maxInitialUnreadBoundaryFetchAttempts,
              let store,
              let route else {
            return
        }
        pendingInitialHistoryLoadAttempts += 1
        isWaitingForInitialHistoryLoad = true
        Task {
            await store.loadOlderMessages(route: route)
        }
    }

    private func incomingNonDeletedMessageCount(in messages: [UserMessage]) -> Int {
        guard let currentUserId else { return 0 }
        return messages.reduce(into: 0) { count, message in
            if message.senderUserId != currentUserId && !message.isDeleted {
                count += 1
            }
        }
    }

    private func makeMessageReportContext(for message: UserMessage) -> ReportContext? {
        guard !message.isDeleted,
              let messageId = message.messageId else {
            return nil
        }

        var metadata: [String: JSONValue] = [
            "chat_id": .number(Double(message.chatId)),
            "sender_user_id": .string(message.senderUserId),
            "message_type": .string(message.messageType),
            "screen": .string("user_messaging_chat")
        ]

        if let route, let chat = store?.chat(for: route), chat.isGroup {
            metadata["chat_type"] = .string("group")
        } else if let route {
            metadata["peer_user_id"] = .string(route.peerUserId)
        }

        if let body = message.body?.trimmingCharacters(in: .whitespacesAndNewlines), !body.isEmpty {
            metadata["message_preview"] = .string(String(body.prefix(500)))
        }

        return ReportContext(
            subject: "Жалоба на сообщение",
            locationType: "message",
            locationId: String(messageId),
            metadata: metadata,
            descriptionPlaceholder: "Опишите, что не так с этим сообщением...",
            footerText: "Жалоба отправит сообщение на проверку модерацией.",
            successMessage: "Спасибо, сообщение будет проверено модерацией."
        )
    }

    private func presentReportSheet(context: ReportContext) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let hostingController = UIHostingController(
                rootView: ReportSheet(context: context) { [weak self] _ in
                    self?.showReportSuccessAlert(message: context.successMessage)
                }
            )
            hostingController.modalPresentationStyle = .pageSheet
            self.present(hostingController, animated: true)
        }
    }

    private func showReportSuccessAlert(message: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            let alert = UIAlertController(
                title: "Жалоба отправлена",
                message: message,
                preferredStyle: .alert
            )
            alert.view.tintColor = .systemBlue
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            self.present(alert, animated: true)
        }
    }

}

extension UserMessagingChatViewController {
    fileprivate func canReact(to message: UserMessage) -> Bool {
        presentation == .interactive && canComposeMessages && message.canBeReactedTo
    }

    private func messageItem(withRowID rowID: String) -> UserMessagingTimelineMessageItem? {
        guard case let .message(item)? = listView.items.first(where: { $0.id == rowID }) else { return nil }
        return item
    }

    fileprivate func toggleReaction(
        _ emoji: String,
        inRowWithID rowID: String,
        then completion: (() -> Void)? = nil
    ) {
        guard let store, let item = messageItem(withRowID: rowID) else {
            completion?()
            return
        }
        Task { [weak self] in
            await store.toggleReaction(emoji, on: item.message)
            self?.updateState()
            completion?()
        }
    }

    private func configurePhotoAttachments() {
        composerView.leadingControl = TelegramTextInputComposerView.LeadingControl(
            image: UIImage(named: "TelegramInputAttachment"),
            accessibilityLabel: "Прикрепить фото или видео",
            isOn: false
        )
        var actions: [UIMenuElement] = [
            UIAction(title: "Фото или видео", image: UIImage(systemName: "photo.on.rectangle")) { [weak self] _ in
                guard let self else { return }
                self.photoPicker.selectionLimit = UserMessagePhotoText.maximumPhotos
                self.photoPicker.presentLibrary(from: self)
            }.keepingVisibleImage()
        ]
        if PhotoAttachmentPicker.isCameraAvailable {
            actions.append(
                UIAction(title: "Снять фото или видео", image: UIImage(systemName: "camera")) { [weak self] _ in
                    guard let self else { return }
                    self.photoPicker.presentCamera(from: self)
                }.keepingVisibleImage()
            )
        }
        composerView.leadingControlMenu = UIMenu(children: actions)
        composerView.textView.onPasteImages = { [weak self] providers in
            guard let self, self.canComposeMessages else { return }
            self.photoPicker.prepare(providers: Array(providers.prefix(UserMessagePhotoText.maximumPhotos)))
        }

        photoPicker.allowsVideos = true
        photoPicker.onPreparing = { [weak self] count in
            self?.photosDidStartPreparing(count)
        }
        photoPicker.onPicked = { [weak self] photo in
            self?.photoPreview?.deliver(photo)
        }
        photoPicker.onFailure = { [weak self] message in
            guard let self else { return }
            if let photoPreview = self.photoPreview {
                photoPreview.fail(message)
            } else {
                self.presentPhotoFailure(message)
            }
        }
    }

    private func photosDidStartPreparing(_ count: Int) {
        if let photoPreview {
            photoPreview.expect(count)
            return
        }
        guard canComposeMessages, presentedViewController == nil else { return }
        if editingMessage != nil {
            cancelEditing()
        }

        let preview = ChatPhotoSendPreviewController(caption: draftText)
        preview.onSend = { [weak self] photos, caption in
            self?.sendPhotos(photos, caption: caption)
        }
        preview.onCancel = { [weak self] caption in
            guard let self else { return }
            self.draftText = caption
            self.composerView.textView.text = caption
            self.composerView.updateUITextState()
        }
        preview.expect(count)
        photoPreview = preview
        view.endEditing(true)
        present(preview, animated: true)
    }

    private func sendPhotos(_ photos: [PreparedPhoto], caption: String) {
        guard let store, let route else { return }
        draftText = ""
        composerView.textView.text = ""
        composerView.updateUITextState()
        let replyTarget = self.replyTarget
        self.replyTarget = nil
        hideComposerAccessory(animated: false)

        Task { [weak self] in
            guard let staged = await store.stagePhotos(photos) else {
                self?.presentPhotoFailure(store.errorMessage ?? "Не удалось отправить фото.")
                return
            }
            self?.noteOwnSendWithoutFlight()
            await store.sendStagedPhotos(staged, route: route, caption: caption, replyTo: replyTarget)
            await store.markChatReadIfNeeded(route: route)
        }
    }

    private func canDelete(_ item: UserMessagingTimelineMessageItem) -> Bool {
        guard item.message.messageId != nil else { return false }
        if item.canEditOrDelete { return true }
        guard let store, let route, let chat = store.chat(for: route), chat.isGroup else { return false }
        return chat.canDelete(item.message, currentUserId: currentUserId)
    }

    private var deletionAudienceText: String {
        let isGroup = route.flatMap { store?.chat(for: $0) }?.isGroup ?? false
        return isGroup ? "исчезнет у всех участников группы." : "исчезнет у обоих."
    }

    private func confirmDeletingOthersMessage(_ message: UserMessage, messageId: Int) {
        let alert = UIAlertController(
            title: "Удалить чужое сообщение?",
            message: "Автор — \(authorName(of: message)). Сообщение \(deletionAudienceText)",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Удалить", style: .destructive) { [weak self] _ in
            guard let store = self?.store else { return }
            Task { await store.deleteMessage(messageId: messageId) }
        })
        present(alert, animated: true)
    }

    private func presentPhotoFailure(_ message: String) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    private func openPhotos(inRowWithID rowID: String, startingAt index: Int, rowView: ChatMessageRowView) {
        guard let item = messageItem(withRowID: rowID), !item.message.isDeleted else { return }
        let message = item.message
        let album = message.album
        guard album.indices.contains(index) else { return }
        view.endEditing(true)

        let photos = album.map { photo in
            GalleryPhoto(
                id: photo.id,
                url: photo.fullURL,
                thumbnailURL: photo.previewURL,
                smallURL: photo.thumbnailURL,
                video: photo.bubbleVideo(autoplays: false).map { GalleryVideo(source: $0.source, durationMs: $0.durationMs) }
            )
        }
        let caption = message.body?.trimmingCharacters(in: .whitespacesAndNewlines)
        ChatAlbumViewer.present(
            photos: photos,
            startIndex: index,
            header: PhotoViewerHeader(
                title: authorName(of: message),
                subtitle: ChatDateFormatter.viewerTimestamp(for: message.sentAt)
            ),
            caption: caption?.isEmpty == false ? caption : nil,
            thumbnail: { [weak rowView] index in
                guard let rowView, rowView.rowID == rowID else { return nil }
                return rowView.mediaSourceView(at: index)
            },
            actions: photoViewerActions(for: item),
            from: self
        )
    }

    private func photoViewerActions(for item: UserMessagingTimelineMessageItem) -> [GalleryAction] {
        let message = item.message
        var actions: [GalleryAction] = []
        if canReply(to: message) {
            actions.append(GalleryAction(
                id: "reply",
                systemImage: "arrowshape.turn.up.left",
                title: "Ответить",
                placement: .leading,
                closesViewer: true,
                perform: { [weak self] _ in
                    self?.beginReply(to: message)
                    return .none
                }
            ))
        }
        actions.append(GalleryAction(
            id: "save",
            systemImage: "square.and.arrow.down",
            title: "Сохранить в Фото",
            placement: .center,
            perform: { photo in
                if let video = photo.video {
                    return await PhotoLibrarySaver.save(video: video)
                }
                return await PhotoLibrarySaver.save(imageAt: photo.url)
            }
        ))
        if canDelete(item), let messageId = message.messageId {
            let count = message.album.count
            let what = count > 1
                ? "Сообщение с альбомом"
                : (message.album.first?.video != nil ? "Сообщение с видео" : "Сообщение с фото")
            actions.append(GalleryAction(
                id: "delete",
                systemImage: "trash",
                title: "Удалить",
                placement: .trailing,
                isDestructive: true,
                confirmation: GalleryAction.Confirmation(
                    message: "\(what) \(deletionAudienceText)",
                    actionTitle: "Удалить сообщение"
                ),
                closesViewer: true,
                perform: { [weak self] _ in
                    guard let store = self?.store else { return .none }
                    await store.deleteMessage(messageId: messageId)
                    return .none
                }
            ))
        }
        return actions
    }

    fileprivate func presentContextMenu(for rowView: ChatMessageRowView) {
        guard let item = messageItem(withRowID: rowView.rowID) else { return }
        let message = item.message
        let rowID = item.id

        var actions: [ChatContextMenuAction] = []
        if canReply(to: message) {
            actions.append(ChatContextMenuAction(title: "Ответить", systemImage: "arrowshape.turn.up.left") { [weak self] in
                self?.beginReply(to: message)
            })
        }
        if !message.isDeleted, let body = message.body, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            actions.append(ChatContextMenuAction(title: "Копировать", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = body
            })
        }
        if item.canRetry {
            actions.append(ChatContextMenuAction(title: "Повторить", systemImage: "arrow.clockwise") { [weak self] in
                guard let store = self?.store, let mutation = store.pendingMutation(for: message) else { return }
                Task { await store.retryMutation(mutation) }
            })
        }
        if item.canEditOrDelete {
            actions.append(ChatContextMenuAction(title: "Редактировать", systemImage: "pencil") { [weak self] in
                self?.beginEditing(message: message)
            })
        }
        if canDelete(item) {
            actions.append(ChatContextMenuAction(title: "Удалить", systemImage: "trash", isDestructive: true) { [weak self] in
                guard let self, let store = self.store, let messageId = message.messageId else { return }
                if item.isOutgoing {
                    Task { await store.deleteMessage(messageId: messageId) }
                } else {
                    self.confirmDeletingOthersMessage(message, messageId: messageId)
                }
            })
        }
        if let reportContext = makeMessageReportContext(for: message) {
            actions.append(ChatContextMenuAction(title: "Пожаловаться", systemImage: "exclamationmark.bubble", isDestructive: true) { [weak self] in
                self?.presentReportSheet(context: reportContext)
            })
        }

        let reactions: ChatContextMenuReactions? = canReact(to: message)
            ? ChatContextMenuReactions(
                quick: ChatReactionCatalog.quick,
                extra: ChatReactionCatalog.extra,
                chosen: item.myReaction.map(ChatReactionCatalog.display(for:)),
                onSelect: { [weak self] emoji, flight in
                    guard let self else {
                        flight?.dissolve()
                        return
                    }
                    self.toggleReaction(emoji, inRowWithID: rowID) { [weak self] in
                        guard let self else {
                            flight?.dissolve()
                            return
                        }
                        self.landReactionFlight(flight, key: ChatReactionCatalog.canonical(emoji), inRowWithID: rowID)
                    }
                }
            )
            : nil

        presentMessageContextMenu(
            for: rowView,
            isOutgoing: item.isOutgoing,
            reactions: reactions,
            actions: actions
        )
    }
}

