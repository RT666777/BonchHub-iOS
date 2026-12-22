import Foundation

nonisolated enum LKMessageRenderer {
    struct Rendered: Equatable {
        let plain: String
        let markdown: String
    }

    static let baseURL = URL(string: "https://lk.sut.ru/cabinet/")!

    private static let blockTags: Set<String> = [
        "p", "div", "li", "tr", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "ul", "ol", "table"
    ]
    private static let boldTags: Set<String> = ["b", "strong"]
    private static let italicTags: Set<String> = ["i", "em"]
    private static let skippedTags: Set<String> = ["script", "style", "head", "title"]

    static func render(html: String?) -> Rendered {
        guard let html, !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return Rendered(plain: "", markdown: "")
        }
        let document = LKHTMLParser.parse("<div>\(html)</div>")
        return render(node: document.first("div"))
    }

    static func render(node: LKHTMLNode?) -> Rendered {
        guard let node else { return Rendered(plain: "", markdown: "") }
        var collector = Collector()
        collector.walk(node, bold: false, italic: false, href: nil)
        let runs = normalize(collector.runs)
        return Rendered(plain: runs.map(\.text).joined(), markdown: toMarkdown(runs))
    }

    fileprivate struct Run {
        var text: String
        var bold = false
        var italic = false
        var href: String?

        func sameStyle(_ other: Run) -> Bool {
            bold == other.bold && italic == other.italic && href == other.href
        }
    }

    private struct Collector {
        var runs: [Run] = []
        private var afterBreak = false

        mutating func walk(_ node: LKHTMLNode, bold: Bool, italic: Bool, href: String?) {
            for child in node.children {
                switch child.kind {
                case .text:
                    appendText(child.text, bold: bold, italic: italic, href: href)
                    continue
                case .document:
                    continue
                case .element:
                    break
                }

                let name = child.name
                if LKMessageRenderer.skippedTags.contains(name) { continue }
                if name == "br" {
                    runs.append(Run(text: "\n"))
                    afterBreak = true
                    continue
                }

                let isBlock = LKMessageRenderer.blockTags.contains(name)
                if isBlock { blockEdge() }
                if name == "li" { appendText("• ", bold: bold, italic: italic, href: nil) }

                var childHref = href
                if name == "a" {
                    childHref = LKMessageRenderer.linkTarget(child.attribute("href")) ?? href
                }

                let before = runs.count
                walk(
                    child,
                    bold: bold || LKMessageRenderer.boldTags.contains(name),
                    italic: italic || LKMessageRenderer.italicTags.contains(name),
                    href: childHref
                )
                if name == "a", let childHref, childHref != href {
                    let visible = runs[before...].map(\.text).joined()
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if visible.isEmpty {
                        runs.removeSubrange(before...)
                        appendText(LKMessageRenderer.displayAddress(childHref), bold: bold, italic: italic, href: childHref)
                    }
                }

                if isBlock { blockEdge() }
            }
        }

        private mutating func appendText(_ raw: String, bold: Bool, italic: Bool, href: String?) {
            var value = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            if afterBreak {
                let stripped = String(value.drop { $0 == " " || $0 == "\t" || $0 == "\u{00A0}" })
                if stripped.hasPrefix("\n") {
                    value = String(stripped.dropFirst())
                }
            }
            guard !value.isEmpty else { return }
            if !value.trimmingCharacters(in: CharacterSet(charactersIn: " \t\u{00A0}\n")).isEmpty {
                afterBreak = false
            }
            runs.append(Run(text: value, bold: bold, italic: italic, href: href))
        }

        private mutating func blockEdge() {
            let tail = runs.suffix(2).map(\.text).joined()
            if !runs.isEmpty, !tail.hasSuffix("\n") {
                runs.append(Run(text: "\n"))
            }
            afterBreak = true
        }
    }

    static func linkTarget(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "&amp;", with: "&")
        if value.isEmpty || value.hasPrefix("#") || value.hasPrefix("javascript:") { return nil }
        let lowered = value.lowercased()
        if lowered.hasPrefix("www.") {
            value = "https://" + value
        } else if !(lowered.hasPrefix("http://") || lowered.hasPrefix("https://") || lowered.hasPrefix("mailto:")) {
            let head = value.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
            if head.contains(":") { return nil }
            guard let resolved = URL(string: value, relativeTo: baseURL)?.absoluteString else { return nil }
            value = resolved
        }
        return value
    }

    private static func displayAddress(_ href: String) -> String {
        href.lowercased().hasPrefix("mailto:") ? String(href.dropFirst("mailto:".count)) : href
    }

    private static let horizontalSpace: Set<Character> = [
        " ", "\t", "\u{0C}", "\u{0B}", "\u{00A0}", "\u{2009}", "\u{202F}"
    ]

    private static func normalize(_ input: [Run]) -> [Run] {
        var runs = input
        for index in runs.indices {
            var collapsed = ""
            var previousWasSpace = false
            for character in runs[index].text {
                if horizontalSpace.contains(character) {
                    if !previousWasSpace { collapsed.append(" ") }
                    previousWasSpace = true
                } else {
                    collapsed.append(character)
                    previousWasSpace = false
                }
            }
            runs[index].text = collapsed
        }

        var result: [(Character, Int)] = []
        for (index, run) in runs.enumerated() {
            for character in run.text {
                if character == " " {
                    if result.isEmpty || result.last!.0 == " " || result.last!.0 == "\n" { continue }
                } else if character == "\n" {
                    while let last = result.last, last.0 == " " { result.removeLast() }
                    if result.isEmpty { continue }
                    if result.count >= 2, result[result.count - 1].0 == "\n", result[result.count - 2].0 == "\n" {
                        continue
                    }
                }
                result.append((character, index))
            }
        }
        while let last = result.last, last.0 == " " || last.0 == "\n" { result.removeLast() }

        var merged: [Run] = []
        for (character, index) in result {
            let source = runs[index]
            if let last = merged.last, last.sameStyle(source) {
                merged[merged.count - 1].text.append(character)
            } else {
                merged.append(Run(text: String(character), bold: source.bold, italic: source.italic, href: source.href))
            }
        }
        return merged
    }

    private static func toMarkdown(_ runs: [Run]) -> String {
        var parts: [String] = []
        var index = 0
        while index < runs.count {
            let run = runs[index]
            if let href = run.href {
                var label = ""
                while index < runs.count, runs[index].href == href {
                    let part = runs[index]
                    label += styled(Run(text: part.text.replacingOccurrences(of: "\n", with: " "), bold: part.bold, italic: part.italic))
                    index += 1
                }
                parts.append("[\(label)](<\(escapeDestination(href))>)")
                continue
            }
            parts.append(styled(run))
            index += 1
        }
        return parts.joined()
    }

    private static let markdownSpecial: Set<Character> = ["\\", "`", "*", "_", "[", "]", "<", ">", "&", "~"]

    private static func escape(_ line: Substring) -> String {
        var escaped = ""
        for character in line {
            if markdownSpecial.contains(character) { escaped.append("\\") }
            escaped.append(character)
        }
        return escaped
    }

    private static func styled(_ run: Run) -> String {
        let marker = (run.bold ? "**" : "") + (run.italic ? "*" : "")
        return run.text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            let escaped = escape(line)
            let core = escaped.trimmingCharacters(in: CharacterSet(charactersIn: " "))
            guard !marker.isEmpty, !core.isEmpty else { return escaped }
            let leading = String(escaped.prefix { $0 == " " })
            let trailing = String(escaped.reversed().prefix { $0 == " " })
            return "\(leading)\(marker)\(core)\(String(marker.reversed()))\(trailing)"
        }.joined(separator: "\n")
    }

    private static func escapeDestination(_ href: String) -> String {
        href.replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "<", with: "%3C")
            .replacingOccurrences(of: ">", with: "%3E")
            .replacingOccurrences(of: " ", with: "%20")
    }
}
