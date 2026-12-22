import Foundation

nonisolated struct ComparisonDaySlots: Equatable, Sendable {
    typealias Pair = ComparisonTimeline.Pair

    nonisolated enum Entry: Equatable, Sendable, Identifiable {
        case own(index: Int, id: String, jointGroupIDs: [String])
        case pair(groupID: String, pair: Pair)
        case free(groupID: String?)
        case notYet(groupID: String?, start: Date)
        case loading(groupID: String)
        case failed(groupID: String)

        var id: String {
            switch self {
            case let .own(_, id, _): return "own-\(id)"
            case let .pair(groupID, pair): return "pair-\(groupID)-\(pair.id)"
            case let .free(groupID): return "free-\(groupID ?? "own")"
            case let .notYet(groupID, _): return "not-yet-\(groupID ?? "own")"
            case let .loading(groupID): return "loading-\(groupID)"
            case let .failed(groupID): return "failed-\(groupID)"
            }
        }
    }

    nonisolated struct Slot: Equatable, Sendable, Identifiable {
        let id: String
        let interval: DateInterval?
        let number: String
        let entries: [Entry]
    }

    nonisolated struct Home: Equatable, Sendable {
        let at: Date
        let includesOwn: Bool
        let groupIDs: [String]
        var isEveryone = false
    }

    nonisolated enum Section: Equatable, Sendable, Identifiable {
        case slot(Slot)
        case window(DateInterval)
        case home(Home)

        var id: String {
            switch self {
            case let .slot(slot): return slot.id
            case let .window(interval): return "window-\(interval.start.timeIntervalSince1970)"
            case let .home(home): return "home-\(home.at.timeIntervalSince1970)"
            }
        }
    }

    let sections: [Section]
    let windows: [DateInterval]
    let end: ComparisonTimeline.End?
    let ownIsFree: Bool
    let isEmptyForEveryone: Bool

    init(ownID: String, own: [Pair], groups: [ComparisonTimeline.Group], calendar: Calendar) {
        let timeline = ComparisonTimeline(ownID: ownID, own: own, groups: groups, calendar: calendar)
        ownIsFree = timeline.ownIsFree
        windows = timeline.windows
        end = timeline.end
        isEmptyForEveryone = timeline.isEmptyForEveryone

        nonisolated enum Owner: Equatable { case own(Int), group(String) }
        struct Item { let owner: Owner; let pair: Pair; let interval: DateInterval }

        var items: [Item] = []
        for (index, pair) in own.enumerated() {
            if let interval = pair.interval { items.append(Item(owner: .own(index), pair: pair, interval: interval)) }
        }
        for group in groups {
            guard case let .loaded(pairs) = group.day else { continue }
            for pair in pairs {
                if let interval = pair.interval { items.append(Item(owner: .group(group.id), pair: pair, interval: interval)) }
            }
        }
        items.sort { $0.interval.start < $1.interval.start }

        var clusters: [[Item]] = []
        var clusterEnd: Date?
        for item in items {
            if let end = clusterEnd, item.interval.start < end {
                clusters[clusters.count - 1].append(item)
                clusterEnd = max(end, item.interval.end)
            } else {
                clusters.append([item])
                clusterEnd = item.interval.end
            }
        }

        func span(_ pairs: [Pair]) -> DateInterval? {
            let intervals = pairs.compactMap(\.interval)
            guard let start = intervals.map(\.start).min(), let end = intervals.map(\.end).max() else { return nil }
            return DateInterval(start: start, end: end)
        }
        let knowsEnds = timeline.end != nil
        func absence(_ groupID: String?, span: DateInterval?, slot: DateInterval) -> Entry? {
            guard let span else { return .free(groupID: groupID) }
            if knowsEnds, slot.start >= span.end { return nil }
            if slot.end <= span.start { return .notYet(groupID: groupID, start: span.start) }
            return .free(groupID: groupID)
        }
        let ownSpan = span(own)

        var keyed: [(key: Date, order: Int, section: Section)] = []

        for cluster in clusters {
            let interval = DateInterval(
                start: cluster.map(\.interval.start).min()!,
                end: cluster.map(\.interval.end).max()!
            )
            let ownItems = cluster.compactMap { item -> (Int, Pair)? in
                if case let .own(index) = item.owner { return (index, item.pair) }
                return nil
            }.sorted { $0.0 < $1.0 }

            var joint: [Int: [String]] = [:]
            var groupEntries: [Entry] = []
            for group in groups {
                switch group.day {
                case .loading:
                    groupEntries.append(.loading(groupID: group.id))
                case .failed:
                    groupEntries.append(.failed(groupID: group.id))
                case let .loaded(all):
                    let pairs = cluster.filter { $0.owner == .group(group.id) }.map(\.pair)
                    var isJoint = false
                    var rest: [Pair] = []
                    for pair in pairs {
                        if let match = ownItems.first(where: { ComparisonTimeline.isJoint(pair, with: $0.1) }) {
                            if !(joint[match.0]?.contains(group.id) ?? false) {
                                joint[match.0, default: []].append(group.id)
                            }
                            isJoint = true
                        } else {
                            rest.append(pair)
                        }
                    }
                    if !rest.isEmpty {
                        groupEntries += rest.map { .pair(groupID: group.id, pair: $0) }
                    } else if !isJoint, let entry = absence(group.id, span: span(all), slot: interval) {
                        groupEntries.append(entry)
                    }
                }
            }

            var entries: [Entry] = ownItems.map { index, pair in
                .own(index: index, id: pair.id, jointGroupIDs: joint[index] ?? [])
            }
            if entries.isEmpty, !timeline.ownIsFree, let entry = absence(nil, span: ownSpan, slot: interval) {
                entries.append(entry)
            }
            entries += groupEntries

            let number = ownItems.first.map(\.1.number).flatMap { $0.isEmpty ? nil : $0 }
                ?? cluster.first(where: { !$0.pair.number.isEmpty })?.pair.number
                ?? ""
            let slot = Slot(
                id: "slot-\(interval.start.timeIntervalSince1970)",
                interval: interval,
                number: number,
                entries: entries
            )
            keyed.append((interval.start, 1, .slot(slot)))
        }

        var lastKey = Date.distantPast
        for (index, pair) in own.enumerated() {
            if let start = pair.interval?.start {
                lastKey = start
                continue
            }
            let slot = Slot(
                id: "slot-untimed-\(pair.id)",
                interval: nil,
                number: pair.number,
                entries: [.own(index: index, id: pair.id, jointGroupIDs: [])]
            )
            keyed.append((lastKey, 2, .slot(slot)))
        }

        for window in timeline.windows {
            keyed.append((window.start, 0, .window(window)))
        }
        if let end = timeline.end {
            var homes: [Date: (own: Bool, groups: [String])] = [:]
            for finish in end.finishes {
                if finish.isOwn {
                    homes[finish.at, default: (false, [])].own = true
                } else {
                    homes[finish.at, default: (false, [])].groups.append(finish.id)
                }
            }
            for (at, home) in homes {
                keyed.append((at, 0, .home(Home(at: at, includesOwn: home.own, groupIDs: home.groups, isEveryone: end.isTogether))))
            }
        }

        sections = keyed
            .enumerated()
            .sorted { ($0.element.key, $0.element.order, $0.offset) < ($1.element.key, $1.element.order, $1.offset) }
            .map(\.element.section)
    }
}
