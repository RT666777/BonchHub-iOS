import Foundation

nonisolated enum GroupFilesSort: String, CaseIterable, Identifiable, Sendable {
    case newest
    case oldest
    case name
    case sender

    var id: String { rawValue }

    var title: String {
        switch self {
        case .newest: return "Сначала новые"
        case .oldest: return "Сначала старые"
        case .name: return "По имени файла"
        case .sender: return "По преподавателю"
        }
    }

    var symbolName: String {
        switch self {
        case .newest: return "arrow.down"
        case .oldest: return "arrow.up"
        case .name: return "textformat.abc"
        case .sender: return "person"
        }
    }
}

nonisolated enum GroupFilesGrouping: String, CaseIterable, Identifiable, Sendable {
    case date
    case subject
    case sender
    case none

    var id: String { rawValue }

    var title: String {
        switch self {
        case .date: return "По дате"
        case .subject: return "По предмету"
        case .sender: return "По преподавателю"
        case .none: return "Без группировки"
        }
    }

    var symbolName: String {
        switch self {
        case .date: return "calendar"
        case .subject: return "text.book.closed"
        case .sender: return "person.crop.circle"
        case .none: return "list.bullet"
        }
    }
}

nonisolated enum GroupFilesOrganizer {
    struct Section: Identifiable, Hashable, Sendable {
        let id: String
        let title: String?
        let items: [GroupFileItem]
    }

    static func sections(
        items: [GroupFileItem],
        query: String = "",
        sender: GroupFileSenderFilter? = nil,
        kind: FileKind? = nil,
        sort: GroupFilesSort = .newest,
        grouping: GroupFilesGrouping = .date,
        calendar: Calendar = .currentRu,
        now: Date = Date()
    ) -> [Section] {
        let matching = filter(items, query: query, sender: sender, kind: kind)
        let ordered = matching.sorted { isOrderedBefore($0, $1, sort: sort) }
        return group(ordered, by: grouping, sort: sort, calendar: calendar, now: now)
    }

    static func filter(
        _ items: [GroupFileItem],
        query: String,
        sender: GroupFileSenderFilter? = nil,
        kind: FileKind?
    ) -> [GroupFileItem] {
        let needle = normalized(query)

        return items.filter { item in
            if let kind, item.kind != kind { return false }
            if let sender, !sender.matches(item.sender) { return false }
            guard !needle.isEmpty else { return true }
            return matches(item, needle: needle)
        }
    }

    private static func matches(_ item: GroupFileItem, needle: String) -> Bool {
        let fields = [item.title, item.subject, item.sender, item.message.plainText]
            + item.message.links.map(\.url.absoluteString)
        return fields.contains { normalized($0).contains(needle) }
    }

    private static func normalized(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Formatters.ruLocale)
            .replacingOccurrences(of: "ё", with: "е")
    }

    private static func isOrderedBefore(_ lhs: GroupFileItem, _ rhs: GroupFileItem, sort: GroupFilesSort) -> Bool {
        switch sort {
        case .newest, .oldest:
            guard let left = lhs.sentAt else { return false }
            guard let right = rhs.sentAt else { return true }
            if left != right {
                return sort == .newest ? left > right : left < right
            }
            if lhs.entryID == rhs.entryID {
                return lhs.position < rhs.position
            }
            return compare(lhs.title, rhs.title) == .orderedAscending

        case .name:
            let comparison = compare(lhs.title, rhs.title)
            if comparison != .orderedSame { return comparison == .orderedAscending }
            return isOrderedBefore(lhs, rhs, sort: .newest)

        case .sender:
            let comparison = compare(lhs.sender, rhs.sender)
            if comparison != .orderedSame { return comparison == .orderedAscending }
            return isOrderedBefore(lhs, rhs, sort: .newest)
        }
    }

    private static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        lhs.compare(
            rhs,
            options: [.caseInsensitive, .diacriticInsensitive, .numeric, .widthInsensitive],
            range: nil,
            locale: Formatters.ruLocale
        )
    }

    static func continuationIDs(in section: Section) -> Set<GroupFileItem.ID> {
        var result = Set<GroupFileItem.ID>()
        for (previous, item) in zip(section.items, section.items.dropFirst())
        where previous.entryID == item.entryID {
            result.insert(item.id)
        }
        return result
    }

    private struct Key: Hashable {
        let id: String
        let title: String
        let order: Double
        let isTrailing: Bool
    }

    private static func group(
        _ items: [GroupFileItem],
        by grouping: GroupFilesGrouping,
        sort: GroupFilesSort,
        calendar: Calendar,
        now: Date
    ) -> [Section] {
        guard grouping != .none else {
            guard !items.isEmpty else { return [] }
            return [Section(id: "all", title: nil, items: items)]
        }

        var buckets: [Key: [GroupFileItem]] = [:]
        var order: [Key] = []

        for item in items {
            let key = self.key(for: item, grouping: grouping, calendar: calendar, now: now)
            if buckets[key] == nil {
                buckets[key] = []
                order.append(key)
            }
            buckets[key]?.append(item)
        }

        let ascending = grouping == .date && sort == .oldest
        let sortedKeys = order.sorted { left, right in
            if left.isTrailing != right.isTrailing { return right.isTrailing }
            if grouping == .date {
                return ascending ? left.order < right.order : left.order > right.order
            }
            return compare(left.title, right.title) == .orderedAscending
        }

        let hidesLoneTitle = sortedKeys.count == 1 && sortedKeys[0].isTrailing

        return sortedKeys.map {
            Section(id: $0.id, title: hidesLoneTitle ? nil : $0.title, items: buckets[$0] ?? [])
        }
    }

    private static func key(
        for item: GroupFileItem,
        grouping: GroupFilesGrouping,
        calendar: Calendar,
        now: Date
    ) -> Key {
        switch grouping {
        case .date:
            guard let sentAt = item.sentAt else {
                return Key(id: "date.unknown", title: "Без даты", order: 0, isTrailing: true)
            }
            let section = GroupFileDateLabel.section(for: sentAt, calendar: calendar, now: now)
            return Key(
                id: "date.\(section.bucket.timeIntervalSinceReferenceDate)",
                title: section.title,
                order: section.bucket.timeIntervalSinceReferenceDate,
                isTrailing: false
            )

        case .subject:
            let title = item.subject.isEmpty ? "Без темы" : item.subject
            return Key(id: "subject.\(title)", title: title, order: 0, isTrailing: item.subject.isEmpty)

        case .sender:
            let title = item.sender.isEmpty ? "Отправитель не указан" : item.sender
            return Key(id: "sender.\(title)", title: title, order: 0, isTrailing: item.sender.isEmpty)

        case .none:
            return Key(id: "all", title: "", order: 0, isTrailing: false)
        }
    }
}
