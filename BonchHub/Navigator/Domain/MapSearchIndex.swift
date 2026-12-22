import Foundation

nonisolated enum MapSearchHit: Hashable, Identifiable, Sendable {
    case place(MapPlace)
    case person(PlacePerson, place: MapPlace)

    var id: String {
        switch self {
        case .place(let place): return "place:\(place.id.rawValue)"
        case .person(let person, let place): return "person:\(place.id.rawValue):\(person.name)"
        }
    }

    var place: MapPlace {
        switch self {
        case .place(let place), .person(_, let place): return place
        }
    }
}

nonisolated struct MapSearchIndex: Sendable {
    nonisolated struct Results: Sendable {
        var places: [MapSearchHit] = []
        var people: [MapSearchHit] = []

        var isEmpty: Bool { places.isEmpty && people.isEmpty }
    }

    private struct Entry: Sendable {
        let hit: MapSearchHit
        let keys: [String]
        let words: [String]
        let priority: Int
        let floor: Floor
        let title: String
    }

    private let placeEntries: [Entry]
    private let personEntries: [Entry]

    init(directory: PlaceDirectory) {
        var places: [Entry] = []
        var people: [Entry] = []

        for place in directory.places {
            let title = MapPlaceFormatter.title(for: place)
            var phrases = [title]
            if let name = place.name { phrases.append(name) }
            if let number = place.roomNumber {
                phrases.append(number)
                if let wing = place.wing { phrases.append("\(number)/\(wing)") }
            }
            if let label = place.label?.text { phrases.append(label) }
            phrases.append(contentsOf: place.info.aliases)
            if let category = place.category?.title { phrases.append(category) }
            if case .restroom(let kind, _) = place.node.kind { phrases.append(kind.title) }

            var extraWords = place.group.searchKeywords
            if let description = place.info.description { extraWords.append(description) }
            if let kind = place.amenity?.kind {
                phrases.append(kind.title)
                phrases.append(kind.pluralTitle)
                extraWords.append(contentsOf: kind.keywords)
            }

            places.append(
                Entry(
                    hit: .place(place),
                    keys: phrases.map(Self.normalize),
                    words: Self.words(in: phrases + extraWords),
                    priority: Self.priority(of: place),
                    floor: place.floor,
                    title: title
                )
            )

            for person in place.info.people {
                people.append(
                    Entry(
                        hit: .person(person, place: place),
                        keys: [Self.normalize(person.name)],
                        words: Self.words(in: [person.name, person.position ?? ""]),
                        priority: 0,
                        floor: place.floor,
                        title: person.name
                    )
                )
            }
        }

        placeEntries = places
        personEntries = people
    }

    func search(_ query: String, placeLimit: Int = 50, personLimit: Int = 20) -> Results {
        let compact = Self.normalize(query)
        let tokens = Self.words(in: [query])
        guard !compact.isEmpty, !tokens.isEmpty else { return Results() }

        return Results(
            places: rank(placeEntries, compact: compact, tokens: tokens, limit: placeLimit),
            people: rank(personEntries, compact: compact, tokens: tokens, limit: personLimit)
        )
    }

    private func rank(_ entries: [Entry], compact: String, tokens: [String], limit: Int) -> [MapSearchHit] {
        var scored: [(entry: Entry, score: Int)] = []
        for entry in entries {
            if let score = Self.score(entry, compact: compact, tokens: tokens) {
                scored.append((entry, score))
            }
        }
        return scored
            .sorted {
                if $0.score != $1.score { return $0.score < $1.score }
                if $0.entry.priority != $1.entry.priority { return $0.entry.priority < $1.entry.priority }
                if $0.entry.floor != $1.entry.floor { return $0.entry.floor < $1.entry.floor }
                return $0.entry.title.localizedStandardCompare($1.entry.title) == .orderedAscending
            }
            .prefix(limit)
            .map(\.entry.hit)
    }

    private static func score(_ entry: Entry, compact: String, tokens: [String]) -> Int? {
        if entry.keys.contains(compact) { return 0 }
        if entry.keys.contains(where: { $0.hasPrefix(compact) }) { return 1 }
        if tokens.allSatisfy({ token in entry.words.contains { $0.hasPrefix(token) } }) { return 2 }
        if compact.count >= 3, entry.keys.contains(where: { $0.contains(compact) }) { return 3 }
        return nil
    }

    private static func priority(of place: MapPlace) -> Int {
        switch place.node.kind {
        case .room, .poi: return place.name != nil ? 0 : 1
        case .amenity: return 1
        case .entrance, .restroom: return 2
        case .elevator: return 3
        case .stairs, .waypoint: return 4
        }
    }

    static func normalize(_ value: String) -> String {
        var text = fold(value).trimmingCharacters(in: .whitespacesAndNewlines)

        for prefix in ["аудитория", "ауд.", "ауд", "кабинет", "каб.", "каб"] {
            if text.hasPrefix(prefix) {
                text.removeFirst(prefix.count)
                break
            }
        }

        return text
            .components(separatedBy: .whitespaces)
            .joined()
    }

    static func words(in phrases: [String]) -> [String] {
        var separators = CharacterSet.alphanumerics.inverted
        separators.remove(charactersIn: "/")
        var result: [String] = []
        for phrase in phrases {
            for word in fold(phrase).components(separatedBy: separators) where !word.isEmpty {
                if ["ауд", "аудитория", "каб", "кабинет"].contains(word) { continue }
                result.append(word)
            }
        }
        return result
    }

    private static func fold(_ value: String) -> String {
        value
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "ru_RU"))
            .replacingOccurrences(of: "ё", with: "е")
    }
}
