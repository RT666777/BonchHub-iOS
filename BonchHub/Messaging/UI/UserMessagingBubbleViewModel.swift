import UIKit

extension ChatBubbleViewModel {
    init(userItem item: UserMessagingTimelineMessageItem, canReact: Bool = false) {
        self.init(
            attributedText: UserMessagingBubbleText.make(for: item, isIncoming: !item.isOutgoing),
            timestampText: item.timestampText,
            isOutgoing: item.isOutgoing,
            bubblePosition: item.bubblePosition,
            attachment: nil,
            authorName: item.groupSender.flatMap { $0.showsName ? $0.sender.name : nil },
            authorColor: item.groupSender.flatMap {
                $0.showsName ? AvatarPlaceholderStyle.nameColor(for: $0.sender.name) : nil
            },
            reply: item.reply.map(ChatBubbleReply.init(userReply:)),
            media: item.message.isDeleted ? [] : item.message.album.map { photo in
                ChatBubbleMedia(userPhoto: photo, autoplays: item.message.album.count == 1)
            },
            reactions: ChatBubbleReactions(
                items: item.reactions.map { reaction in
                    ChatBubbleReaction(
                        key: reaction.emoji,
                        emoji: ChatReactionCatalog.display(for: reaction.emoji),
                        count: reaction.count,
                        isChosen: reaction.isMine,
                        reactors: reaction.reactors
                    )
                },
                isInteractive: canReact
            )
        )
    }
}

extension ChatBubbleMedia {
    nonisolated init(userPhoto photo: UserMessagePhoto, autoplays: Bool = false) {
        self.init(
            displayURL: photo.previewURL,
            fullURL: photo.fullURL,
            pixelSize: CGSize(width: photo.pixelWidth, height: photo.pixelHeight),
            placeholder: photo.placeholder,
            uploadProgressKey: photo.uploadProgressKey,
            video: photo.bubbleVideo(autoplays: autoplays)
        )
    }
}

extension UserMessagePhoto {
    nonisolated func bubbleVideo(autoplays: Bool) -> ChatBubbleVideo? {
        guard let video else { return nil }
        let source: ChatVideoSource
        if let local = video.localFileURL {
            source = .file(local)
        } else if let serverId {
            source = .messaging(videoID: serverId)
        } else {
            return nil
        }
        return ChatBubbleVideo(source: source, durationMs: video.durationMs, hasAudio: video.hasAudio, autoplays: autoplays)
    }
}

extension ChatBubbleThumbnail {
    nonisolated init(userPhoto photo: UserMessagePhoto) {
        self.init(url: photo.thumbnailURL, placeholder: photo.placeholder)
    }
}

extension ChatBubbleReply {
    nonisolated init(userReply reply: UserMessagingTimelineReply) {
        let body = reply.body?
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = reply.authorName.isEmpty ? "Пользователь" : reply.authorName
        if !reply.isDeleted, reply.photoCount > 0 {
            let videos = min(reply.videoCount, reply.photoCount)
            self.init(
                title: title,
                text: body.isEmpty ? UserMessagePhotoText.label(photos: reply.photoCount - videos, videos: videos) : body,
                isPlaceholder: false,
                thumbnail: reply.photo.map(ChatBubbleThumbnail.init(userPhoto:))
            )
            return
        }
        let isPlaceholder = reply.isDeleted || body.isEmpty
        self.init(
            title: title,
            text: isPlaceholder ? (reply.isDeleted ? "Сообщение удалено" : "Пустое сообщение") : body,
            isPlaceholder: isPlaceholder
        )
    }
}

private enum UserMessagingBubbleText {
    static func make(for item: UserMessagingTimelineMessageItem, isIncoming: Bool) -> NSAttributedString {
        let primaryColor = isIncoming ? ChatPalette.incomingPrimaryText : ChatPalette.outgoingPrimaryText
        let secondaryColor = isIncoming ? ChatPalette.incomingSecondaryText : ChatPalette.outgoingSecondaryText

        let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return NSAttributedString() }

        let attributes: [NSAttributedString.Key: Any]
        if item.message.isDeleted {
            attributes = [
                .font: UIFont.italicSystemFont(ofSize: 17),
                .foregroundColor: secondaryColor
            ]
        } else {
            attributes = [
                .font: UIFont.systemFont(ofSize: 17, weight: .regular),
                .foregroundColor: primaryColor
            ]
        }

        let attributed = NSMutableAttributedString(string: text, attributes: attributes)
        ChatLinkStyling.apply(to: attributed, linkColor: isIncoming ? .systemBlue : .white)
        return attributed
    }
}
