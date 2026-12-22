import UIKit

struct ChatBubbleAttachment: Hashable {
    let fileName: String
    let fileURL: URL?
}

struct ChatBubbleReply: Hashable {
    let title: String
    let text: String
    let isPlaceholder: Bool
    var thumbnail: ChatBubbleThumbnail? = nil
}

struct ChatBubbleThumbnail: Hashable {
    let url: URL
    let placeholder: Data?
}

struct ChatBubbleMedia: Hashable {
    let displayURL: URL
    let fullURL: URL
    let pixelSize: CGSize
    let placeholder: Data?
    let uploadProgressKey: String?
    var video: ChatBubbleVideo? = nil
}

struct ChatBubbleVideo: Hashable {
    let source: ChatVideoSource
    let durationMs: Int
    let hasAudio: Bool
    var autoplays: Bool

    var durationText: String {
        Self.durationText(milliseconds: durationMs)
    }

    static func durationText(milliseconds: Int) -> String {
        durationText(seconds: Double(milliseconds) / 1000)
    }

    static func durationText(seconds value: Double) -> String {
        let seconds = value.isFinite ? max(0, Int(value.rounded())) : 0
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let rest = seconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, rest)
        }
        return String(format: "%d:%02d", minutes, rest)
    }
}

enum ChatVideoSource: Hashable {
    case file(URL)
    case remote(URL)
    case messaging(videoID: Int)
}

struct ChatReactionPeer: Hashable {
    let id: String
    let name: String
    let avatarURL: String?
}

struct ChatBubbleReaction: Hashable {
    let key: String
    let emoji: String
    let count: Int
    let isChosen: Bool
    var reactors: [ChatReactionPeer] = []
}

struct ChatBubbleReactions: Hashable {
    let items: [ChatBubbleReaction]
    let isInteractive: Bool
}

struct ChatBubbleViewModel: Hashable {
    let attributedText: NSAttributedString
    let timestampText: String
    let isOutgoing: Bool
    let bubblePosition: ChatBubblePosition
    let attachments: [ChatBubbleAttachment]
    var attachment: ChatBubbleAttachment? { attachments.first }
    let authorName: String?
    let authorColor: UIColor?
    let reply: ChatBubbleReply?
    let media: [ChatBubbleMedia]
    let reactions: ChatBubbleReactions?

    init(
        attributedText: NSAttributedString,
        timestampText: String,
        isOutgoing: Bool,
        bubblePosition: ChatBubblePosition,
        attachment: ChatBubbleAttachment? = nil,
        authorName: String? = nil,
        authorColor: UIColor? = nil,
        reply: ChatBubbleReply? = nil,
        media: [ChatBubbleMedia] = [],
        reactions: ChatBubbleReactions? = nil,
        attachments: [ChatBubbleAttachment]? = nil
    ) {
        self.attributedText = attributedText
        self.timestampText = timestampText
        self.isOutgoing = isOutgoing
        self.bubblePosition = bubblePosition
        self.attachments = attachments ?? attachment.map { [$0] } ?? []
        self.authorName = authorName
        self.authorColor = authorColor
        self.reply = reply
        self.media = media
        self.reactions = reactions.flatMap { $0.items.isEmpty ? nil : $0 }
    }

    var isIncoming: Bool { !isOutgoing }
}
