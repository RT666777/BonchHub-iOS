import Foundation

nonisolated struct LKMessageText: Hashable, Sendable {
    struct Run: Hashable, Sendable {
        let text: String
        let isBold: Bool
        let isItalic: Bool
        let link: URL?
    }

    struct Link: Hashable, Sendable {
        let url: URL
        let label: String?

        var title: String {
            if let label { return label }
            if url.scheme?.lowercased() == "mailto" {
                return String(url.absoluteString.dropFirst("mailto:".count))
            }
            guard let host = url.host(percentEncoded: false) else { return url.absoluteString }
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
    }

    let runs: [Run]
    let plainText: String
    let links: [Link]

    var isEmpty: Bool { plainText.isEmpty }

    static let empty = LKMessageText(runs: [], plainText: "", links: [])

    private init(runs: [Run], plainText: String, links: [Link]) {
        self.runs = runs
        self.plainText = plainText
        self.links = links
    }

    init(markdown: String?, plain: String) {
        let base = Self.parse(markdown: markdown) ?? [Run(text: plain, isBold: false, isItalic: false, link: nil)]
        let trimmed = Self.trimmed(base)

        let text = trimmed.map(\.text).joined()
        guard text.contains(where: { $0.isLetter || $0.isNumber }) else {
            self = .empty
            return
        }

        let runs = Self.detectingLinks(in: trimmed)
        self.init(runs: runs, plainText: runs.map(\.text).joined(), links: Self.links(in: runs))
    }

    private static let parsingOptions = AttributedString.MarkdownParsingOptions(
        allowsExtendedAttributes: false,
        interpretedSyntax: .inlineOnlyPreservingWhitespace,
        failurePolicy: .returnPartiallyParsedIfPossible
    )

    private static func parse(markdown: String?) -> [Run]? {
        guard let markdown, !markdown.isEmpty,
              let attributed = try? AttributedString(markdown: markdown, options: parsingOptions) else {
            return nil
        }

        return attributed.runs.map { run in
            let intent = run.inlinePresentationIntent ?? []
            return Run(
                text: String(attributed[run.range].characters),
                isBold: intent.contains(.stronglyEmphasized),
                isItalic: intent.contains(.emphasized),
                link: run.link.flatMap(allowedLink)
            )
        }
    }

    private static func allowedLink(_ url: URL) -> URL? {
        switch url.scheme?.lowercased() {
        case "http", "https", "mailto": return url
        default: return nil
        }
    }

    private static func trimmed(_ runs: [Run]) -> [Run] {
        var runs = runs.filter { !$0.text.isEmpty }
        while let first = runs.first {
            let text = String(first.text.drop(while: \.isWhitespace))
            if text.isEmpty { runs.removeFirst(); continue }
            runs[0] = first.replacingText(text)
            break
        }
        while let last = runs.last {
            let text = String(last.text.reversed().drop(while: \.isWhitespace).reversed())
            if text.isEmpty { runs.removeLast(); continue }
            runs[runs.count - 1] = last.replacingText(text)
            break
        }
        return runs
    }

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    private static func detectingLinks(in runs: [Run]) -> [Run] {
        guard let detector else { return runs }

        return runs.flatMap { run -> [Run] in
            guard run.link == nil else { return [run] }

            let text = run.text as NSString
            let matches = detector.matches(in: run.text, range: NSRange(location: 0, length: text.length))
            guard !matches.isEmpty else { return [run] }

            var pieces: [Run] = []
            var cursor = 0
            for match in matches {
                guard let url = match.url.flatMap(allowedLink), match.range.location >= cursor else { continue }
                if match.range.location > cursor {
                    pieces.append(run.replacingText(text.substring(with: NSRange(location: cursor, length: match.range.location - cursor))))
                }
                pieces.append(Run(text: text.substring(with: match.range), isBold: run.isBold, isItalic: run.isItalic, link: url))
                cursor = match.range.location + match.range.length
            }
            if cursor < text.length {
                pieces.append(run.replacingText(text.substring(from: cursor)))
            }
            return pieces
        }
    }

    private static func links(in runs: [Run]) -> [Link] {
        var result: [Link] = []
        var seen = Set<URL>()
        var index = 0

        while index < runs.count {
            guard let url = runs[index].link else { index += 1; continue }
            var label = ""
            while index < runs.count, runs[index].link == url {
                label += runs[index].text
                index += 1
            }
            guard seen.insert(url).inserted else { continue }
            result.append(Link(url: url, label: meaningfulLabel(label, for: url)))
        }
        return result
    }

    private static func meaningfulLabel(_ label: String, for url: URL) -> String? {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let address = url.absoluteString.lowercased()
        let candidate = trimmed.lowercased()
        let spellings = [
            address,
            address.replacingOccurrences(of: "mailto:", with: ""),
            address.replacingOccurrences(of: "https://", with: ""),
            address.replacingOccurrences(of: "http://", with: "")
        ]
        let isAddress = spellings.contains { $0 == candidate || $0 == candidate + "/" }
            || candidate.hasPrefix("http://") || candidate.hasPrefix("https://") || candidate.hasPrefix("www.")
        return isAddress ? nil : trimmed
    }
}

private extension LKMessageText.Run {
    nonisolated func replacingText(_ text: String) -> Self {
        Self(text: text, isBold: isBold, isItalic: isItalic, link: link)
    }
}
