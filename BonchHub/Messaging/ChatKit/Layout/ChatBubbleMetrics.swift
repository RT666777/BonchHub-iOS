import UIKit

struct ChatBubbleMetrics: Equatable {
    let size: CGSize
    let contentInsets: UIEdgeInsets
    let reply: ChatBubbleReplyMetrics?
    let authorFrame: CGRect?
    let textFrame: CGRect?
    let footerFrame: CGRect
    let isFooterInline: Bool
    let attachmentFrames: [CGRect]
    var attachmentFrame: CGRect? { attachmentFrames.first }
    let hasLinks: Bool
    let textLayoutWidth: CGFloat
    let mediaFrame: CGRect?
    let mediaItemFrames: [CGRect]
    let mediaCornerRadii: [ChatCornerRadii]
    let footerBackgroundFrame: CGRect?
    let reactionFrames: [CGRect]

    var isFooterOverMedia: Bool { footerBackgroundFrame != nil }
}

struct ChatCornerRadii: Equatable {
    var topLeft: CGFloat
    var topRight: CGFloat
    var bottomLeft: CGFloat
    var bottomRight: CGFloat

    func restricted(to position: ChatMosaicItemPosition) -> ChatCornerRadii {
        ChatCornerRadii(
            topLeft: position.contains([.top, .left]) ? topLeft : 0,
            topRight: position.contains([.top, .right]) ? topRight : 0,
            bottomLeft: position.contains([.bottom, .left]) ? bottomLeft : 0,
            bottomRight: position.contains([.bottom, .right]) ? bottomRight : 0
        )
    }
}

enum ChatMediaLayout {
    static let maximumSize = CGSize(width: 300, height: 380)
    static let minimumSize = CGSize(width: 170, height: 74)
    static let inset: CGFloat = 2
    static let footerInsets = UIEdgeInsets(top: 2, left: 6, bottom: 2, right: 6)
    static let footerMargin: CGFloat = 6

    static func albumMaximumSize(maximumWidth: CGFloat) -> CGSize {
        let width = max(1, maximumWidth)
        guard width < maximumSize.width else { return maximumSize }
        return CGSize(width: width, height: floor(maximumSize.height * width / maximumSize.width))
    }

    static func displaySize(for pixelSize: CGSize, maximumWidth: CGFloat) -> CGSize {
        let maxWidth = max(1, min(maximumSize.width, maximumWidth))
        guard pixelSize.width > 0, pixelSize.height > 0 else {
            return CGSize(width: maxWidth, height: floor(maxWidth * 0.75))
        }
        let scale = min(maxWidth / pixelSize.width, maximumSize.height / pixelSize.height)
        let width = max(floor(pixelSize.width * scale), min(minimumSize.width, maxWidth))
        let height = max(floor(pixelSize.height * scale), minimumSize.height)
        return CGSize(width: width, height: height)
    }
}

enum ChatReactionLayout {
    static let buttonHeight: CGFloat = 30
    static let sideInset: CGFloat = 11
    static let emojiBoxSide: CGFloat = 20
    static let countSpacing: CGFloat = 2
    static let countOrigin: CGFloat = 36
    static let itemSpacing: CGFloat = 6
    static let lineSpacing: CGFloat = 6
    static let topSpacing: CGFloat = 6
    static let emojiFont = UIFont.systemFont(ofSize: 17)
    static let countFont = UIFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)

    static func countText(_ count: Int) -> String {
        guard count >= 1000 else { return "\(count)" }
        let thousands = Double(count) / 1000
        let rounded = (thousands * 10).rounded(.down) / 10
        let text = rounded == rounded.rounded(.down)
            ? String(format: "%.0f", rounded)
            : String(format: "%.1f", rounded).replacingOccurrences(of: ".", with: ",")
        return text + "K"
    }

    static let avatarSide: CGFloat = 24
    static let avatarLeadingSpacing: CGFloat = 4
    static let avatarOverlap: CGFloat = 10
    static let avatarCutoutInset: CGFloat = 1.5
    static let maxAvatars = 3

    static func showsAvatars(_ reaction: ChatBubbleReaction) -> Bool {
        !reaction.reactors.isEmpty
            && reaction.reactors.count == reaction.count
            && reaction.count <= maxAvatars
    }

    static func avatarFrames(count: Int) -> [CGRect] {
        let originX = sideInset + emojiBoxSide + avatarLeadingSpacing
        let y = floor((buttonHeight - avatarSide) / 2)
        return (0..<count).map { index in
            CGRect(
                x: originX + CGFloat(index) * (avatarSide - avatarOverlap),
                y: y,
                width: avatarSide,
                height: avatarSide
            )
        }
    }

    static func buttonSize(for reaction: ChatBubbleReaction) -> CGSize {
        if showsAvatars(reaction) {
            let extra = CGFloat(reaction.reactors.count - 1) * 12
            let single: CGFloat = reaction.reactors.count == 1 ? 2 : 0
            return CGSize(
                width: sideInset + emojiBoxSide + sideInset + avatarLeadingSpacing + avatarSide + extra - single,
                height: buttonHeight
            )
        }
        let countWidth = ceil((countText(reaction.count) as NSString).size(withAttributes: [.font: countFont]).width)
        return CGSize(
            width: sideInset + emojiBoxSide + countSpacing + countWidth + sideInset,
            height: buttonHeight
        )
    }

    static func layout(
        _ reactions: [ChatBubbleReaction],
        maximumWidth: CGFloat
    ) -> (frames: [CGRect], size: CGSize, lastRowWidth: CGFloat) {
        var frames: [CGRect] = []
        frames.reserveCapacity(reactions.count)
        var rowWidth: CGFloat = 0
        var rowY: CGFloat = 0
        var width: CGFloat = 0

        for reaction in reactions {
            let size = buttonSize(for: reaction)
            if rowWidth > 0, rowWidth + itemSpacing + size.width > maximumWidth {
                width = max(width, rowWidth)
                rowY += buttonHeight + lineSpacing
                rowWidth = 0
            }
            let x = rowWidth > 0 ? rowWidth + itemSpacing : 0
            frames.append(CGRect(x: x, y: rowY, width: size.width, height: size.height))
            rowWidth = x + size.width
        }
        width = max(width, rowWidth)
        let height = frames.isEmpty ? 0 : rowY + buttonHeight
        return (frames, CGSize(width: width, height: height), rowWidth)
    }
}

struct ChatBubbleReplyMetrics: Equatable {
    let frame: CGRect
    let titleFrame: CGRect
    let textFrame: CGRect
    var imageFrame: CGRect? = nil

    static var imageSide: CGFloat {
        ceil(ChatBubbleLayoutEngine.replyTitleFont.lineHeight) * 2
    }
    static let imageOrigin = CGPoint(x: 9, y: 4)
    static let imageCornerRadius: CGFloat = 4
    static let imageTextSpacing: CGFloat = 6

    static func textInset(hasImage: Bool) -> CGFloat {
        hasImage
            ? imageOrigin.x + imageSide + imageTextSpacing
            : ChatLayout.replyTextLeadingInset
    }

    static func naturalWidth(title: String, text: String, hasImage: Bool = false) -> CGFloat {
        let titleWidth = ceil((title as NSString).size(withAttributes: [.font: ChatBubbleLayoutEngine.replyTitleFont]).width)
        let textWidth = ceil((text as NSString).size(withAttributes: [.font: ChatBubbleLayoutEngine.replyTextFont]).width)
        return max(titleWidth, textWidth)
            + textInset(hasImage: hasImage)
            + ChatLayout.replyTextTrailingInset
    }

    static var height: CGFloat {
        ceil(ChatBubbleLayoutEngine.replyTitleFont.lineHeight)
            + ceil(ChatBubbleLayoutEngine.replyTextFont.lineHeight)
            + ChatLayout.replyVerticalInset * 2
    }

    static func make(origin: CGPoint, width: CGFloat, hasImage: Bool = false) -> ChatBubbleReplyMetrics {
        let titleHeight = ceil(ChatBubbleLayoutEngine.replyTitleFont.lineHeight)
        let textHeight = ceil(ChatBubbleLayoutEngine.replyTextFont.lineHeight)
        let textX = textInset(hasImage: hasImage)
        let lineWidth = max(0, width - textX - ChatLayout.replyTextTrailingInset)
        return ChatBubbleReplyMetrics(
            frame: CGRect(origin: origin, size: CGSize(width: width, height: height)),
            titleFrame: CGRect(
                x: textX,
                y: ChatLayout.replyVerticalInset,
                width: lineWidth,
                height: titleHeight
            ),
            textFrame: CGRect(
                x: textX,
                y: ChatLayout.replyVerticalInset + titleHeight,
                width: lineWidth,
                height: textHeight
            ),
            imageFrame: hasImage
                ? CGRect(origin: imageOrigin, size: CGSize(width: imageSide, height: imageSide))
                : nil
        )
    }

    func offsetBy(dx: CGFloat, dy: CGFloat) -> ChatBubbleReplyMetrics {
        ChatBubbleReplyMetrics(
            frame: frame.offsetBy(dx: dx, dy: dy),
            titleFrame: titleFrame,
            textFrame: textFrame,
            imageFrame: imageFrame
        )
    }
}

enum ChatBubbleLayoutEngine {
    static let footerFont = UIFont.systemFont(ofSize: 11, weight: .regular)
    static let messageFont = UIFont.systemFont(ofSize: 17)
    static let authorFont = UIFont.systemFont(ofSize: 15, weight: .semibold)
    static let replyTitleFont = UIFont.systemFont(ofSize: 14, weight: .semibold)
    static let replyTextFont = UIFont.systemFont(ofSize: 14, weight: .regular)

    static let contentSpacing: CGFloat = 8
    static let inlineFooterSpacing: CGFloat = 5
    static let authorSpacing: CGFloat = 2

    private static let minimumAttachmentContentWidth: CGFloat = 218
    private static let minimumBubbleHeight: CGFloat = 35

    static func metrics(for item: ChatBubbleViewModel, maxBubbleWidth: CGFloat) -> ChatBubbleMetrics {
        let key = CacheKey(
            item: item,
            width: Int(maxBubbleWidth.rounded(.toNearestOrAwayFromZero)),
            contentSizeCategory: UITraitCollection.current.preferredContentSizeCategory
        )

        if let cached = cache.value(for: key) {
            return cached
        }

        let metrics = computeMetrics(for: item, maxBubbleWidth: maxBubbleWidth)
        cache.insert(metrics, for: key)
        return metrics
    }

    private static func computeMetrics(
        for item: ChatBubbleViewModel,
        maxBubbleWidth: CGFloat
    ) -> ChatBubbleMetrics {
        if !item.media.isEmpty {
            return computeMediaMetrics(for: item, maxBubbleWidth: maxBubbleWidth)
        }

        let insets = ChatLayout.bubbleContentInsets(
            isIncoming: item.isIncoming,
            bubblePosition: item.bubblePosition
        )
        let hasAttachment = !item.attachments.isEmpty
        let footerSize = footerSize(for: item.timestampText)
        let authorLineSize: CGSize? = item.authorName.map { Self.authorSize(for: $0) }
        let replyNaturalWidth: CGFloat? = item.reply.map {
            ChatBubbleReplyMetrics.naturalWidth(title: $0.title, text: $0.text, hasImage: $0.thumbnail != nil)
        }
        let contentMaxWidth = max(1, maxBubbleWidth - insets.left - insets.right)

        let text: ChatTextMeasure.Measurement? = item.attributedText.length > 0
            ? ChatTextMeasure.measure(attributedText: item.attributedText, maxWidth: contentMaxWidth)
            : nil

        let reactions = item.reactions.map {
            ChatReactionLayout.layout($0.items, maximumWidth: contentMaxWidth)
        }

        let footerBoxWidth = footerSize.width + inlineFooterSpacing

        let isFooterInline = !hasAttachment
            && reactions == nil
            && (text.map { $0.trailingLineWidth + footerBoxWidth <= contentMaxWidth } ?? false)
        let isFooterBesideReactions = reactions.map {
            $0.lastRowWidth + footerBoxWidth <= contentMaxWidth
        } ?? false

        var contentWidth = footerBoxWidth
        if isFooterInline, let text {
            contentWidth += text.trailingLineWidth
        }
        if let reactions {
            contentWidth = max(contentWidth, reactions.size.width)
            if isFooterBesideReactions {
                contentWidth = max(contentWidth, reactions.lastRowWidth + footerBoxWidth)
            }
        }

        if let text {
            contentWidth = max(contentWidth, text.longestLineWidth)
        }
        if let authorLineSize {
            contentWidth = max(contentWidth, authorLineSize.width)
        }
        if let replyNaturalWidth {
            contentWidth = max(contentWidth, replyNaturalWidth)
        }
        if hasAttachment {
            contentWidth = max(contentWidth, minimumAttachmentContentWidth)
        }

        let bubbleWidth = ceil(min(maxBubbleWidth, contentWidth + insets.left + insets.right))
        let contentAreaWidth = max(0, bubbleWidth - insets.left - insets.right)

        let textHeight = text?.height ?? 0
        let textRowHeight = text == nil
            ? 0
            : (isFooterInline ? max(textHeight, footerSize.height) : textHeight)

        var y: CGFloat = 0

        var replyMetrics: ChatBubbleReplyMetrics?
        if let reply = item.reply {
            replyMetrics = ChatBubbleReplyMetrics.make(
                origin: CGPoint(x: 0, y: y),
                width: contentAreaWidth,
                hasImage: reply.thumbnail != nil
            )
            y += ChatBubbleReplyMetrics.height
            if authorLineSize != nil || text != nil || hasAttachment || reactions != nil {
                y += ChatLayout.replyBottomSpacing
            }
        }

        var authorFrame: CGRect?
        if let authorLineSize {
            authorFrame = CGRect(x: 0, y: y, width: contentAreaWidth, height: authorLineSize.height)
            y += authorLineSize.height
            if text != nil { y += authorSpacing }
        }

        var textFrame: CGRect?
        var inlineFooterFrame: CGRect?
        if text != nil {
            textFrame = CGRect(x: 0, y: y, width: contentAreaWidth, height: textHeight)
            if isFooterInline {
                inlineFooterFrame = CGRect(
                    x: contentAreaWidth - footerSize.width,
                    y: y + textRowHeight - footerSize.height,
                    width: footerSize.width,
                    height: footerSize.height
                )
            }
            y += textRowHeight
        }

        var attachmentFrames: [CGRect] = []
        for attachment in item.attachments {
            if authorFrame != nil || textFrame != nil || !attachmentFrames.isEmpty { y += contentSpacing }
            let attachmentHeight = ChatAttachmentView.height(for: attachment.fileName, width: contentAreaWidth)
            attachmentFrames.append(CGRect(x: 0, y: y, width: contentAreaWidth, height: attachmentHeight))
            y += attachmentHeight
        }

        var reactionFrames: [CGRect] = []
        if let reactions {
            if authorFrame != nil || textFrame != nil || !attachmentFrames.isEmpty {
                y += ChatReactionLayout.topSpacing
            }
            reactionFrames = reactions.frames.map { $0.offsetBy(dx: 0, dy: y) }
            y += reactions.size.height
            if isFooterBesideReactions, let lastRow = reactionFrames.last {
                inlineFooterFrame = CGRect(
                    x: contentAreaWidth - footerSize.width,
                    y: floor(lastRow.midY - footerSize.height / 2),
                    width: footerSize.width,
                    height: footerSize.height
                )
            }
        }

        let footerFrame: CGRect
        if let inlineFooterFrame {
            footerFrame = inlineFooterFrame
        } else {
            if hasAttachment && reactions == nil { y += contentSpacing }
            if reactions != nil { y += 2 }
            footerFrame = CGRect(
                x: contentAreaWidth - footerSize.width,
                y: y,
                width: footerSize.width,
                height: footerSize.height
            )
            y += footerSize.height
        }

        let naturalHeight = ceil(y + insets.top + insets.bottom)
        var contentOrigin = CGPoint(x: insets.left, y: insets.top)
        if minimumBubbleHeight > naturalHeight + 2 {
            contentOrigin.y += floor((minimumBubbleHeight - naturalHeight) / 2)
        }

        return ChatBubbleMetrics(
            size: CGSize(width: bubbleWidth, height: max(minimumBubbleHeight, naturalHeight)),
            contentInsets: insets,
            reply: replyMetrics?.offsetBy(dx: contentOrigin.x, dy: contentOrigin.y),
            authorFrame: authorFrame?.offsetBy(dx: contentOrigin.x, dy: contentOrigin.y),
            textFrame: textFrame?.offsetBy(dx: contentOrigin.x, dy: contentOrigin.y),
            footerFrame: footerFrame.offsetBy(dx: contentOrigin.x, dy: contentOrigin.y),
            isFooterInline: isFooterInline,
            attachmentFrames: attachmentFrames.map { $0.offsetBy(dx: contentOrigin.x, dy: contentOrigin.y) },
            hasLinks: containsLink(item.attributedText),
            textLayoutWidth: contentAreaWidth,
            mediaFrame: nil,
            mediaItemFrames: [],
            mediaCornerRadii: [],
            footerBackgroundFrame: nil,
            reactionFrames: reactionFrames.map { $0.offsetBy(dx: contentOrigin.x, dy: contentOrigin.y) }
        )
    }

    private static func computeMediaMetrics(
        for item: ChatBubbleViewModel,
        maxBubbleWidth: CGFloat
    ) -> ChatBubbleMetrics {
        let insets = ChatLayout.bubbleContentInsets(
            isIncoming: item.isIncoming,
            bubblePosition: item.bubblePosition
        )
        let tailWidth = ChatLayout.tailWidth
        let chromeWidth = ChatMediaLayout.inset * 2 + tailWidth
        let availableMediaWidth = maxBubbleWidth - chromeWidth

        let blockItems: [ChatMosaicLayout.Item]
        let blockSize: CGSize
        if item.media.count == 1 {
            let size = ChatMediaLayout.displaySize(
                for: item.media[0].pixelSize,
                maximumWidth: availableMediaWidth
            )
            blockItems = [
                ChatMosaicLayout.Item(
                    frame: CGRect(origin: .zero, size: size),
                    position: [.top, .bottom, .left, .right]
                )
            ]
            blockSize = size
        } else {
            let mosaic = ChatMosaicLayout.layout(
                maxSize: ChatMediaLayout.albumMaximumSize(maximumWidth: availableMediaWidth),
                itemSizes: item.media.map { media in
                    media.pixelSize.width > 0 && media.pixelSize.height > 0
                        ? media.pixelSize
                        : CGSize(width: 256, height: 256)
                }
            )
            blockItems = mosaic.items
            blockSize = mosaic.size
        }

        let bubbleWidth = blockSize.width + chromeWidth
        let contentAreaWidth = max(1, bubbleWidth - insets.left - insets.right)
        let mediaX = ChatMediaLayout.inset + (item.isIncoming ? tailWidth : 0)

        let footerSize = footerSize(for: item.timestampText)
        let footerBoxWidth = footerSize.width + inlineFooterSpacing
        let text: ChatTextMeasure.Measurement? = item.attributedText.length > 0
            ? ChatTextMeasure.measure(attributedText: item.attributedText, maxWidth: contentAreaWidth)
            : nil
        let reactions = item.reactions.map {
            ChatReactionLayout.layout($0.items, maximumWidth: contentAreaWidth)
        }

        var y: CGFloat = 0

        var replyMetrics: ChatBubbleReplyMetrics?
        var authorFrame: CGRect?
        if item.reply != nil || item.authorName != nil {
            y = insets.top
            if let reply = item.reply {
                replyMetrics = ChatBubbleReplyMetrics.make(
                    origin: CGPoint(x: insets.left, y: y),
                    width: contentAreaWidth,
                    hasImage: reply.thumbnail != nil
                )
                y += ChatBubbleReplyMetrics.height
                y += item.authorName != nil ? ChatLayout.replyBottomSpacing : 4
            }
            if let authorName = item.authorName {
                let authorHeight = authorSize(for: authorName).height
                authorFrame = CGRect(x: insets.left, y: y, width: contentAreaWidth, height: authorHeight)
                y += authorHeight + 4
            }
        } else {
            y = ChatMediaLayout.inset
        }

        let mediaFrame = CGRect(x: mediaX, y: y, width: blockSize.width, height: blockSize.height)
        let mediaItemFrames = blockItems.map { $0.frame.offsetBy(dx: mediaFrame.minX, dy: mediaFrame.minY) }
        y = mediaFrame.maxY

        var textFrame: CGRect?
        var inlineFooterFrame: CGRect?
        let isFooterInline = reactions == nil
            && (text.map { $0.trailingLineWidth + footerBoxWidth <= contentAreaWidth } ?? false)
        if let text {
            y += ChatLayout.textTopInset
            textFrame = CGRect(x: insets.left, y: y, width: contentAreaWidth, height: text.height)
            let rowHeight = isFooterInline ? max(text.height, footerSize.height) : text.height
            if isFooterInline {
                inlineFooterFrame = CGRect(
                    x: insets.left + contentAreaWidth - footerSize.width,
                    y: y + rowHeight - footerSize.height,
                    width: footerSize.width,
                    height: footerSize.height
                )
            }
            y += rowHeight
        }

        var reactionFrames: [CGRect] = []
        if let reactions {
            y += ChatReactionLayout.topSpacing
            reactionFrames = reactions.frames.map { $0.offsetBy(dx: insets.left, dy: y) }
            y += reactions.size.height
            if reactions.lastRowWidth + footerBoxWidth <= contentAreaWidth, let lastRow = reactionFrames.last {
                inlineFooterFrame = CGRect(
                    x: insets.left + contentAreaWidth - footerSize.width,
                    y: floor(lastRow.midY - footerSize.height / 2),
                    width: footerSize.width,
                    height: footerSize.height
                )
            }
        }

        let hasCaptionArea = text != nil || reactions != nil
        let footerFrame: CGRect
        var footerBackgroundFrame: CGRect?
        let height: CGFloat
        if !hasCaptionArea {
            let footerInsets = ChatMediaLayout.footerInsets
            let background = CGRect(
                x: mediaFrame.maxX - ChatMediaLayout.footerMargin - footerInsets.right - footerSize.width - footerInsets.left,
                y: mediaFrame.maxY - ChatMediaLayout.footerMargin - footerInsets.bottom - footerSize.height - footerInsets.top,
                width: footerSize.width + footerInsets.left + footerInsets.right,
                height: footerSize.height + footerInsets.top + footerInsets.bottom
            )
            footerBackgroundFrame = background
            footerFrame = CGRect(
                x: background.minX + footerInsets.left,
                y: background.minY + footerInsets.top,
                width: footerSize.width,
                height: footerSize.height
            )
            height = mediaFrame.maxY + ChatMediaLayout.inset
        } else if let inlineFooterFrame {
            footerFrame = inlineFooterFrame
            height = y + insets.bottom
        } else {
            if reactions != nil { y += 2 }
            footerFrame = CGRect(
                x: insets.left + contentAreaWidth - footerSize.width,
                y: y,
                width: footerSize.width,
                height: footerSize.height
            )
            height = y + footerSize.height + insets.bottom
        }

        let blockRadii = mediaCornerRadii(
            for: item,
            hasContentAbove: replyMetrics != nil || authorFrame != nil,
            hasContentBelow: hasCaptionArea
        )

        return ChatBubbleMetrics(
            size: CGSize(width: bubbleWidth, height: ceil(height)),
            contentInsets: insets,
            reply: replyMetrics,
            authorFrame: authorFrame,
            textFrame: textFrame,
            footerFrame: footerFrame,
            isFooterInline: isFooterInline,
            attachmentFrames: [],
            hasLinks: containsLink(item.attributedText),
            textLayoutWidth: contentAreaWidth,
            mediaFrame: mediaFrame,
            mediaItemFrames: mediaItemFrames,
            mediaCornerRadii: blockItems.map { blockRadii.restricted(to: $0.position) },
            footerBackgroundFrame: footerBackgroundFrame,
            reactionFrames: reactionFrames
        )
    }

    private static func mediaCornerRadii(
        for item: ChatBubbleViewModel,
        hasContentAbove: Bool,
        hasContentBelow: Bool
    ) -> ChatCornerRadii {
        let bubble = teacherChatBubbleArguments(incoming: item.isIncoming, bubblePosition: item.bubblePosition)
        let tailCornerRadius = ChatLayout.mergedRadius - 2
        var radii = ChatCornerRadii(
            topLeft: bubble.topLeftRadius - 1,
            topRight: bubble.topRightRadius - 1,
            bottomLeft: bubble.bottomLeftRadius - 1,
            bottomRight: bubble.bottomRightRadius - 1
        )
        if bubble.drawTail {
            if item.isIncoming {
                radii.bottomLeft = tailCornerRadius
            } else {
                radii.bottomRight = tailCornerRadius
            }
        }
        if hasContentAbove {
            radii.topLeft = 0
            radii.topRight = 0
        }
        if hasContentBelow {
            radii.bottomLeft = 0
            radii.bottomRight = 0
        }
        return radii
    }

    private static func footerSize(for text: String) -> CGSize {
        let size = (text as NSString).size(withAttributes: [.font: footerFont])
        return CGSize(width: ceil(size.width), height: ceil(footerFont.lineHeight))
    }

    private static func authorSize(for text: String) -> CGSize {
        let size = (text as NSString).size(withAttributes: [.font: authorFont])
        return CGSize(width: ceil(size.width), height: ceil(authorFont.lineHeight))
    }

    private static func containsLink(_ attributedText: NSAttributedString) -> Bool {
        guard attributedText.length > 0 else { return false }

        var found = false
        attributedText.enumerateAttribute(
            .chatBubbleLink,
            in: NSRange(location: 0, length: attributedText.length)
        ) { value, _, stop in
            if value != nil {
                found = true
                stop.pointee = true
            }
        }
        return found
    }

    private struct CacheKey: Hashable {
        let item: ChatBubbleViewModel
        let width: Int
        let contentSizeCategory: UIContentSizeCategory
    }

    private static let cache = BoundedCache<CacheKey, ChatBubbleMetrics>(capacity: 512)
}

final class BoundedCache<Key: Hashable, Value> {
    private final class Node {
        let key: Key
        var value: Value
        weak var previous: Node?
        var next: Node?

        init(key: Key, value: Value) {
            self.key = key
            self.value = value
        }

        deinit {
            var current = next
            next = nil
            while let node = current {
                current = node.next
                node.next = nil
            }
        }
    }

    private var nodes: [Key: Node] = [:]
    private var head: Node?
    private var tail: Node?
    private let capacity: Int

    init(capacity: Int) {
        self.capacity = max(1, capacity)
    }

    deinit {
        removeAll()
    }

    func value(for key: Key) -> Value? {
        guard let node = nodes[key] else { return nil }
        makeMostRecent(node)
        return node.value
    }

    func insert(_ value: Value, for key: Key) {
        if let node = nodes[key] {
            node.value = value
            makeMostRecent(node)
            return
        }

        let node = Node(key: key, value: value)
        nodes[key] = node
        pushFront(node)

        while nodes.count > capacity, let oldest = tail {
            unlink(oldest)
            nodes.removeValue(forKey: oldest.key)
        }
    }

    func removeAll() {
        var node = head
        while let current = node {
            node = current.next
            current.next = nil
            current.previous = nil
        }
        nodes.removeAll()
        head = nil
        tail = nil
    }

    private func makeMostRecent(_ node: Node) {
        guard head !== node else { return }
        unlink(node)
        pushFront(node)
    }

    private func pushFront(_ node: Node) {
        node.previous = nil
        node.next = head
        head?.previous = node
        head = node
        if tail == nil {
            tail = node
        }
    }

    private func unlink(_ node: Node) {
        let previous = node.previous
        let next = node.next

        previous?.next = next
        next?.previous = previous

        if head === node {
            head = next
        }
        if tail === node {
            tail = previous
        }

        node.previous = nil
        node.next = nil
    }
}
