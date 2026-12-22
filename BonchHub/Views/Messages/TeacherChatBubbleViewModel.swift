import UIKit

extension ChatBubbleViewModel {
    init(teacherItem item: TeacherChatTimelineMessageItem) {
        let message = item.message
        let isIncoming = !message.isOutgoing

        self.init(
            attributedText: TeacherChatBubbleText.make(for: message, isIncoming: isIncoming),
            timestampText: message.bubbleTimestamp,
            isOutgoing: message.isOutgoing,
            bubblePosition: item.bubblePosition,
            attachments: message.message.attachments.map {
                ChatBubbleAttachment(fileName: $0.fileName, fileURL: $0.resolvedURL)
            }
        )
    }
}

private enum TeacherChatBubbleText {
    static func make(for message: TeacherChatMessageItem, isIncoming: Bool) -> NSAttributedString {
        let primaryColor = isIncoming ? ChatPalette.incomingPrimaryText : ChatPalette.outgoingPrimaryText
        let subject = message.subjectText
        let body = message.bodyText

        let attributed = NSMutableAttributedString()

        let regularAttributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 17, weight: .regular),
            .foregroundColor: primaryColor
        ]

        if !body.isEmpty, bodyContainsSubjectPrefix(subject: subject, body: body) {
            attributed.append(bodyText(body, markdown: message.bodyMarkdown, attributes: regularAttributes, isIncoming: isIncoming))
            applyLinkStyling(to: attributed, isIncoming: isIncoming)
            return attributed
        }

        if !subject.isEmpty {
            attributed.append(
                NSAttributedString(
                    string: subject,
                    attributes: [
                        .font: UIFont.systemFont(ofSize: 17, weight: .semibold),
                        .foregroundColor: primaryColor
                    ]
                )
            )
        }

        if !body.isEmpty && body != subject {
            if attributed.length > 0 {
                attributed.append(NSAttributedString(string: "\n"))
            }
            attributed.append(bodyText(body, markdown: message.bodyMarkdown, attributes: regularAttributes, isIncoming: isIncoming))
        } else if attributed.length == 0 && !body.isEmpty {
            attributed.append(bodyText(body, markdown: message.bodyMarkdown, attributes: regularAttributes, isIncoming: isIncoming))
        }

        applyLinkStyling(to: attributed, isIncoming: isIncoming)
        return attributed
    }

    private static func bodyText(
        _ body: String,
        markdown: String?,
        attributes: [NSAttributedString.Key: Any],
        isIncoming: Bool
    ) -> NSAttributedString {
        guard let markdown, !markdown.isEmpty else {
            return NSAttributedString(string: body, attributes: attributes)
        }
        let text = LKMessageText(markdown: markdown, plain: body)
        guard !text.isEmpty else { return NSAttributedString(string: body, attributes: attributes) }

        let base = attributes[.font] as? UIFont ?? .systemFont(ofSize: 17)
        let result = NSMutableAttributedString()
        for run in text.runs {
            var runAttributes = attributes
            runAttributes[.font] = font(base, bold: run.isBold, italic: run.isItalic)
            if let link = run.link {
                runAttributes[.chatBubbleLink] = link
                runAttributes[.foregroundColor] = isIncoming ? UIColor.systemBlue : UIColor.white
                runAttributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            result.append(NSAttributedString(string: run.text, attributes: runAttributes))
        }
        return result
    }

    private static func font(_ base: UIFont, bold: Bool, italic: Bool) -> UIFont {
        guard bold || italic else { return base }
        var traits = base.fontDescriptor.symbolicTraits
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        guard let descriptor = base.fontDescriptor.withSymbolicTraits(traits) else { return base }
        return UIFont(descriptor: descriptor, size: base.pointSize)
    }

    private static func applyLinkStyling(to attributed: NSMutableAttributedString, isIncoming: Bool) {
        ChatLinkStyling.apply(to: attributed, linkColor: isIncoming ? .systemBlue : .white)
    }

    private static func bodyContainsSubjectPrefix(subject: String, body: String) -> Bool {
        guard !subject.isEmpty else { return true }

        func normalized(_ value: String) -> String {
            value
                .folding(options: .caseInsensitive, locale: .current)
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return normalized(body).hasPrefix(normalized(subject))
    }
}
