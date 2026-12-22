import Foundation

struct AnnouncementRichText: Equatable {
    struct Block: Identifiable, Equatable {
        enum Kind: Equatable {
            case heading
            case subheading
            case paragraph
        }

        let id: Int
        let kind: Kind
        let text: AttributedString
    }

    let blocks: [Block]

    var isEmpty: Bool { blocks.isEmpty }
}

extension AnnouncementRichText {
    nonisolated init(markup rawSource: String?) {
        let source = (rawSource ?? "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var blocks: [Block] = []
        var paragraphLines: [Substring] = []

        func flushParagraph() {
            defer { paragraphLines.removeAll(keepingCapacity: true) }
            guard !paragraphLines.isEmpty else { return }
            let text = Self.inlineAttributed(joining: paragraphLines)
            guard !text.characters.isEmpty else { return }
            blocks.append(Block(id: blocks.count, kind: .paragraph, text: text))
        }

        for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
            if let (kind, content) = Self.heading(of: line) {
                flushParagraph()
                let text = Self.inlineAttributed(joining: [content])
                guard !text.characters.isEmpty else { continue }
                blocks.append(Block(id: blocks.count, kind: kind, text: text))
            } else if line.allSatisfy(\.isWhitespace) {
                flushParagraph()
            } else {
                paragraphLines.append(line)
            }
        }
        flushParagraph()

        self.blocks = blocks
    }

    private nonisolated static func heading(of line: Substring) -> (Block.Kind, Substring)? {
        if line.hasPrefix("## ") { return (.subheading, line.dropFirst(3)) }
        if line.hasPrefix("# ") { return (.heading, line.dropFirst(2)) }
        return nil
    }

    private nonisolated static func inlineAttributed(joining lines: [Substring]) -> AttributedString {
        var result = AttributedString()
        for (index, line) in lines.enumerated() {
            if index > 0 { result.append(AttributedString("\n")) }
            result.append(parseInline(String(line)))
        }
        return result
    }

    private nonisolated static func parseInline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false,
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        if let parsed = try? AttributedString(markdown: text, options: options) {
            return parsed.linkingUsernameMentions()
        }
        return AttributedString(text).linkingUsernameMentions()
    }
}
