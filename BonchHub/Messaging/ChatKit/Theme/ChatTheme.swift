import UIKit

enum ChatPalette {
    static let chatBackground = UIColor.systemBackground
    static let incomingFill = UIColor.secondarySystemBackground
    static let outgoingFill = UIColor(rgb: 0x2B7CFF)
    static let bubbleStroke = UIColor(rgb: 0x000000, alpha: 0.0)
    static let incomingPrimaryText = UIColor.label
    static let outgoingPrimaryText = UIColor(rgb: 0xFFFFFF)
    static let incomingSecondaryText = UIColor.secondaryLabel
    static let outgoingSecondaryText = UIColor(rgb: 0xFFFFFF, alpha: 0.76)
    static let incomingAccent = UIColor.label
    static let outgoingAccent = UIColor(rgb: 0x0B5ED7)
    static let incomingAuthorText = UIColor(rgb: 0x2B7CFF)
    static let outgoingAuthorText = UIColor(rgb: 0xFFFFFF)
    static let incomingReplyAccent = UIColor(rgb: 0x2B7CFF)
    static let outgoingReplyAccent = UIColor(rgb: 0xFFFFFF)
    static let incomingHighlightFill = UIColor(rgb: 0x2B7CFF, alpha: 0.18)
    static let outgoingHighlightFill = UIColor(rgb: 0xFFFFFF, alpha: 0.28)
    static let outgoingAttachmentIconFill = UIColor(rgb: 0xFFFFFF, alpha: 0.96)
    static let incomingAttachmentIconTint = UIColor { traitCollection in
        traitCollection.userInterfaceStyle == .dark ? .black : .white
    }
    static let dateChipFill = UIColor.tertiarySystemFill
    static let dateChipText = UIColor.secondaryLabel
    static let listSecondaryText = UIColor.secondaryLabel
    static let pressedOverlay = UIColor.tertiarySystemFill
    static let attachmentIncomingFill = UIColor.tertiarySystemBackground
    static let attachmentOutgoingFill = UIColor(rgb: 0x5AA0FF)

    static let incomingReactionFill = UIColor(rgb: 0x2B7CFF, alpha: 0.12)
    static let incomingReactionText = UIColor(rgb: 0x2B7CFF)
    static let incomingReactionChosenFill = UIColor(rgb: 0x2B7CFF)
    static let incomingReactionChosenText = UIColor(rgb: 0xFFFFFF)
    static let outgoingReactionFill = UIColor(rgb: 0xFFFFFF, alpha: 0.22)
    static let outgoingReactionText = UIColor(rgb: 0xFFFFFF)
    static let outgoingReactionChosenFill = UIColor(rgb: 0xFFFFFF)
    static let outgoingReactionChosenText = UIColor(rgb: 0x2B7CFF)
    static let mediaFooterFill = UIColor(white: 0, alpha: 0.35)
    static let mediaFooterText = UIColor(rgb: 0xFFFFFF)
}

enum ChatLayout {
    static let mainRadius: CGFloat = 16
    static let mergedRadius: CGFloat = 8
    static let bubbleHorizontalInset: CGFloat = 8
    static let bubbleVerticalSpacing: CGFloat = 2
    static let bubbleOuterSpacing: CGFloat = 10
    static let bottomContentInset: CGFloat = 16
    static let textTopInset: CGFloat = 6
    static let textBottomInset: CGFloat = 6
    static let textHorizontalInset: CGFloat = 11
    static let tailWidth: CGFloat = 6

    static let replyCornerRadius: CGFloat = 4
    static let replyStripeWidth: CGFloat = 3
    static let replyBackgroundAlpha: CGFloat = 0.1
    static let replyTextLeadingInset: CGFloat = 11
    static let replyTextTrailingInset: CGFloat = 6
    static let replyVerticalInset: CGFloat = 3
    static let replyBottomSpacing: CGFloat = 6

    static func maximumBubbleWidth(for availableWidth: CGFloat) -> CGFloat {
        if availableWidth > 680 {
            return floor(availableWidth * 0.65)
        }
        return min(availableWidth - 36.0, floor(availableWidth * 0.85))
    }

    static func bubbleContentInsets(
        isIncoming: Bool,
        bubblePosition: ChatBubblePosition
    ) -> UIEdgeInsets {
        let leadingTailInset = isIncoming ? tailWidth : 0
        let trailingTailInset = isIncoming ? 0 : tailWidth

        return UIEdgeInsets(
            top: textTopInset,
            left: textHorizontalInset + leadingTailInset,
            bottom: textBottomInset,
            right: textHorizontalInset + trailingTailInset
        )
    }
}

func teacherChatBubbleArguments(
    incoming: Bool,
    bubblePosition: ChatBubblePosition
) -> (topLeftRadius: CGFloat, topRightRadius: CGFloat, bottomLeftRadius: CGFloat, bottomRightRadius: CGFloat, drawTail: Bool) {
    let maxCornerRadius = ChatLayout.mainRadius
    let minCornerRadius = ChatLayout.mergedRadius
    var topLeftRadius: CGFloat
    var topRightRadius: CGFloat
    var bottomLeftRadius: CGFloat
    var bottomRightRadius: CGFloat
    var drawTail: Bool

    switch bubblePosition {
    case .single:
        topLeftRadius = maxCornerRadius
        topRightRadius = maxCornerRadius
        bottomLeftRadius = maxCornerRadius
        bottomRightRadius = maxCornerRadius
        drawTail = true
    case .top:
        topLeftRadius = maxCornerRadius
        topRightRadius = maxCornerRadius
        bottomLeftRadius = maxCornerRadius
        bottomRightRadius = minCornerRadius
        drawTail = false
    case .middle:
        topLeftRadius = maxCornerRadius
        topRightRadius = minCornerRadius
        bottomLeftRadius = maxCornerRadius
        bottomRightRadius = minCornerRadius
        drawTail = false
    case .bottom:
        topLeftRadius = maxCornerRadius
        topRightRadius = minCornerRadius
        bottomLeftRadius = maxCornerRadius
        bottomRightRadius = maxCornerRadius
        drawTail = true
    case .detachedTop, .detachedMiddle, .detachedBottom:
        topLeftRadius = maxCornerRadius
        topRightRadius = maxCornerRadius
        bottomLeftRadius = maxCornerRadius
        bottomRightRadius = maxCornerRadius
        drawTail = bubblePosition == .detachedBottom
    }

    if incoming {
        swap(&topLeftRadius, &topRightRadius)
        swap(&bottomLeftRadius, &bottomRightRadius)
    }

    return (topLeftRadius, topRightRadius, bottomLeftRadius, bottomRightRadius, drawTail)
}

extension UIColor {
    convenience init(rgb: UInt32, alpha: CGFloat = 1.0) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255.0,
            green: CGFloat((rgb >> 8) & 0xFF) / 255.0,
            blue: CGFloat(rgb & 0xFF) / 255.0,
            alpha: alpha
        )
    }
}
