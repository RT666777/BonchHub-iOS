import Foundation

nonisolated struct PersonName: Hashable, Sendable {
    let surname: String
    let initials: [Character]
    let givenNames: [String]

    init?(_ raw: String) {
        let tokens = Self.tokens(in: raw)
        guard let first = tokens.first else { return nil }

        let surnameIndex: Int
        if first.count >= 2 {
            surnameIndex = 0
        } else if let last = tokens.last, last.count >= 2 {
            surnameIndex = tokens.count - 1
        } else {
            return nil
        }

        let rest = tokens.enumerated().filter { $0.offset != surnameIndex }.map(\.element)
        surname = tokens[surnameIndex]
        initials = rest.prefix(2).compactMap(\.first)
        givenNames = rest.count >= 1 && rest.allSatisfy { $0.count >= 2 } ? Array(rest.prefix(2)) : []
    }

    func isSamePerson(as other: PersonName) -> Bool {
        guard Self.normalized(surname) == Self.normalized(other.surname),
              !initials.isEmpty, !other.initials.isEmpty else {
            return false
        }
        return zip(initials, other.initials).allSatisfy { Self.normalized(String($0)) == Self.normalized(String($1)) }
    }

    var shortDisplay: String {
        guard !initials.isEmpty else { return surname }
        return "\(surname) " + initials.map { "\(String($0).uppercased())." }.joined()
    }

    var fullDisplay: String {
        givenNames.isEmpty ? shortDisplay : ([surname] + givenNames).joined(separator: " ")
    }

    var completeness: Int {
        givenNames.count * 2 + initials.count
    }

    private static func tokens(in raw: String) -> [String] {
        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,"))
        let words = raw.components(separatedBy: separators).filter { !$0.isEmpty }
        guard !words.isEmpty, words.allSatisfy({ $0.allSatisfy { $0.isLetter || $0 == "-" } }) else {
            return []
        }
        return words
    }

    static func normalized(_ value: String) -> String {
        value
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Formatters.ruLocale)
            .replacingOccurrences(of: "ё", with: "е")
    }
}
