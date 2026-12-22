import Combine
import SwiftUI
import UIKit

final class CommentThreadViewController: ChatScreenController<CommentTimelineItem> {
    private let feed: CommentThreadFeed
    private var source: any CommentThreadSource { feed.source }

    private let statusView = CommentThreadStatusView()
    private let composerNoticeView = CommentThreadNoticeView()
    private var subjectSubscription: AnyCancellable?

    private var hasSettledInitialLoad = false

    private var sendsNextAnonymously = false

    private var photoDraft: CommentPhotoDraft?
    private var photoDraftObserver: UUID?
    private let photoPicker = PhotoAttachmentPicker()

    private var isSignedIn: Bool { APIClient.shared.authenticatedUserId != nil }

    init(feed: CommentThreadFeed) {
        self.feed = feed
        super.init(presentation: .interactive)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        statusView.onRetry = { [weak self] in
            guard let self else { return }
            Task { await self.feed.loadFirstPage() }
        }
        listContainerView.addSubview(statusView)

        if isSignedIn {
            configureComposer()
            restoreComposerDraft()
        }
        updateComposerAvailability()
        subjectSubscription = source.subjectChanges
            .sink { [weak self] in
                self?.updateComposerAvailability()
                self?.updateState()
            }

        feed.onChange = { [weak self] in self?.updateState() }
        feed.onFailure = { [weak self] message in self?.presentFailure(message) }
        feed.start()
        updateState()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: false)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || isMovingFromParent || parent?.isBeingDismissed == true else {
            return
        }
        feed.stop()
        detachPhotoDraft(cancelUpload: true, animated: false)
    }

    private func updateState() {
        let items = timelineItems()
        applyTimeline(items: items, isScreenSettled: hasSettledInitialLoad)
        updateStatusView(hasRows: !items.isEmpty)

        if feed.state != .loading {
            hasSettledInitialLoad = true
        }
    }

    override func resolveAnchor(items: [CommentTimelineItem]) -> TimelineAnchor {
        hasSettledInitialLoad ? .auto : .pinToBottom
    }

    override func isOutgoingRow(_ item: CommentTimelineItem) -> Bool {
        guard case let .comment(commentItem) = item else { return false }
        return commentItem.isOutgoing
    }

    override func ownSendFlies(_ item: CommentTimelineItem) -> Bool {
        guard case let .comment(commentItem) = item else { return true }
        return commentItem.comment.photo == nil
    }

    private func timelineItems() -> [CommentTimelineItem] {
        guard !source.isSubjectGone else { return [] }
        var comments = CommentTimelineBuilder.makeItems(comments: feed.comments, canReact: isSignedIn)
        guard let lead = source.lead, !feed.canLoadHistory else { return comments }

        let dayHeader = CommentTimelineItem.dateHeader(
            id: "lead-date",
            title: ChatDateFormatter.sectionTitle(for: lead.createdAt, rawDate: "")
        )
        if case let .dateHeader(_, title)? = comments.first, case let .dateHeader(_, leadTitle) = dayHeader, title == leadTitle {
            comments.removeFirst()
        }

        var items: [CommentTimelineItem] = [dayHeader, .lead(lead)]
        if feed.comments.isEmpty, let note = emptyDiscussionNote {
            items.append(.dateHeader(id: "discussion-note", title: note))
        }
        return items + comments
    }

    private var emptyDiscussionNote: String? {
        switch feed.state {
        case .loading:
            return nil
        case .loaded:
            return source.composerDenial == nil && isSignedIn ? "Комментариев пока нет" : "Комментариев нет"
        case .failed:
            return "Комментарии не загрузились"
        }
    }

    private func updateStatusView(hasRows: Bool) {
        if source.isSubjectGone {
            statusView.apply(.note("Запись удалена. Обсуждать больше нечего."))
            return
        }
        guard !hasRows else {
            statusView.apply(.hidden)
            return
        }

        switch feed.state {
        case .loading:
            statusView.apply(.loading)
        case .loaded:
            statusView.apply(.note(
                isSignedIn && source.composerDenial == nil
                    ? "Комментариев пока нет. Будьте первым."
                    : "Комментариев пока нет."
            ))
        case let .failed(message):
            statusView.apply(.failure(message))
        }
    }

    override func didUpdateBottomInset(motion: ChatKeyboardMotion?) {
        let frame = listContainerView.bounds.inset(
            by: UIEdgeInsets(
                top: listView.adjustedContentInset.top,
                left: 0.0,
                bottom: targetContentInset().bottom,
                right: 0.0
            )
        )
        guard statusView.frame != frame else { return }
        let previousMidY = statusView.frame.midY
        UIView.performWithoutAnimation {
            statusView.frame = frame
        }
        let travel = previousMidY - frame.midY
        if let motion, statusView.window != nil, abs(travel) > 0.5 {
            statusView.layer.add(
                motion.additiveAnimation(keyPath: "position.y", from: travel, for: statusView),
                forKey: nil
            )
        }
    }

    override var canLoadMoreHistory: Bool {
        feed.canLoadHistory && !feed.isLoadingHistory
    }

    override func loadMoreHistory() {
        Task { await feed.loadHistory() }
    }

    override var hasComposerAttachment: Bool { photoDraft != nil }

    override func handleSend(body: String) {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let draft = photoDraft
        let isAnonymous = sendsNextAnonymously
        sendsNextAnonymously = false
        guard !trimmed.isEmpty || draft != nil else { return }
        guard isSignedIn else {
            presentFailure("Войдите в аккаунт, чтобы комментировать.")
            return
        }
        detachPhotoDraft(cancelUpload: false, animated: true)
        Task { await feed.send(body: trimmed, photo: draft, isAnonymous: isAnonymous) }
    }

    private func updateComposerAvailability() {
        let denial: String?
        if source.isSubjectGone {
            denial = "Запись удалена"
        } else if !isSignedIn {
            denial = "Войдите в профиль, чтобы комментировать"
        } else {
            denial = source.composerDenial
        }

        if let denial {
            composerNoticeView.text = denial
            if composerReplacement == nil {
                view.endEditing(true)
                detachPhotoDraft(cancelUpload: true, animated: false)
            }
            replaceComposer(with: composerNoticeView)
        } else {
            restoreComposer()
        }
    }

    private var composerDraftKey: TextDrafts.Key? {
        TextDrafts.key("comments.\(source.topic)")
    }

    private func restoreComposerDraft() {
        let draftKey = composerDraftKey
        composerView.onTextChanged = { text in
            TextDrafts.save(text, for: draftKey)
        }
        let savedDraft = TextDrafts.text(for: draftKey)
        guard !savedDraft.isEmpty else { return }
        composerView.textView.text = savedDraft
        composerView.updateUITextState()
    }

    private func configureComposer() {
        composerView.leadingControl = TelegramTextInputComposerView.LeadingControl(
            image: UIImage(named: "TelegramInputAttachment"),
            accessibilityLabel: "Прикрепить фото",
            isOn: false
        )

        var photoActions: [UIMenuElement] = [
            UIAction(title: "Выбрать фото", image: UIImage(systemName: "photo.on.rectangle")) { [weak self] _ in
                self?.pickPhoto(fromCamera: false)
            }.keepingVisibleImage()
        ]
        if PhotoAttachmentPicker.isCameraAvailable {
            photoActions.append(
                UIAction(title: "Снять фото", image: UIImage(systemName: "camera")) { [weak self] _ in
                    self?.pickPhoto(fromCamera: true)
                }.keepingVisibleImage()
            )
        }
        composerView.leadingControlMenu = UIMenu(children: photoActions)

        composerView.sendButtonMenu = !source.allowsAnonymousComments ? nil : UIMenu(children: [
            UIAction(
                title: "Отправить анонимно",
                subtitle: "Без имени и фото профиля",
                image: UIImage(systemName: "eye.slash")
            ) { [weak self] _ in
                guard let self else { return }
                self.sendsNextAnonymously = true
                self.performComposerSend()
                self.sendsNextAnonymously = false
            }.keepingVisibleImage()
        ])

        composerView.apply(
            text: composerView.textView.text ?? "",
            placeholder: "Комментарий",
            isEditing: composerView.textView.isFirstResponder
        )

        composerAccessoryPanel.onClose = { [weak self] in
            self?.detachPhotoDraft(cancelUpload: true, animated: true)
        }
        composerAccessoryPanel.onTap = { [weak self] in
            guard let draft = self?.photoDraft, case .failed = draft.state else { return }
            draft.startUpload()
        }

        photoPicker.onPreparing = { [weak self] _ in
            self?.showPhotoPreparing()
        }
        photoPicker.onPicked = { [weak self] prepared in
            self?.attachPhoto(prepared)
        }
        photoPicker.onFailure = { [weak self] message in
            self?.hideComposerAccessory(animated: true)
            self?.presentFailure(message)
        }
    }

    private func pickPhoto(fromCamera: Bool) {
        if fromCamera {
            photoPicker.presentCamera(from: self)
        } else {
            photoPicker.presentLibrary(from: self)
        }
    }

    private func showPhotoPreparing() {
        guard photoDraft == nil else { return }
        showComposerAccessory(
            ChatComposerAccessoryContent(kind: .photo, title: "Фото", text: "Подготовка…"),
            animated: true
        )
    }

    private func attachPhoto(_ prepared: PreparedPhoto) {
        detachPhotoDraft(cancelUpload: true, animated: false)

        let draft: CommentPhotoDraft
        do {
            draft = try feed.stagePhoto(prepared)
        } catch {
            hideComposerAccessory(animated: true)
            presentFailure("Не удалось подготовить фото.")
            return
        }
        photoDraft = draft
        composerView.hasAttachment = true
        animateComposerHeightChange()
        photoDraftObserver = draft.observe { [weak self, weak draft] state in
            guard let self, let draft else { return }
            self.showComposerAccessory(Self.accessoryContent(for: draft, state: state), animated: true)
        }
    }

    private func detachPhotoDraft(cancelUpload: Bool, animated: Bool) {
        guard let draft = photoDraft else {
            if isComposerAccessoryShown {
                hideComposerAccessory(animated: animated)
            }
            return
        }
        if let photoDraftObserver {
            draft.removeObserver(photoDraftObserver)
        }
        photoDraftObserver = nil
        photoDraft = nil
        if cancelUpload {
            draft.cancel()
            draft.removeTemporaryFile()
        }
        composerView.hasAttachment = false
        hideComposerAccessory(animated: animated)
    }

    private static func accessoryContent(
        for draft: CommentPhotoDraft,
        state: CommentPhotoDraft.State
    ) -> ChatComposerAccessoryContent {
        switch state {
        case let .uploading(progress):
            let percent = Int((progress * 100).rounded())
            return ChatComposerAccessoryContent(
                kind: .photo,
                title: "Фото",
                text: percent > 0 ? "Загрузка… \(percent) %" : "Загрузка…",
                thumbnail: draft.displayImage,
                progress: progress
            )
        case .uploaded:
            return ChatComposerAccessoryContent(
                kind: .photo,
                title: "Фото",
                text: "Можно добавить подпись",
                thumbnail: draft.displayImage
            )
        case let .failed(message):
            return ChatComposerAccessoryContent(
                kind: .photo,
                title: "Фото не загрузилось",
                text: "\(message) Нажмите, чтобы повторить.",
                thumbnail: draft.displayImage,
                isTextWarning: true
            )
        }
    }

    private func presentFailure(_ message: String) {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Понятно", style: .cancel))
        present(alert, animated: true)
    }

    override func timelineRowKind(for item: CommentTimelineItem) -> String {
        switch item {
        case .dateHeader:
            return ChatDateHeaderRowView.kind
        case .lead, .comment:
            return ChatMessageRowView.kind
        }
    }

    override func timelineMakeRowView(kind: String) -> TimelineRowView {
        if kind == ChatDateHeaderRowView.kind {
            return ChatDateHeaderRowView()
        }
        return ChatMessageRowView()
    }

    override func timelineConfigureRowView(
        _ view: TimelineRowView,
        item: CommentTimelineItem,
        width: CGFloat
    ) {
        switch item {
        case let .dateHeader(_, title):
            (view as? ChatDateHeaderRowView)?.configure(title: title)
        case let .lead(lead):
            guard let rowView = view as? ChatMessageRowView else { return }
            rowView.mediaImageProvider = ImageCacheService.shared
            rowView.configure(
                with: ChatBubbleViewModel(lead: lead),
                maxBubbleWidth: ChatMessageRowView.maximumBubbleWidth(forAvailableWidth: width)
            )
            rowView.onLongPress = { [weak self, weak rowView] in
                guard let self, let rowView else { return }
                self.presentLeadMenu(for: rowView)
            }
            rowView.onReactionTap = { [weak self] key in
                UISelectionFeedbackGenerator().selectionChanged()
                self?.source.toggleLeadReaction(key)
            }
            rowView.onDoubleTap = lead.canReact
                ? { [weak self] in self?.source.toggleLeadReaction(ChatReactionCatalog.doubleTap) }
                : nil
            rowView.onMediaTap = { [weak self, weak rowView] index in
                guard let self, let rowView else { return }
                self.openLeadPhoto(at: index, rowView: rowView)
            }
            rowView.accessibilityCustomActions = [
                UIAccessibilityCustomAction(name: "Реакции и действия") { [weak self, weak rowView] _ in
                    guard let self, let rowView else { return false }
                    self.presentLeadMenu(for: rowView)
                    return true
                }
            ]
        case let .comment(commentItem):
            guard let rowView = view as? ChatMessageRowView else { return }
            rowView.mediaImageProvider = ImageCacheService.shared
            rowView.configure(
                with: ChatBubbleViewModel(commentItem: commentItem),
                maxBubbleWidth: ChatMessageRowView.maximumBubbleWidth(forAvailableWidth: width)
            )
            let rowID = commentItem.id
            rowView.onLongPress = { [weak self, weak rowView] in
                guard let self, let rowView else { return }
                self.presentContextMenu(for: rowView)
            }
            rowView.onReactionTap = { [weak self] key in
                UISelectionFeedbackGenerator().selectionChanged()
                self?.feed.toggleReaction(key, onCommentWithID: rowID)
            }
            rowView.onDoubleTap = commentItem.canReact
                ? { [weak self] in self?.feed.toggleReaction(ChatReactionCatalog.doubleTap, onCommentWithID: rowID) }
                : nil
            rowView.onMediaTap = { [weak self, weak rowView] _ in
                guard let self, let rowView else { return }
                self.openPhoto(inRowWithID: rowID, rowView: rowView)
            }
            rowView.accessibilityCustomActions = [
                UIAccessibilityCustomAction(name: "Реакции и действия") { [weak self, weak rowView] _ in
                    guard let self, let rowView else { return false }
                    self.presentContextMenu(for: rowView)
                    return true
                }
            ]
        }
    }

    override func timelineRowHeight(for item: CommentTimelineItem, width: CGFloat) -> CGFloat {
        CommentTimelineGeometry.height(for: item, availableWidth: width)
    }

    override func animateOrdinaryRowAppearance(
        _ view: TimelineRowView,
        item: CommentTimelineItem,
        remaining: CFTimeInterval
    ) {
        switch item {
        case .dateHeader:
            (view as? ChatDateHeaderRowView)?.animateAppearance(duration: remaining)
        case .lead, .comment:
            (view as? ChatMessageRowView)?.animateAppearance(duration: remaining)
        }
    }

    private func deleteComment(_ comment: ThreadComment) {
        feed.delete(comment)
    }

    private func reportComment(_ comment: ThreadComment) {
        guard comment.serverID != nil else { return }
        let context = source.reportContext(for: comment)
        let sheet = ReportSheet(context: context) { [weak self] _ in
            self?.presentFailure(context.successMessage)
        }
        view.endEditing(true)
        present(UIHostingController(rootView: sheet), animated: true)
    }
}

extension CommentThreadViewController {
    private func presentContextMenu(for rowView: ChatMessageRowView) {
        guard case let .comment(commentItem)? = listView.items.first(where: { $0.id == rowView.rowID }) else {
            return
        }

        let comment = commentItem.comment
        var actions: [ChatContextMenuAction] = []
        if commentItem.canCopy {
            actions.append(ChatContextMenuAction(title: "Копировать", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = comment.body
            })
        }
        if commentItem.canDelete {
            actions.append(ChatContextMenuAction(title: "Удалить", systemImage: "trash", isDestructive: true) { [weak self] in
                self?.deleteComment(comment)
            })
        }
        if commentItem.canReport, isSignedIn {
            actions.append(ChatContextMenuAction(title: "Пожаловаться", systemImage: "exclamationmark.bubble", isDestructive: true) { [weak self] in
                self?.reportComment(comment)
            })
        }

        let rowID = commentItem.id
        let reactions: ChatContextMenuReactions? = commentItem.canReact
            ? ChatContextMenuReactions(
                quick: ChatReactionCatalog.quick,
                extra: ChatReactionCatalog.extra,
                chosen: comment.reactions.isMineKnown
                    ? comment.reactions.mine.map(ChatReactionCatalog.display(for:))
                    : nil,
                onSelect: { [weak self] emoji, flight in
                    guard let self else {
                        flight?.dissolve()
                        return
                    }
                    self.feed.toggleReaction(emoji, onCommentWithID: rowID)
                    self.landReactionFlight(flight, key: ChatReactionCatalog.canonical(emoji), inRowWithID: rowID)
                }
            )
            : nil

        presentMessageContextMenu(
            for: rowView,
            isOutgoing: commentItem.isOutgoing,
            reactions: reactions,
            actions: actions
        )
    }

    private func presentLeadMenu(for rowView: ChatMessageRowView) {
        guard let lead = source.lead else { return }

        var actions: [ChatContextMenuAction] = []
        if !lead.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            actions.append(ChatContextMenuAction(title: "Копировать", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = lead.body
            })
        }
        actions += source.leadActions(presentingFrom: self)

        let rowID = lead.rowID
        let reactions: ChatContextMenuReactions? = lead.canReact
            ? ChatContextMenuReactions(
                quick: ChatReactionCatalog.quick,
                extra: ChatReactionCatalog.extra,
                chosen: lead.reactions.isMineKnown
                    ? lead.reactions.mine.map(ChatReactionCatalog.display(for:))
                    : nil,
                onSelect: { [weak self] emoji, flight in
                    guard let self else {
                        flight?.dissolve()
                        return
                    }
                    self.source.toggleLeadReaction(emoji)
                    self.landReactionFlight(flight, key: ChatReactionCatalog.canonical(emoji), inRowWithID: rowID)
                }
            )
            : nil

        presentMessageContextMenu(for: rowView, isOutgoing: false, shrinksToFit: true, reactions: reactions, actions: actions)
    }

    private func openLeadPhoto(at index: Int, rowView: ChatMessageRowView) {
        guard let lead = source.lead,
              lead.photos.indices.contains(index),
              let mediaView = rowView.mediaSourceView(at: index),
              let image = mediaView.displayedImage else {
            return
        }
        view.endEditing(true)
        CommentPhotoViewer.present(
            image: image,
            fullImageURL: lead.photos[index].fullURL,
            sourceView: mediaView,
            from: self
        )
    }

    private func openPhoto(inRowWithID rowID: String, rowView: ChatMessageRowView) {
        guard case let .comment(commentItem)? = listView.items.first(where: { $0.id == rowID }),
              let photo = commentItem.comment.photo,
              let mediaView = rowView.mediaSourceView,
              let image = mediaView.displayedImage else {
            return
        }
        view.endEditing(true)
        CommentPhotoViewer.present(
            image: image,
            fullImageURL: photo.fullURL,
            sourceView: mediaView,
            from: self
        )
    }
}

private final class CommentThreadNoticeView: UIView {
    private let label = UILabel()

    var text: String? {
        get { label.text }
        set { label.text = newValue }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)

        label.font = .preferredFont(forTextStyle: .footnote)
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        label.numberOfLines = 0

        addSubview(label)
        label.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 10.0),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10.0),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24.0),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24.0)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
