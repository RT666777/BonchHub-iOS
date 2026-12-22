import Foundation

nonisolated struct GroupFileItem: Identifiable, Hashable, Sendable {
    let id: String
    let entryID: String
    let position: Int
    let title: String
    let url: URL?
    let kind: FileKind
    let sender: String
    let subject: String
    let message: LKMessageText
    let sentAt: Date?
    let hasSentTime: Bool
    let rawDate: String
    let rawTime: String

    var isLinks: Bool { kind == .link }

    var isAvailable: Bool { url != nil || (isLinks && !message.links.isEmpty) }
}

extension GroupFileItem {
    static func flatten(_ entries: [GroupFileEntry]) -> [GroupFileItem] {
        entries.flatMap { entry -> [GroupFileItem] in
            let moment = GroupFileDateParser.moment(date: entry.date, time: entry.time)
            let message = LKMessageText(markdown: entry.messageMarkdown, plain: entry.message)

            func item(id: String, position: Int, title: String, url: URL?, kind: FileKind) -> GroupFileItem {
                GroupFileItem(
                    id: id,
                    entryID: entry.id,
                    position: position,
                    title: title,
                    url: url,
                    kind: kind,
                    sender: entry.sender.trimmingCharacters(in: .whitespacesAndNewlines),
                    subject: entry.subject.trimmingCharacters(in: .whitespacesAndNewlines),
                    message: message,
                    sentAt: moment?.date,
                    hasSentTime: moment?.hasTime ?? false,
                    rawDate: entry.date,
                    rawTime: entry.time
                )
            }

            guard !entry.files.isEmpty else {
                guard !message.links.isEmpty else { return [] }
                return [item(
                    id: "\(entry.id)#links",
                    position: 0,
                    title: linksTitle(message.links),
                    url: message.links.count == 1 ? message.links[0].url : nil,
                    kind: .link
                )]
            }

            return entry.files.enumerated().map { index, attachment in
                item(
                    id: "\(entry.id)#\(index)",
                    position: index,
                    title: attachment.fileName.trimmingCharacters(in: .whitespacesAndNewlines),
                    url: attachment.resolvedURL,
                    kind: FileKind(fileName: attachment.fileName)
                )
            }
        }
    }

    private static func linksTitle(_ links: [LKMessageText.Link]) -> String {
        guard links.count > 1 else { return links[0].title }
        return RussianPlural.counted(links.count, "ссылка", "ссылки", "ссылок")
    }
}

nonisolated enum GroupFileDateParser {
    private static let dateSeparators: Set<Character> = [".", "-", "/"]
    private static let timeSeparators: Set<Character> = [":", "."]

    static func date(date: String, time: String) -> Date? {
        moment(date: date, time: time)?.date
    }

    static func moment(date: String, time: String) -> (date: Date, hasTime: Bool)? {
        guard let parts = components(from: date, separators: dateSeparators, expected: 3),
              let dayFirst = normalizedDate(parts) else {
            return nil
        }

        var dateComponents = DateComponents(year: dayFirst.year, month: dayFirst.month, day: dayFirst.day)

        let clock = clock(from: time)
        dateComponents.hour = clock?.hour
        dateComponents.minute = clock?.minute

        guard let resolved = Calendar.currentRu.date(from: dateComponents) else { return nil }
        return (resolved, clock != nil)
    }

    private static func clock(from value: String) -> (hour: Int, minute: Int)? {
        let parts = components(from: value, separators: timeSeparators, expected: 2)
            ?? components(from: value, separators: timeSeparators, expected: 3)

        guard let parts,
              (0 ... 23).contains(parts[0]),
              (0 ... 59).contains(parts[1]),
              parts.count == 2 || (0 ... 59).contains(parts[2]) else {
            return nil
        }

        return (parts[0], parts[1])
    }

    private static func normalizedDate(_ parts: [Int]) -> (day: Int, month: Int, year: Int)? {
        let candidate: (day: Int, month: Int, year: Int) = parts[0] > 31
            ? (day: parts[2], month: parts[1], year: parts[0])
            : (day: parts[0], month: parts[1], year: parts[2])

        guard (1 ... 31).contains(candidate.day),
              (1 ... 12).contains(candidate.month),
              candidate.year > 0 else {
            return nil
        }

        return candidate
    }

    private static func components(from value: String, separators: Set<Character>, expected: Int) -> [Int]? {
        let parts = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: separators.contains)
            .compactMap { Int($0) }

        return parts.count == expected ? parts : nil
    }
}
