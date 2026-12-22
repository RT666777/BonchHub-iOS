import Foundation

nonisolated enum Username {
    static let minLength = 3
    static let maxLength = 32

    enum FormatError: Equatable {
        case tooShort
        case tooLong
        case startsWithDigit
        case startsWithUnderscore
        case endsWithUnderscore
        case invalidCharacters

        var message: String {
            switch self {
            case .tooShort:
                return "Не короче \(Username.minLength) символов."
            case .tooLong:
                return "Не длиннее \(Username.maxLength) символов."
            case .startsWithDigit:
                return "Начните с латинской буквы."
            case .startsWithUnderscore:
                return "Имя не может начинаться с подчёркивания."
            case .endsWithUnderscore:
                return "Имя не может заканчиваться подчёркиванием."
            case .invalidCharacters:
                return "Только латинские буквы, цифры и подчёркивание."
            }
        }
    }

    static func normalized(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasPrefix("@") {
            value.removeFirst()
            value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return value
    }

    static func filtered(_ raw: String) -> String {
        let value = normalized(raw)
        let allowed = value.filter(isAllowedCharacter)
        return String(allowed.prefix(maxLength))
    }

    static func validate(_ value: String) -> FormatError? {
        guard value.count >= minLength else { return .tooShort }
        guard value.count <= maxLength else { return .tooLong }

        guard let first = value.first else { return .tooShort }
        if first == "_" { return .startsWithUnderscore }
        if first.isASCIIDigit { return .startsWithDigit }
        if value.last == "_" { return .endsWithUnderscore }
        guard value.allSatisfy(isAllowedCharacter) else { return .invalidCharacters }
        return nil
    }

    static func display(_ username: String) -> String {
        "@" + normalized(username)
    }

    static func link(for username: String) -> String {
        "\(DeepLink.scheme)://\(DeepLink.userPathPrefix)/\(normalized(username))"
    }

    static func isAllowedCharacter(_ character: Character) -> Bool {
        character.isASCIILetter || character.isASCIIDigit || character == "_"
    }
}

extension Username {
    nonisolated struct Mention: Equatable {
        let range: NSRange
        let username: String
    }

    nonisolated static func mentions(in text: String) -> [Mention] {
        guard text.contains("@") else { return [] }

        var result: [Mention] = []
        var index = text.startIndex

        while index < text.endIndex {
            guard text[index] == "@" else {
                index = text.index(after: index)
                continue
            }

            if index > text.startIndex,
               isMentionBoundaryBreaker(text[text.index(before: index)]) {
                index = text.index(after: index)
                continue
            }

            var end = text.index(after: index)
            while end < text.endIndex, isAllowedCharacter(text[end]) {
                end = text.index(after: end)
            }

            let name = String(text[text.index(after: index)..<end])
            if validate(name) == nil {
                result.append(
                    Mention(range: NSRange(index..<end, in: text), username: name)
                )
            }

            index = end > index ? end : text.index(after: index)
        }

        return result
    }

    nonisolated private static func isMentionBoundaryBreaker(_ character: Character) -> Bool {
        isAllowedCharacter(character) || character == "@"
    }
}

private extension Character {
    nonisolated var isASCIILetter: Bool {
        ("a"..."z").contains(self) || ("A"..."Z").contains(self)
    }

    nonisolated var isASCIIDigit: Bool {
        ("0"..."9").contains(self)
    }
}
