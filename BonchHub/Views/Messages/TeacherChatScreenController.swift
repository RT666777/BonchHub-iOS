import UIKit

final class TeacherChatScreenController: ChatScreenController<TeacherChatRow> {
    private let conversation: TeacherChatConversation
    private let rowsBuilder = TeacherChatRowsBuilder()

    private let attachmentsView = TeacherChatComposerAttachmentsView()
    private let filePicker = TeacherChatFilePicker()
    private var attachments: [TeacherChatDraftAttachment] = []

    private var configuredCanReply: Bool?

    private var hasSettledInitialLoad = false

    private let draftKey: TextDrafts.Key?

    init(conversation: TeacherChatConversation) {
        self.conversation = conversation
        draftKey = TextDrafts.key("teacherChat.\(conversation.threadID)")
        super.init(presentation: .interactive)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        composerContainer.insertArrangedSubview(attachmentsView, at: 0)
        attachmentsView.isHidden = true
        attachmentsView.onRemove = { [weak self] id in
            self?.removeAttachment(id: id)
        }
        composerView.onLeadingControlTap = { [weak self] in
            self?.presentFilePicker()
        }
        composerView.onTextChanged = { [weak self] text in
            TextDrafts.save(text, for: self?.draftKey)
        }
        let savedDraft = TextDrafts.text(for: draftKey)
        if !savedDraft.isEmpty {
            composerView.textView.text = savedDraft
            composerView.updateUITextState()
        }

        conversation.observe { [weak self] in
            self?.updateState()
        }
        updateState()
    }

    private func updateState() {
        let rows = rowsBuilder.rows(for: conversation.thread)
        applyTimeline(items: rows, isScreenSettled: hasSettledInitialLoad)
        updateComposerAvailability()

        if !rows.isEmpty {
            hasSettledInitialLoad = true
        }
    }

    private var composerPlaceholder: String {
        conversation.canReply ? "Сообщение" : "Недоступно для ответа"
    }

    private func updateComposerAvailability() {
        let canReply = conversation.canReply
        guard configuredCanReply != canReply else { return }
        configuredCanReply = canReply

        composerView.setInteractionEnabled(canReply)
        composerView.apply(
            text: composerView.textView.text ?? "",
            placeholder: composerPlaceholder,
            isEditing: false
        )
        if !canReply, !attachments.isEmpty {
            setAttachments([])
        }
    }

    override func resolveAnchor(items: [TeacherChatRow]) -> TimelineAnchor {
        hasSettledInitialLoad ? .auto : .pinToBottom
    }

    override func isOutgoingRow(_ item: TeacherChatRow) -> Bool {
        guard case let .message(row) = item else { return false }
        return row.isOutgoing
    }

    override var hasComposerAttachment: Bool { !attachments.isEmpty }

    override func ownSendFlies(_ item: TeacherChatRow) -> Bool {
        guard case let .message(row) = item else { return true }
        return !row.hasAttachments
    }

    override func handleSend(body: String) {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        let sentAttachments = attachments

        let isEnqueued = conversation.send(
            text: text,
            attachments: sentAttachments.map(\.uploadFile)
        ) { [weak self] error in
            self?.handleSendFailure(error, text: body, attachments: sentAttachments)
        }

        guard isEnqueued else {
            restoreDraft(text: body, attachments: sentAttachments)
            return
        }
        setAttachments([])
    }

    override func timelineRowKind(for item: TeacherChatRow) -> String {
        switch item {
        case .dateHeader:
            return ChatDateHeaderRowView.kind
        case .message:
            return ChatMessageRowView.kind
        }
    }

    override func timelineMakeRowView(kind: String) -> TimelineRowView {
        kind == ChatDateHeaderRowView.kind ? ChatDateHeaderRowView() : ChatMessageRowView()
    }

    override func timelineConfigureRowView(_ view: TimelineRowView, item: TeacherChatRow, width: CGFloat) {
        switch item {
        case let .dateHeader(_, title):
            (view as? ChatDateHeaderRowView)?.configure(title: title)
        case let .message(row):
            guard let rowView = view as? ChatMessageRowView else { return }
            rowView.configure(
                with: row.bubble,
                maxBubbleWidth: ChatMessageRowView.maximumBubbleWidth(forAvailableWidth: width)
            )
            let hasActions = !Self.messageActionsText(of: row).isEmpty
            rowView.onLongPress = hasActions ? { [weak self, weak rowView] in
                guard let self, let rowView else { return }
                self.presentContextMenu(for: row, rowView: rowView)
            } : nil
            rowView.accessibilityCustomActions = hasActions ? [
                UIAccessibilityCustomAction(name: "Действия") { [weak self, weak rowView] _ in
                    guard let self, let rowView else { return false }
                    self.presentContextMenu(for: row, rowView: rowView)
                    return true
                }
            ] : nil
        }
    }

    override func timelineRowHeight(for item: TeacherChatRow, width: CGFloat) -> CGFloat {
        TeacherChatTimelineGeometry.height(for: item, availableWidth: width)
    }

    override func animateOrdinaryRowAppearance(_ view: TimelineRowView, item: TeacherChatRow, remaining: CFTimeInterval) {
        switch item {
        case .dateHeader:
            (view as? ChatDateHeaderRowView)?.animateAppearance(duration: remaining)
        case .message:
            (view as? ChatMessageRowView)?.animateAppearance(duration: remaining)
        }
    }

    private func presentContextMenu(for row: TeacherChatMessageRow, rowView: ChatMessageRowView) {
        presentMessageContextMenu(
            for: rowView,
            isOutgoing: row.isOutgoing,
            reactions: nil,
            actions: messageActions(for: row)
        )
    }

    private static func messageActionsText(of row: TeacherChatMessageRow) -> String {
        row.bubble.attributedText.string.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func messageActions(for row: TeacherChatMessageRow) -> [ChatContextMenuAction] {
        let text = Self.messageActionsText(of: row)
        guard !text.isEmpty else { return [] }

        let rowID = row.id
        var actions = [
            ChatContextMenuAction(title: "Копировать", systemImage: "doc.on.doc") {
                UIPasteboard.general.string = text
            },
            ChatContextMenuAction(title: "Выделить текст", systemImage: "character.cursor.ibeam") { [weak self] in
                self?.beginTextSelection(inRowWithID: rowID)
            }
        ]

        let links = row.bubble.attributedText.chatBubbleLinks.filter {
            ["http", "https"].contains($0.scheme?.lowercased())
        }
        if links.count == 1, let link = links.first, link.absoluteString != text {
            actions.append(ChatContextMenuAction(title: "Копировать ссылку", systemImage: "link") {
                UIPasteboard.general.url = link
            })
        } else if links.count > 1 {
            actions.append(ChatContextMenuAction(title: "Копировать ссылки", systemImage: "link") {
                UIPasteboard.general.string = links.map(\.absoluteString).joined(separator: "\n")
            })
        }
        return actions
    }

    private func presentFilePicker() {
        guard conversation.canReply else { return }
        filePicker.present(from: self) { [weak self] picked in
            guard let self else { return }
            self.setAttachments(self.attachments + picked)
        }
    }

    private func removeAttachment(id: UUID) {
        setAttachments(attachments.filter { $0.id != id })
    }

    private func setAttachments(_ newValue: [TeacherChatDraftAttachment]) {
        attachments = newValue
        attachmentsView.configure(with: newValue)
        composerView.hasAttachment = !newValue.isEmpty

        let shouldHide = newValue.isEmpty
        guard attachmentsView.isHidden != shouldHide else { return }
        attachmentsView.isHidden = shouldHide
        animateComposerHeightChange()
    }

    private func handleSendFailure(_ error: Error, text: String, attachments: [TeacherChatDraftAttachment]) {
        restoreDraft(text: text, attachments: attachments)
        presentSendError(error)
    }

    private func restoreDraft(text: String, attachments restored: [TeacherChatDraftAttachment]) {
        let currentText = composerView.textView.text ?? ""
        if currentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            composerView.apply(
                text: text,
                placeholder: composerPlaceholder,
                isEditing: false
            )
            TextDrafts.save(text, for: draftKey)
            animateComposerHeightChange()
        }
        if attachments.isEmpty, !restored.isEmpty {
            setAttachments(restored)
        }
    }

    private func presentSendError(_ error: Error) {
        let message = (error as? LocalizedError)?.errorDescription
            ?? error.localizedDescription
        let alert = UIAlertController(
            title: "Не удалось отправить",
            message: message.isEmpty ? "Не удалось отправить сообщение." : message,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}
