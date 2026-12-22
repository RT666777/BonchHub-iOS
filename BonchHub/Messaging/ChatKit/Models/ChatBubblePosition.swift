import Foundation

enum ChatBubblePosition: Hashable {
    case single
    case top
    case middle
    case bottom
    case detachedTop
    case detachedMiddle
    case detachedBottom
}

extension ChatBubblePosition {
    static func position(offset: Int, runCount: Int, detached: Bool) -> ChatBubblePosition {
        switch (offset == 0, offset == runCount - 1, detached) {
        case (true, true, _):
            return .single
        case (true, false, false):
            return .top
        case (false, false, false):
            return .middle
        case (false, true, false):
            return .bottom
        case (true, false, true):
            return .detachedTop
        case (false, false, true):
            return .detachedMiddle
        case (false, true, true):
            return .detachedBottom
        }
    }
}
