import UIKit

extension UserMessagingTimelineItem: TimelineRowItem {
    var timelineRowID: String { id }
}

enum UserMessagingTimelineGeometry {
    static func height(
        for item: UserMessagingTimelineItem,
        availableWidth: CGFloat
    ) -> CGFloat {
        switch item {
        case .dateHeader:
            return ChatDateHeaderRowView.height
        case let .message(messageItem):
            return ChatMessageRowView.height(
                for: ChatBubbleViewModel(userItem: messageItem),
                maxBubbleWidth: ChatMessageRowView.maximumBubbleWidth(
                    forAvailableWidth: availableWidth,
                    reservesAvatarLane: messageItem.groupSender != nil
                )
            )
        case let .service(serviceItem):
            return ChatServiceMessageRowView.height(
                text: serviceItem.text,
                hasPhoto: serviceItem.photo != nil,
                availableWidth: availableWidth
            )
        }
    }
}
