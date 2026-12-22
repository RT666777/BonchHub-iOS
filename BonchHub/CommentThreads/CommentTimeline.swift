import UIKit

struct CommentRowItem: Identifiable, Hashable {
    let comment: ThreadComment
    let isOutgoing: Bool
    let bubblePosition: ChatBubblePosition
    let showsAuthorName: Bool
    let canReact: Bool

    var id: String { comment.id }

    var timestampText: String {
        ChatDateFormatter.bubbleTimestamp(for: comment.createdAt, rawTime: "")
    }

    var canDelete: Bool { isOutgoing && !comment.isDeleted && !comment.isPending }

    var canReport: Bool { !isOutgoing && !comment.isDeleted }

    var canCopy: Bool {
        !comment.isDeleted && !comment.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

enum CommentTimelineItem: Identifiable, Hashable {
    case dateHeader(id: String, title: String)
    case lead(CommentThreadLead)
    case comment(CommentRowItem)

    var id: String {
        switch self {
        case let .dateHeader(id, _):
            return id
        case let .lead(lead):
            return lead.rowID
        case let .comment(item):
            return item.id
        }
    }
}

extension CommentTimelineItem: TimelineRowItem {
    var timelineRowID: String { id }
}

extension ChatBubbleViewModel {
    init(commentItem: CommentRowItem) {
        self.init(
            attributedText: Self.text(for: commentItem),
            timestampText: commentItem.timestampText,
            isOutgoing: commentItem.isOutgoing,
            bubblePosition: commentItem.bubblePosition,
            authorName: commentItem.showsAuthorName ? commentItem.comment.authorName : nil,
            media: commentItem.comment.photo.map { [Self.media(for: $0)] } ?? [],
            reactions: Self.reactions(for: commentItem)
        )
    }

    init(lead: CommentThreadLead) {
        let body = NSMutableAttributedString(
            string: lead.body,
            attributes: [
                .font: ChatBubbleLayoutEngine.messageFont,
                .foregroundColor: ChatPalette.incomingPrimaryText
            ]
        )
        ChatLinkStyling.apply(to: body, linkColor: .systemBlue)
        let time = ChatDateFormatter.bubbleTimestamp(for: lead.createdAt, rawTime: "")
        let mine = lead.reactions.isMineKnown ? lead.reactions.mine : nil
        self.init(
            attributedText: body,
            timestampText: lead.isEdited ? "изм. \(time)" : time,
            isOutgoing: false,
            bubblePosition: .single,
            authorName: lead.authorName,
            media: lead.photos.map(\.media),
            reactions: lead.reactions.isEmpty ? nil : ChatBubbleReactions(
                items: lead.reactions.counts.map { count in
                    ChatBubbleReaction(
                        key: count.emoji,
                        emoji: ChatReactionCatalog.display(for: count.emoji),
                        count: count.count,
                        isChosen: count.emoji == mine
                    )
                },
                isInteractive: lead.canReact
            )
        )
    }

    private static func media(for photo: CommentPhoto) -> ChatBubbleMedia {
        ChatBubbleMedia(
            displayURL: photo.displayURL,
            fullURL: photo.fullURL,
            pixelSize: CGSize(width: photo.pixelWidth, height: photo.pixelHeight),
            placeholder: photo.placeholder,
            uploadProgressKey: photo.draftID.map(CommentPhotoDraft.progressKey(for:))
        )
    }

    private static func reactions(for commentItem: CommentRowItem) -> ChatBubbleReactions? {
        let reactions = commentItem.comment.reactions
        guard !commentItem.comment.isDeleted, !reactions.isEmpty else { return nil }
        let mine = reactions.isMineKnown ? reactions.mine : nil
        return ChatBubbleReactions(
            items: reactions.counts.map { count in
                ChatBubbleReaction(
                    key: count.emoji,
                    emoji: ChatReactionCatalog.display(for: count.emoji),
                    count: count.count,
                    isChosen: count.emoji == mine
                )
            },
            isInteractive: commentItem.canReact
        )
    }

    private static func text(for commentItem: CommentRowItem) -> NSAttributedString {
        let isOutgoing = commentItem.isOutgoing

        guard !commentItem.comment.isDeleted else {
            let font = UIFont.italicSystemFont(ofSize: ChatBubbleLayoutEngine.messageFont.pointSize)
            return NSAttributedString(
                string: "Комментарий удалён",
                attributes: [
                    .font: font,
                    .foregroundColor: isOutgoing
                        ? ChatPalette.outgoingSecondaryText
                        : ChatPalette.incomingSecondaryText
                ]
            )
        }

        let body = NSMutableAttributedString(
            string: commentItem.comment.body,
            attributes: [
                .font: ChatBubbleLayoutEngine.messageFont,
                .foregroundColor: isOutgoing
                    ? ChatPalette.outgoingPrimaryText
                    : ChatPalette.incomingPrimaryText
            ]
        )
        ChatLinkStyling.apply(to: body, linkColor: isOutgoing ? .white : .systemBlue)
        return body
    }
}

enum CommentTimelineBuilder {
    static func makeItems(comments: [ThreadComment], canReact: Bool) -> [CommentTimelineItem] {
        guard !comments.isEmpty else { return [] }

        let calendar = Calendar.current
        let dayIdentifiers = comments.map { dayIdentifier(for: $0.createdAt, calendar: calendar) }
        let authorKeys = comments.map { authorKey(for: $0) }

        var timeline: [CommentTimelineItem] = []
        timeline.reserveCapacity(comments.count + 4)

        var dayStart = 0
        while dayStart < comments.count {
            let dayIdentifier = dayIdentifiers[dayStart]
            var dayEnd = dayStart + 1
            while dayEnd < comments.count, dayIdentifiers[dayEnd] == dayIdentifier {
                dayEnd += 1
            }

            timeline.append(
                .dateHeader(
                    id: "date-\(dayIdentifier)",
                    title: ChatDateFormatter.sectionTitle(
                        for: comments[dayStart].createdAt,
                        rawDate: ""
                    )
                )
            )

            var runStart = dayStart
            while runStart < dayEnd {
                let authorKey = authorKeys[runStart]
                var runEnd = runStart + 1
                while runEnd < dayEnd, authorKeys[runEnd] == authorKey {
                    runEnd += 1
                }

                let runCount = runEnd - runStart
                for offset in 0..<runCount {
                    let comment = comments[runStart + offset]
                    timeline.append(
                        .comment(
                            CommentRowItem(
                                comment: comment,
                                isOutgoing: comment.isMine,
                                bubblePosition: ChatBubblePosition.position(
                                    offset: offset,
                                    runCount: runCount,
                                    detached: false
                                ),
                                showsAuthorName: !comment.isMine && offset == 0,
                                canReact: canReact && comment.serverID != nil && !comment.isDeleted
                            )
                        )
                    )
                }

                runStart = runEnd
            }

            dayStart = dayEnd
        }

        return timeline
    }

    private static func authorKey(for comment: ThreadComment) -> String {
        if comment.isMine {
            return "me"
        }
        if comment.isAnonymous {
            return "anon:\(comment.id)"
        }
        if let authorUserID = comment.authorUserID {
            return "user:\(authorUserID)"
        }
        return "name:\(comment.authorName)"
    }

    static func dayIdentifier(for date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }
}

enum CommentTimelineGeometry {
    static func height(
        for item: CommentTimelineItem,
        availableWidth: CGFloat
    ) -> CGFloat {
        switch item {
        case .dateHeader:
            return ChatDateHeaderRowView.height
        case let .lead(lead):
            return ChatMessageRowView.height(
                for: ChatBubbleViewModel(lead: lead),
                maxBubbleWidth: ChatMessageRowView.maximumBubbleWidth(forAvailableWidth: availableWidth)
            )
        case let .comment(commentItem):
            return ChatMessageRowView.height(
                for: ChatBubbleViewModel(commentItem: commentItem),
                maxBubbleWidth: ChatMessageRowView.maximumBubbleWidth(forAvailableWidth: availableWidth)
            )
        }
    }
}
