import Foundation

nonisolated enum ChatReactionCatalog {
    static let quick: [String] = ["👍", "👎", "❤️", "🔥", "💩", "🍌", "🌭"]
    static let extra: [String] = ["🤡", "💀", "🎓", "🤓", "🤔", "🫩", "🤯", "😱", "🙏"]
    static var all: [String] { quick + extra }
    static let doubleTap = "❤️"

    static func canonical(_ emoji: String) -> String {
        String(String.UnicodeScalarView(emoji.unicodeScalars.filter {
            $0.value != 0xFE0F && $0.value != 0xFE0E
        }))
    }

    static func display(for canonicalEmoji: String) -> String {
        if let known = all.first(where: { canonical($0) == canonicalEmoji }) {
            return known
        }
        let scalars = canonicalEmoji.unicodeScalars
        if scalars.count == 1, let scalar = scalars.first, !scalar.properties.isEmojiPresentation {
            return canonicalEmoji + "\u{FE0F}"
        }
        return canonicalEmoji
    }
}
