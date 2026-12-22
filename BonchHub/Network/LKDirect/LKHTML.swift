import Foundation

nonisolated final class LKHTMLNode {
    enum Kind {
        case document
        case element
        case text
    }

    let kind: Kind
    let name: String
    let attributes: [String: String]
    let text: String
    fileprivate(set) var children: [LKHTMLNode] = []
    fileprivate(set) weak var parent: LKHTMLNode?

    fileprivate init(kind: Kind, name: String = "", attributes: [String: String] = [:], text: String = "") {
        self.kind = kind
        self.name = name
        self.attributes = attributes
        self.text = text
    }

    func attribute(_ name: String) -> String? {
        attributes[name.lowercased()]
    }

    var classes: [String] {
        (attribute("class") ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
    }

    func hasClass(_ name: String) -> Bool {
        classes.contains(name)
    }

    var descendants: [LKHTMLNode] {
        var result: [LKHTMLNode] = []
        func walk(_ node: LKHTMLNode) {
            for child in node.children {
                result.append(child)
                walk(child)
            }
        }
        walk(self)
        return result
    }

    func elements(_ name: String) -> [LKHTMLNode] {
        let wanted = name.lowercased()
        return descendants.filter { $0.kind == .element && $0.name == wanted }
    }

    func elements(where predicate: (LKHTMLNode) -> Bool) -> [LKHTMLNode] {
        descendants.filter { $0.kind == .element && predicate($0) }
    }

    func first(_ name: String) -> LKHTMLNode? {
        let wanted = name.lowercased()
        return descendants.first { $0.kind == .element && $0.name == wanted }
    }

    func first(where predicate: (LKHTMLNode) -> Bool) -> LKHTMLNode? {
        descendants.first { $0.kind == .element && predicate($0) }
    }

    func childElements(_ name: String) -> [LKHTMLNode] {
        let wanted = name.lowercased()
        return children.filter { $0.kind == .element && $0.name == wanted }
    }

    var strings: [String] {
        if kind == .text { return [text] }
        return descendants.compactMap { $0.kind == .text ? $0.text : nil }
    }

    var strippedStrings: [String] {
        strings.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    func text(separator: String = "", strip: Bool = true) -> String {
        if strip {
            return strippedStrings.joined(separator: separator)
        }
        return strings.joined(separator: separator)
    }

    var outerHTML: String {
        switch kind {
        case .text:
            return text
        case .document:
            return children.map(\.outerHTML).joined()
        case .element:
            let attrs = attributes.map { " \($0.key)=\"\($0.value)\"" }.sorted().joined()
            if LKHTMLParser.voidElements.contains(name) { return "<\(name)\(attrs)>" }
            return "<\(name)\(attrs)>" + children.map(\.outerHTML).joined() + "</\(name)>"
        }
    }
}

nonisolated enum LKHTMLParser {
    static let voidElements: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link",
        "meta", "param", "source", "track", "wbr"
    ]
    private static let rawTextElements: Set<String> = ["script", "style", "textarea", "title"]
    private static let tableStructure: Set<String> = ["table", "thead", "tbody", "tfoot"]

    static func parse(_ html: String) -> LKHTMLNode {
        let document = LKHTMLNode(kind: .document)
        var stack: [LKHTMLNode] = [document]
        let scalars = Array(html.unicodeScalars)
        var index = 0
        var textStart = 0

        func current() -> LKHTMLNode { stack[stack.count - 1] }

        func append(_ node: LKHTMLNode) {
            node.parent = current()
            current().children.append(node)
        }

        func flushText(upTo end: Int) {
            guard end > textStart else { return }
            var raw = String.UnicodeScalarView()
            raw.append(contentsOf: scalars[textStart..<end])
            let text = String(raw)
            if tableStructure.contains(current().name),
               text.unicodeScalars.allSatisfy({ isSpace($0) }) {
                return
            }
            append(LKHTMLNode(kind: .text, text: LKHTMLEntities.decode(text)))
        }

        func popUntil(_ names: Set<String>, stopAt boundary: Set<String>) -> Bool {
            guard let position = stack.lastIndex(where: { names.contains($0.name) }) else { return false }
            if stack[(position + 1)...].contains(where: { boundary.contains($0.name) }) { return false }
            stack.removeSubrange(position...)
            return true
        }

        func implicitlyClose(before name: String) {
            switch name {
            case "tr":
                _ = popUntil(["td", "th"], stopAt: ["table"])
                _ = popUntil(["tr"], stopAt: ["table"])
            case "td", "th":
                _ = popUntil(["td", "th"], stopAt: ["tr", "table"])
            case "thead", "tbody", "tfoot":
                _ = popUntil(["td", "th"], stopAt: ["table"])
                _ = popUntil(["tr"], stopAt: ["table"])
                _ = popUntil(["thead", "tbody", "tfoot"], stopAt: ["table"])
            case "p", "div", "table", "ul", "ol", "h1", "h2", "h3", "h4", "h5", "h6", "form", "center":
                _ = popUntil(["p"], stopAt: ["td", "th", "div", "table", "li", "body"])
            case "li":
                _ = popUntil(["li"], stopAt: ["ul", "ol"])
            case "option":
                _ = popUntil(["option"], stopAt: ["select"])
            default:
                break
            }
        }

        while index < scalars.count {
            guard scalars[index] == "<" else {
                index += 1
                continue
            }

            if matches(scalars, at: index, "<!--") {
                flushText(upTo: index)
                let end = find(scalars, "-->", from: index + 4) ?? scalars.count
                index = min(end + 3, scalars.count)
                textStart = index
                continue
            }

            if index + 1 < scalars.count, scalars[index + 1] == "!" || scalars[index + 1] == "?" {
                flushText(upTo: index)
                let end = find(scalars, ">", from: index) ?? scalars.count
                index = min(end + 1, scalars.count)
                textStart = index
                continue
            }

            if index + 1 < scalars.count, scalars[index + 1] == "/" {
                var cursor = index + 2
                let nameStart = cursor
                while cursor < scalars.count, isNameScalar(scalars[cursor]) { cursor += 1 }
                guard cursor > nameStart else {
                    index += 1
                    continue
                }
                flushText(upTo: index)
                let name = lowercased(scalars[nameStart..<cursor])
                let end = find(scalars, ">", from: cursor) ?? scalars.count
                index = min(end + 1, scalars.count)
                textStart = index

                let boundary: Set<String>
                switch name {
                case "td", "th", "tr", "thead", "tbody", "tfoot": boundary = ["table"]
                case "table": boundary = []
                default: boundary = ["td", "th", "table"]
                }
                _ = popUntil([name], stopAt: boundary)
                continue
            }

            var cursor = index + 1
            let nameStart = cursor
            while cursor < scalars.count, isNameScalar(scalars[cursor]) { cursor += 1 }
            guard cursor > nameStart, isLetter(scalars[nameStart]) else {
                index += 1
                continue
            }
            flushText(upTo: index)
            let name = lowercased(scalars[nameStart..<cursor])
            let (attributes, selfClosing, tagEnd) = parseAttributes(scalars, from: cursor)
            index = tagEnd
            textStart = index

            implicitlyClose(before: name)
            let element = LKHTMLNode(kind: .element, name: name, attributes: attributes)
            append(element)

            if voidElements.contains(name) || selfClosing {
                continue
            }

            if rawTextElements.contains(name) {
                let closing = Array("</\(name)".unicodeScalars)
                let end = findCaseInsensitive(scalars, closing, from: index) ?? scalars.count
                if end > index {
                    var raw = String.UnicodeScalarView()
                    raw.append(contentsOf: scalars[index..<end])
                    let value = name == "textarea" || name == "title"
                        ? LKHTMLEntities.decode(String(raw))
                        : String(raw)
                    let textNode = LKHTMLNode(kind: .text, text: value)
                    textNode.parent = element
                    element.children.append(textNode)
                }
                let close = end < scalars.count ? (find(scalars, ">", from: end) ?? scalars.count) : scalars.count
                index = min(close + 1, scalars.count)
                textStart = index
                continue
            }

            stack.append(element)
        }

        flushText(upTo: scalars.count)
        return document
    }

    private static func parseAttributes(
        _ s: [Unicode.Scalar],
        from start: Int
    ) -> ([String: String], Bool, Int) {
        var attributes: [String: String] = [:]
        var i = start
        var selfClosing = false

        while i < s.count {
            while i < s.count, isSpace(s[i]) { i += 1 }
            guard i < s.count else { break }
            if s[i] == ">" { return (attributes, selfClosing, i + 1) }
            if s[i] == "/" {
                selfClosing = true
                i += 1
                continue
            }
            selfClosing = false

            let nameStart = i
            while i < s.count, !isSpace(s[i]), s[i] != "=", s[i] != ">", !(s[i] == "/" && i + 1 < s.count && s[i + 1] == ">") {
                i += 1
            }
            let name = lowercased(s[nameStart..<i])
            while i < s.count, isSpace(s[i]) { i += 1 }

            var value = ""
            if i < s.count, s[i] == "=" {
                i += 1
                while i < s.count, isSpace(s[i]) { i += 1 }
                if i < s.count, s[i] == "\"" || s[i] == "'" {
                    let quote = s[i]
                    i += 1
                    let valueStart = i
                    while i < s.count, s[i] != quote { i += 1 }
                    value = string(s[valueStart..<min(i, s.count)])
                    if i < s.count { i += 1 }
                } else {
                    let valueStart = i
                    while i < s.count, !isSpace(s[i]), s[i] != ">" { i += 1 }
                    value = string(s[valueStart..<i])
                }
            }
            if !name.isEmpty, attributes[name] == nil {
                attributes[name] = LKHTMLEntities.decode(value)
            }
        }
        return (attributes, selfClosing, s.count)
    }

    private static func isLetter(_ c: Unicode.Scalar) -> Bool {
        (c >= "a" && c <= "z") || (c >= "A" && c <= "Z")
    }

    private static func isNameScalar(_ c: Unicode.Scalar) -> Bool {
        isLetter(c) || (c >= "0" && c <= "9") || c == "-" || c == ":" || c == "_"
    }

    private static func isSpace(_ c: Unicode.Scalar) -> Bool {
        c == " " || c == "\n" || c == "\r" || c == "\t" || c == "\u{0C}"
    }

    private static func string(_ slice: ArraySlice<Unicode.Scalar>) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: slice)
        return String(view)
    }

    private static func lowercased(_ slice: ArraySlice<Unicode.Scalar>) -> String {
        string(slice).lowercased()
    }

    private static func matches(_ s: [Unicode.Scalar], at index: Int, _ literal: String) -> Bool {
        var i = index
        for scalar in literal.unicodeScalars {
            guard i < s.count, s[i] == scalar else { return false }
            i += 1
        }
        return true
    }

    private static func find(_ s: [Unicode.Scalar], _ literal: String, from start: Int) -> Int? {
        guard let first = literal.unicodeScalars.first else { return nil }
        var i = start
        while i < s.count {
            if s[i] == first, matches(s, at: i, literal) { return i }
            i += 1
        }
        return nil
    }

    private static func findCaseInsensitive(_ s: [Unicode.Scalar], _ needle: [Unicode.Scalar], from start: Int) -> Int? {
        guard !needle.isEmpty, s.count >= needle.count else { return nil }
        var i = start
        while i <= s.count - needle.count {
            var matched = true
            for (offset, scalar) in needle.enumerated() {
                let a = s[i + offset].properties.lowercaseMapping
                let b = scalar.properties.lowercaseMapping
                if a != b {
                    matched = false
                    break
                }
            }
            if matched { return i }
            i += 1
        }
        return nil
    }
}

nonisolated enum LKHTMLEntities {
    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}",
        "laquo": "«", "raquo": "»", "mdash": "—", "ndash": "–", "hellip": "…",
        "copy": "©", "reg": "®", "trade": "™", "deg": "°", "plusmn": "±", "times": "×",
        "divide": "÷", "middot": "·", "bull": "•", "lsquo": "‘", "rsquo": "’",
        "ldquo": "“", "rdquo": "”", "bdquo": "„", "sbquo": "‚", "prime": "′", "Prime": "″",
        "sect": "§", "para": "¶", "euro": "€", "rarr": "→", "larr": "←",
        "uarr": "↑", "darr": "↓", "harr": "↔", "le": "≤", "ge": "≥", "ne": "≠",
        "shy": "\u{00AD}", "ensp": "\u{2002}", "emsp": "\u{2003}", "thinsp": "\u{2009}",
        "zwnj": "\u{200C}", "zwj": "\u{200D}", "numero": "№", "frac12": "½", "frac14": "¼",
        "frac34": "¾", "sup2": "²", "sup3": "³", "micro": "µ", "cent": "¢", "pound": "£",
        "yen": "¥", "iexcl": "¡", "iquest": "¿"
    ]

    static func decode(_ input: String) -> String {
        guard input.contains("&") else { return input }
        var result = ""
        result.reserveCapacity(input.count)
        var index = input.startIndex

        while index < input.endIndex {
            let character = input[index]
            guard character == "&" else {
                result.append(character)
                index = input.index(after: index)
                continue
            }

            var cursor = input.index(after: index)
            var length = 0
            while cursor < input.endIndex, input[cursor] != ";", input[cursor] != "&", length < 12 {
                cursor = input.index(after: cursor)
                length += 1
            }

            let body = String(input[input.index(after: index)..<cursor])
            let hasSemicolon = cursor < input.endIndex && input[cursor] == ";"

            if let decoded = decodeEntity(body) {
                result += decoded
                index = hasSemicolon ? input.index(after: cursor) : cursor
            } else if !hasSemicolon, let (decoded, consumed) = decodeLegacyPrefix(body) {
                result += decoded
                index = input.index(input.index(after: index), offsetBy: consumed)
            } else {
                result.append("&")
                index = input.index(after: index)
            }
        }
        return result
    }

    private static func decodeEntity(_ body: String) -> String? {
        if body.hasPrefix("#") {
            let digits = body.dropFirst()
            let value: UInt32?
            if digits.first == "x" || digits.first == "X" {
                value = UInt32(digits.dropFirst(), radix: 16)
            } else {
                value = UInt32(digits, radix: 10)
            }
            guard let value else { return nil }
            if let mapped = windows1252[value] { return String(mapped) }
            guard let scalar = Unicode.Scalar(value), value != 0 else { return "\u{FFFD}" }
            return String(Character(scalar))
        }
        return named[body]
    }

    private static func decodeLegacyPrefix(_ body: String) -> (String, Int)? {
        for key in ["nbsp", "amp", "lt", "gt", "quot"] where body.hasPrefix(key) {
            return (named[key]!, key.count)
        }
        return nil
    }

    private static let windows1252: [UInt32: Character] = [
        128: "€", 130: "‚", 132: "„", 133: "…", 134: "†", 135: "‡", 137: "‰", 139: "‹",
        145: "‘", 146: "’", 147: "“", 148: "”", 149: "•", 150: "–", 151: "—", 153: "™", 155: "›"
    ]
}
