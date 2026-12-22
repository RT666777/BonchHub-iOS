import UIKit

extension NSAttributedString.Key {
    static let chatBubbleLink = NSAttributedString.Key("ChatBubbleLinkURL")
}

enum ChatLinkStyling {
    private static let linkDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    static func apply(to attributed: NSMutableAttributedString, linkColor: UIColor) {
        guard attributed.length > 0 else { return }

        let text = attributed.string

        if let linkDetector {
            let fullRange = NSRange(text.startIndex..., in: text)
            linkDetector.enumerateMatches(in: text, options: [], range: fullRange) { match, _, _ in
                guard let match, let url = match.url else { return }
                attributed.addAttributes(
                    [
                        .chatBubbleLink: url,
                        .foregroundColor: linkColor,
                        .underlineStyle: NSUnderlineStyle.single.rawValue
                    ],
                    range: match.range
                )
            }
        }

        applyMentions(to: attributed, text: text, linkColor: linkColor)
    }

    private static func applyMentions(
        to attributed: NSMutableAttributedString,
        text: String,
        linkColor: UIColor
    ) {
        for mention in Username.mentions(in: text) {
            guard mention.range.location + mention.range.length <= attributed.length,
                  attributed.attribute(.chatBubbleLink, at: mention.range.location, effectiveRange: nil) == nil,
                  let url = URL(string: Username.link(for: mention.username))
            else {
                continue
            }
            attributed.addAttributes(
                [.chatBubbleLink: url, .foregroundColor: linkColor],
                range: mention.range
            )
        }
    }
}

extension NSAttributedString {
    var chatBubbleLinks: [URL] {
        var links: [URL] = []
        enumerateAttribute(.chatBubbleLink, in: NSRange(location: 0, length: length)) { value, _, _ in
            if let url = value as? URL, !links.contains(url) {
                links.append(url)
            }
        }
        return links
    }
}
