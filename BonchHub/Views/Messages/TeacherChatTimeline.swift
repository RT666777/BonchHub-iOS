import UIKit

struct TeacherChatMessageRow: Hashable {
    let id: String
    let bubble: ChatBubbleViewModel

    var isOutgoing: Bool { bubble.isOutgoing }
    var hasAttachments: Bool { !bubble.attachments.isEmpty }
}

enum TeacherChatRow: Hashable {
    case dateHeader(id: String, title: String)
    case message(TeacherChatMessageRow)
}

extension TeacherChatRow: TimelineRowItem {
    var timelineRowID: String {
        switch self {
        case let .dateHeader(id, _):
            return id
        case let .message(row):
            return row.id
        }
    }
}

@MainActor
final class TeacherChatRowsBuilder {
    private struct BubbleKey: Hashable {
        let item: TeacherChatTimelineMessageItem
        let body: String
        let markdown: String?
    }

    private var bubbles: [BubbleKey: ChatBubbleViewModel] = [:]

    func rows(for thread: TeacherChatThread?) -> [TeacherChatRow] {
        guard let thread else {
            bubbles.removeAll()
            return []
        }

        var nextBubbles: [BubbleKey: ChatBubbleViewModel] = [:]
        nextBubbles.reserveCapacity(thread.messages.count)

        let rows = thread.timelineItems.map { item -> TeacherChatRow in
            switch item {
            case let .dateHeader(id, title):
                return .dateHeader(id: id, title: title)
            case let .message(messageItem):
                let key = BubbleKey(
                    item: messageItem,
                    body: messageItem.message.bodyText,
                    markdown: messageItem.message.bodyMarkdown
                )
                let bubble = bubbles[key] ?? ChatBubbleViewModel(teacherItem: messageItem)
                nextBubbles[key] = bubble
                return .message(TeacherChatMessageRow(id: messageItem.id, bubble: bubble))
            }
        }

        bubbles = nextBubbles
        return rows
    }
}

enum TeacherChatTimelineGeometry {
    static func height(for row: TeacherChatRow, availableWidth: CGFloat) -> CGFloat {
        switch row {
        case .dateHeader:
            return ChatDateHeaderRowView.height
        case let .message(messageRow):
            return ChatMessageRowView.height(
                for: messageRow.bubble,
                maxBubbleWidth: ChatMessageRowView.maximumBubbleWidth(forAvailableWidth: availableWidth)
            )
        }
    }
}
