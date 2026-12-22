import Foundation

nonisolated struct GroupFileSenderFilter: Hashable, Sendable {
    let person: PersonName

    init(person: PersonName) {
        self.person = person
    }

    init?(name: String) {
        guard let person = PersonName(name), !person.initials.isEmpty else { return nil }
        self.person = person
    }

    var title: String { person.shortDisplay }

    func matches(_ sender: String) -> Bool {
        PersonName(sender).map(person.isSamePerson(as:)) ?? false
    }
}

nonisolated struct GroupFileSenderSuggestion: Hashable, Sendable {
    let filter: GroupFileSenderFilter
    let title: String
    let fileCount: Int
    let latestSentAt: Date?
    var avatarURL: String?

    var id: String { "teacher:" + PersonName.normalized(filter.title) }
}

extension GroupFileSenderFilter {
    static let minimumSuggestionQueryLength = 2

    static func suggestions(
        for query: String,
        among items: [GroupFileItem],
        directory: [TeacherDirectoryEntry] = [],
        limit: Int = 3
    ) -> [GroupFileSenderSuggestion] {
        let needle = PersonName.normalized(
            query.trimmingCharacters(in: .whitespacesAndNewlines)
                .split(whereSeparator: \.isWhitespace)
                .joined(separator: " ")
        )
        guard needle.count >= minimumSuggestionQueryLength else { return [] }

        var people: [(best: PersonName, count: Int, latest: Date?)] = []
        for item in items {
            guard let person = PersonName(item.sender), !person.initials.isEmpty else { continue }
            if let index = people.firstIndex(where: { $0.best.isSamePerson(as: person) }) {
                people[index].count += 1
                if let sentAt = item.sentAt, sentAt > (people[index].latest ?? .distantPast) {
                    people[index].latest = sentAt
                }
                if person.completeness > people[index].best.completeness {
                    people[index].best = person
                }
            } else {
                people.append((person, 1, item.sentAt))
            }
        }

        return people
            .filter { matches($0.best, needle: needle) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.best.surname < $1.best.surname }
            .prefix(limit)
            .map { entry in
                let photos = directory.filter { $0.person.isSamePerson(as: entry.best) }
                return GroupFileSenderSuggestion(
                    filter: GroupFileSenderFilter(person: entry.best),
                    title: entry.best.fullDisplay,
                    fileCount: entry.count,
                    latestSentAt: entry.latest,
                    avatarURL: photos.count == 1 ? photos[0].avatarURL : nil
                )
            }
    }

    private static func matches(_ person: PersonName, needle: String) -> Bool {
        let surname = PersonName.normalized(person.surname)
        if surname.hasPrefix(needle) { return true }
        guard let firstName = person.givenNames.first.map(PersonName.normalized) else { return false }
        return firstName.hasPrefix(needle) || "\(surname) \(firstName)".hasPrefix(needle)
    }
}

nonisolated struct TeacherDirectoryEntry: Sendable {
    let person: PersonName
    let avatarURL: String?

    init?(fullName: String, avatarURL: String?) {
        guard let person = PersonName(fullName), !person.initials.isEmpty else { return nil }
        self.person = person
        self.avatarURL = avatarURL
    }
}
