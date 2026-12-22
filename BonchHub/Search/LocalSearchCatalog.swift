import Foundation

struct LocalSearchCatalog {
    struct Entry: Decodable, Sendable {
        let id: String
        let kind: String
        let title: String
        let path: [String]
        let icon: String
        let color: String
        let link: String
        let keywords: [String]
        let availability: String
        let action: String?
        let boost: Double
    }

    private struct Payload: Decodable {
        let entries: [Entry]
        let synonyms: [[String]]
        let stopwords: [String]
        let intents: [String]
    }

    private struct Indexed: Sendable {
        let entry: Entry
        let title: SearchFoldedText
        let foldedTitle: String
        let keywords: [String]
        let keywordWords: [String]
        let pathWords: [String]
        let destination: DeepLinkDestination?
    }

    struct Viewer: Sendable {
        var hasUniversityAccount: Bool
    }

    private let entries: [Indexed]
    private let synonyms: [(term: [String], canonical: [String])]
    private let ignoredWords: Set<String>

    static let shared: LocalSearchCatalog = {
        guard let url = Bundle.main.url(forResource: "SearchCatalog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? LocalSearchCatalog(data: data) else {
            assertionFailure("SearchCatalog.json не найден или не разбирается")
            return LocalSearchCatalog(entries: [], synonyms: [], ignoredWords: [])
        }
        return catalog
    }()

    init(data: Data) throws {
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        let entries = payload.entries.map { entry in
            Indexed(
                entry: entry,
                title: SearchFoldedText(entry.title),
                foldedTitle: SearchText.fold(entry.title),
                keywords: entry.keywords.map(SearchText.fold),
                keywordWords: entry.keywords.flatMap(SearchText.words),
                pathWords: entry.path.flatMap(SearchText.words),
                destination: DeepLink(urlString: entry.link)?.destination
            )
        }
        var synonyms: [(term: [String], canonical: [String])] = []
        for group in payload.synonyms {
            guard let canonical = group.first.map(SearchText.words), !canonical.isEmpty else { continue }
            for term in group.dropFirst() {
                let words = SearchText.words(term)
                if !words.isEmpty { synonyms.append((words, canonical)) }
            }
        }
        synonyms.sort { $0.term.count > $1.term.count }
        self.init(
            entries: entries,
            synonyms: synonyms,
            ignoredWords: Set((payload.stopwords + payload.intents).map(SearchText.fold))
        )
    }

    private init(entries: [Indexed], synonyms: [(term: [String], canonical: [String])], ignoredWords: Set<String>) {
        self.entries = entries
        self.synonyms = synonyms
        self.ignoredWords = ignoredWords
    }

    func search(_ raw: String, viewer: Viewer, limit: Int = 4) -> SearchResponse {
        let hits = rankedHits(raw, viewer: viewer)
        var items = hits

        var topHit: SearchItem?
        if let best = hits.first, !best.item.isLocked, best.score >= 80,
           hits.count == 1 || best.score - hits[1].score >= 12 || best.tier == 100 && best.score > hits[1].score {
            topHit = best.item
            items.removeFirst()
        }

        var sections: [SearchSection] = []
        for (id, title) in [(SearchSectionID.settings, "Настройки и разделы"), (.actions, "Действия")] {
            let all = items.filter { $0.section == id }.map(\.item)
            guard !all.isEmpty else { continue }
            sections.append(
                SearchSection(id: id, title: title, items: Array(all.prefix(limit)), total: all.count, hasMore: all.count > limit)
            )
        }

        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if DeepLink.isAppScheme(trimmed), DeepLink(urlString: trimmed) != nil {
            let item = SearchItem(
                id: "link:" + trimmed,
                kind: .link,
                title: "Открыть ссылку",
                subtitle: trimmed,
                icon: "link",
                color: "blue",
                link: trimmed
            )
            if let index = sections.firstIndex(where: { $0.id == .actions }) {
                sections[index].items.insert(item, at: 0)
            } else {
                sections.append(SearchSection(id: .actions, title: "Действия", items: [item], total: 1, hasMore: false))
            }
        }

        return SearchResponse(query: raw, topHit: topHit, sections: sections)
    }

    func allItems(_ raw: String, section: SearchSectionID, viewer: Viewer) -> [SearchItem] {
        rankedHits(raw, viewer: viewer).filter { $0.section == section }.map(\.item)
    }

    private struct Hit {
        let item: SearchItem
        let section: SearchSectionID
        let score: Double
        let tier: Int
    }

    private struct Variant {
        let words: [String]
        let penalty: Double
    }

    private func rankedHits(_ raw: String, viewer: Viewer) -> [Hit] {
        let variants = self.variants(for: raw)
        guard !variants.isEmpty else { return [] }
        let isShort = raw.trimmingCharacters(in: .whitespacesAndNewlines).count < 2

        var hits: [Hit] = []
        for indexed in entries {
            let entry = indexed.entry
            if let destination = indexed.destination, !destination.tab.isAvailable { continue }

            var best: (score: Double, tier: Int, words: [String])?
            for variant in variants {
                guard let tier = Self.tier(of: indexed, words: variant.words, isShort: isShort) else { continue }
                let score = Double(tier) - variant.penalty
                if best == nil || score > best!.score {
                    best = (score, tier, variant.words)
                }
            }
            guard let best else { continue }

            let locked = entry.availability == "university_account" && !viewer.hasUniversityAccount
            let score = best.score + entry.boost - (locked ? 10 : 0)
            guard score >= 50 else { continue }

            let item = SearchItem(
                id: entry.id,
                kind: SearchItemKind(rawValue: entry.kind),
                title: entry.title,
                titleHighlights: indexed.title.highlights(for: best.words),
                subtitle: entry.path.isEmpty ? nil : entry.path.joined(separator: " › "),
                path: entry.path,
                icon: entry.icon,
                color: entry.color,
                link: entry.link,
                action: entry.action,
                locked: locked ? "university_account" : nil
            )
            hits.append(Hit(item: item, section: entry.kind == "action" ? .actions : .settings, score: score, tier: best.tier))
        }

        return hits.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.item.title.localizedStandardCompare(rhs.item.title) == .orderedAscending
        }
    }

    private func variants(for raw: String) -> [Variant] {
        var result: [Variant] = []
        var seen: Set<[String]> = []

        func add(_ words: [String], penalty: Double) {
            let meaningful = words.filter { !ignoredWords.contains($0) }
            let words = meaningful.isEmpty ? words : meaningful
            guard !words.isEmpty, seen.insert(words).inserted else { return }
            result.append(Variant(words: words, penalty: penalty))
            if let expanded = expandSynonyms(words), seen.insert(expanded).inserted {
                result.append(Variant(words: expanded, penalty: penalty + 8))
            }
        }

        let words = SearchText.words(raw)
        add(words, penalty: 0)
        let switched = SearchText.words(KeyboardLayout.switched(raw))
        if switched != words {
            add(switched, penalty: 5)
        }
        return result
    }

    private func expandSynonyms(_ words: [String]) -> [String]? {
        var output: [String] = []
        var index = 0
        var changed = false
        while index < words.count {
            var matched = false
            for synonym in synonyms where index + synonym.term.count <= words.count {
                if Array(words[index..<(index + synonym.term.count)]) == synonym.term {
                    output.append(contentsOf: synonym.canonical)
                    index += synonym.term.count
                    matched = true
                    changed = true
                    break
                }
            }
            if !matched {
                output.append(words[index])
                index += 1
            }
        }
        return changed ? output : nil
    }

    private static func tier(of entry: Indexed, words: [String], isShort: Bool) -> Int? {
        let phrase = words.joined(separator: " ")
        let titleWords = entry.title.words.map(\.text)

        if entry.foldedTitle == phrase { return 100 }
        if entry.foldedTitle.hasPrefix(phrase) { return 90 }
        if words.allSatisfy({ word in titleWords.contains { $0.hasPrefix(word) } }) { return 80 }
        if isShort { return nil }
        if entry.keywords.contains(phrase) { return 75 }

        let everything = titleWords + entry.keywordWords + entry.pathWords
        if words.allSatisfy({ word in everything.contains { $0.hasPrefix(word) } }) { return 65 }
        let stems = words.map(SearchText.stem)
        if stems.allSatisfy({ stem in stem.count >= 4 && everything.contains { $0.hasPrefix(stem) } }) { return 55 }
        return nil
    }
}

nonisolated enum SearchText {
    static func fold(_ text: String) -> String {
        SearchFoldedText(text).words.map(\.text).joined(separator: " ")
    }

    static func words(_ text: String) -> [String] {
        SearchFoldedText(text).words.map(\.text)
    }

    static func stem(_ word: String) -> String {
        guard word.count >= 5 else { return word }
        let cut = word.count >= 8 ? 3 : 2
        return String(word.dropLast(cut))
    }

    static func foldCharacter(_ character: Character) -> Character? {
        let lower = character.lowercased()
        guard let first = lower.first else { return nil }
        switch first {
        case "ё": return "е"
        case "й": return "й"
        default: break
        }
        guard first.isLetter || first.isNumber || first == "/" else { return nil }
        let folded = String(first).folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
        return folded.first ?? first
    }
}

nonisolated struct SearchFoldedText: Sendable {
    struct Word: Sendable {
        let text: String
        let start: Int
        let lengths: [Int]
    }

    let words: [Word]

    init(_ text: String) {
        var words: [Word] = []
        var current = ""
        var start = 0
        var lengths: [Int] = []
        var offset = 0

        func flush() {
            if !current.isEmpty {
                words.append(Word(text: current, start: start, lengths: lengths))
            }
            current = ""
            lengths = []
        }

        for character in text {
            let length = character.utf16.count
            if let folded = SearchText.foldCharacter(character) {
                if current.isEmpty { start = offset }
                current.append(folded)
                lengths.append(length)
            } else {
                flush()
            }
            offset += length
        }
        flush()
        self.words = words
    }

    func highlights(for queryWords: [String]) -> [SearchRange] {
        var ranges: [SearchRange] = []
        for word in words {
            let matched = queryWords
                .filter { word.text.hasPrefix($0) }
                .map(\.count)
                .max()
            guard let matched, matched > 0 else { continue }
            let length = word.lengths.prefix(matched).reduce(0, +)
            ranges.append(SearchRange(word.start, word.start + length))
        }
        return ranges
    }
}

nonisolated enum KeyboardLayout {
    private static let latin = Array("qwertyuiop[]asdfghjkl;'zxcvbnm,.`")
    private static let cyrillic = Array("йцукенгшщзхъфывапролджэячсмитьбюё")

    private static let toCyrillic: [Character: Character] = Dictionary(uniqueKeysWithValues: zip(latin, cyrillic))
    private static let toLatin: [Character: Character] = Dictionary(uniqueKeysWithValues: zip(cyrillic, latin))

    static func switched(_ text: String) -> String {
        let lower = text.lowercased()
        let latinCount = lower.filter { toCyrillic[$0] != nil && $0.isLetter }.count
        let cyrillicCount = lower.filter { toLatin[$0] != nil }.count
        let map = latinCount >= cyrillicCount ? toCyrillic : toLatin
        return String(lower.map { map[$0] ?? $0 })
    }
}
