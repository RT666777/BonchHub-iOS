import Foundation

nonisolated struct ComparisonTimeline: Equatable, Sendable {
    nonisolated struct Pair: Equatable, Sendable {
        let id: String
        let start: Date?
        let end: Date?
        let subject: String
        let room: String
        var number: String = ""

        var interval: DateInterval? {
            guard let start, let end, end > start else { return nil }
            return DateInterval(start: start, end: end)
        }
    }

    nonisolated enum GroupDay: Equatable, Sendable {
        case loading
        case failed
        case loaded([Pair])
    }

    nonisolated struct Group: Equatable, Sendable {
        let id: String
        let name: String
        let day: GroupDay
    }

    nonisolated enum Companion: Equatable, Sendable {
        case joint
        case same(String)
        case pair(String)
        case free
        case loading
        case failed
    }

    nonisolated struct Line: Equatable, Sendable, Identifiable {
        let groupID: String
        let groupName: String
        let companion: Companion
        var id: String { groupID }
    }

    nonisolated struct ForeignLine: Equatable, Sendable, Identifiable {
        let id: String
        let groupID: String
        let groupName: String
        let text: String
    }

    nonisolated struct End: Equatable, Sendable {
        let at: Date
        let detail: [Detail]
        var finishes: [Finish] = []
        var idleNames: [String] = []

        var isTogether: Bool {
            finishes.count > 1
                && finishes.contains(where: \.isOwn)
                && Set(finishes.map(\.at)).count == 1
                && idleNames.isEmpty
        }
    }

    nonisolated struct Finish: Equatable, Sendable, Identifiable {
        let id: String
        let name: String
        let at: Date
        let isOwn: Bool
    }

    nonisolated struct Detail: Equatable, Sendable, Identifiable {
        nonisolated enum Kind: Equatable, Sendable {
            case lastToFinish
            case failed
        }

        let kind: Kind
        let text: String
        var id: String { text }
    }

    nonisolated enum Row: Equatable, Sendable, Identifiable {
        case lesson(index: Int, id: String, lines: [Line])
        case foreign(DateInterval, lines: [ForeignLine])
        case window(DateInterval)
        case ownFree
        case end(End)

        var id: String {
            switch self {
            case let .lesson(_, id, _): return "lesson-\(id)"
            case let .foreign(interval, _): return "foreign-\(interval.start.timeIntervalSince1970)"
            case let .window(interval): return "window-\(interval.start.timeIntervalSince1970)"
            case .ownFree: return "own-free"
            case .end: return "end"
            }
        }
    }

    nonisolated struct Concurrent: Equatable, Sendable, Identifiable {
        nonisolated enum State: Equatable, Sendable {
            case loading
            case failed
            case free
            case pairs([ConcurrentPair])
        }

        let groupID: String
        let groupName: String
        let state: State
        var id: String { groupID }
    }

    nonisolated struct ConcurrentPair: Equatable, Sendable, Identifiable {
        let id: String
        let subject: String
        let room: String
        let time: String
        let isJoint: Bool
        var isSameTime: Bool = false
    }

    let rows: [Row]
    let ownIsFree: Bool
    let isEmptyForEveryone: Bool

    var windows: [DateInterval] {
        rows.compactMap { row in
            if case let .window(interval) = row { return interval }
            return nil
        }
    }

    var end: End? {
        for row in rows {
            if case let .end(end) = row { return end }
        }
        return nil
    }

    init(
        ownID: String,
        own: [Pair],
        groups: [Group],
        calendar: Calendar,
        minimumWindow: TimeInterval = CommonFreeTime.minimumWindow
    ) {
        let ownIntervals = own.map(\.interval)

        var assigned: [Int: [String: [Pair]]] = [:]
        var unassigned: [(group: Group, pair: Pair, interval: DateInterval)] = []

        for group in groups {
            guard case let .loaded(pairs) = group.day else { continue }
            for pair in pairs {
                guard let interval = pair.interval else { continue }
                let best = ownIntervals.enumerated()
                    .compactMap { index, own -> (Int, TimeInterval)? in
                        guard let own, let overlap = own.intersection(with: interval), overlap.duration > 0 else { return nil }
                        return (index, overlap.duration)
                    }
                    .max { $0.1 < $1.1 }
                if let best {
                    assigned[best.0, default: [:]][group.id, default: []].append(pair)
                } else {
                    unassigned.append((group, pair, interval))
                }
            }
        }

        var keyed: [(key: Date, order: Int, row: Row)] = []

        var lastKey = Date.distantPast
        for (index, pair) in own.enumerated() {
            let key = pair.start ?? lastKey
            lastKey = key
            let lines: [Line] = pair.interval == nil ? [] : groups.map { group in
                Line(
                    groupID: group.id,
                    groupName: group.name,
                    companion: Self.companion(
                        of: group,
                        with: assigned[index]?[group.id] ?? [],
                        for: pair,
                        calendar: calendar
                    )
                )
            }
            keyed.append((key, 1, .lesson(index: index, id: pair.id, lines: lines)))
        }

        let order = Dictionary(uniqueKeysWithValues: groups.enumerated().map { ($1.id, $0) })
        var cluster: [(group: Group, pair: Pair, interval: DateInterval)] = []
        var clusterInterval: DateInterval?
        func flush() {
            guard let interval = clusterInterval else { return }
            let lines = cluster
                .sorted { (order[$0.group.id] ?? 0, $0.interval.start) < (order[$1.group.id] ?? 0, $1.interval.start) }
                .map { item in
                    ForeignLine(
                        id: "\(item.group.id)-\(item.pair.id)",
                        groupID: item.group.id,
                        groupName: item.group.name,
                        text: Self.pairText(subject: item.pair.subject, room: item.pair.room)
                    )
                }
            keyed.append((interval.start, 2, .foreign(interval, lines: lines)))
            cluster = []
            clusterInterval = nil
        }
        for item in unassigned.sorted(by: { $0.interval.start < $1.interval.start }) {
            if let current = clusterInterval, item.interval.start < current.end {
                clusterInterval = DateInterval(start: current.start, end: max(current.end, item.interval.end))
            } else {
                flush()
                clusterInterval = item.interval
            }
            cluster.append(item)
        }
        flush()

        let ownHasPairs = !own.isEmpty
        let isLoading = groups.contains { $0.day == .loading }
        let othersHavePairs = groups.contains { group in
            if case let .loaded(pairs) = group.day { return !pairs.isEmpty }
            return false
        }
        let hasFailed = groups.contains { $0.day == .failed }

        if !ownHasPairs, othersHavePairs || isLoading {
            keyed.append((.distantPast, 0, .ownFree))
        }

        if !isLoading {
            var participants = [CommonFreeTime.Participant(id: ownID, busy: own.compactMap(\.interval))]
            for group in groups {
                if case let .loaded(pairs) = group.day {
                    participants.append(.init(id: group.id, busy: pairs.compactMap(\.interval)))
                }
            }

            if participants.count > 1 {
                let time = CommonFreeTime(participants: participants, minimumWindow: minimumWindow)
                for window in time.windows {
                    keyed.append((window.start, 3, .window(window)))
                }
                if let allFreeAt = time.allFreeAt {
                    let detail = Self.endDetail(
                        time,
                        ownID: ownID,
                        names: Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0.name) }),
                        failed: groups.filter { $0.day == .failed }.map(\.name),
                        calendar: calendar
                    )
                    var finishes: [Finish] = []
                    if let ownEnd = time.endByParticipant[ownID] {
                        finishes.append(Finish(id: ownID, name: "Вы", at: ownEnd, isOwn: true))
                    }
                    var idle: [String] = []
                    for group in groups {
                        guard case .loaded = group.day else { continue }
                        if let end = time.endByParticipant[group.id] {
                            finishes.append(Finish(id: group.id, name: group.name, at: end, isOwn: false))
                        } else {
                            idle.append(group.name)
                        }
                    }
                    keyed.append((.distantFuture, 4, .end(End(at: allFreeAt, detail: detail, finishes: finishes, idleNames: idle))))
                }
            }
        }

        rows = keyed
            .enumerated()
            .sorted { lhs, rhs in
                (lhs.element.key, lhs.element.order, lhs.offset) < (rhs.element.key, rhs.element.order, rhs.offset)
            }
            .map(\.element.row)
        ownIsFree = !ownHasPairs
        isEmptyForEveryone = !ownHasPairs && !othersHavePairs && !isLoading && !hasFailed
    }

    static func concurrent(of group: Group, with own: Pair, calendar: Calendar) -> Concurrent {
        let state: Concurrent.State
        switch group.day {
        case .loading: state = .loading
        case .failed: state = .failed
        case .loaded(let pairs):
            let overlapping = pairs.filter { pair in
                guard let interval = pair.interval, let ownInterval = own.interval,
                      let overlap = interval.intersection(with: ownInterval) else { return false }
                return overlap.duration > 0
            }
            state = overlapping.isEmpty ? .free : .pairs(overlapping.map { pair in
                ConcurrentPair(
                    id: pair.id,
                    subject: cleanSubject(pair.subject),
                    room: pair.room,
                    time: [pair.start, pair.end]
                        .compactMap { $0.map { CommonFreeTime.clock($0, calendar: calendar) } }
                        .joined(separator: "–"),
                    isJoint: isJoint(pair, with: own),
                    isSameTime: pair.start == own.start && pair.end == own.end
                )
            })
        }
        return Concurrent(groupID: group.id, groupName: group.name, state: state)
    }

    private static func companion(of group: Group, with pairs: [Pair], for own: Pair, calendar: Calendar) -> Companion {
        switch group.day {
        case .loading: return .loading
        case .failed: return .failed
        case .loaded:
            guard let first = pairs.first else { return .free }
            func shiftedStart(_ pair: Pair) -> String? {
                guard let start = pair.start, start != own.start else { return nil }
                return CommonFreeTime.clock(start, calendar: calendar)
            }

            if pairs.contains(where: { isJoint($0, with: own) }) {
                return .joint
            }

            if let same = pairs.first(where: { normalized($0.subject) == normalized(own.subject) }) {
                let parts = [
                    "тоже \(lowercasedFirst(cleanSubject(own.subject)))",
                    shiftedStart(same).map { "в \($0)" },
                    same.room.isEmpty || same.room == own.room ? nil : same.room,
                ]
                return .same(parts.compactMap { $0 }.joined(separator: " · "))
            }
            let subjects = pairs.map { cleanSubject($0.subject) }.joined(separator: ", ")
            let text = pairText(subject: subjects, room: first.room)
            return .pair(shiftedStart(first).map { "\($0) · \(text)" } ?? text)
        }
    }

    static func isJoint(_ pair: Pair, with own: Pair) -> Bool {
        normalized(pair.subject) == normalized(own.subject)
            && pair.start == own.start
            && (pair.room.isEmpty || own.room.isEmpty || normalizedRoom(pair.room) == normalizedRoom(own.room))
    }

    private static func normalizedRoom(_ room: String) -> Set<String> {
        Set(room.lowercased().components(separatedBy: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }

    static func pairText(subject: String, room: String) -> String {
        let subject = cleanSubject(subject)
        return room.isEmpty ? subject : "\(subject) · \(room)"
    }

    static func endDetail(
        _ time: CommonFreeTime,
        ownID: String,
        names: [String: String],
        failed: [String],
        calendar: Calendar
    ) -> [Detail] {
        var lines: [Detail] = []
        let others = time.lastToFinish.filter { $0 != ownID }.compactMap { names[$0] }
        let withPairs = time.endByParticipant.count

        if time.endByParticipant[ownID] != nil, time.lastToFinish.contains(ownID) {
            let text: String
            if others.isEmpty {
                text = withPairs == 1 ? "У остальных пар нет" : "Последними заканчиваете вы"
            } else if time.lastToFinish.count == withPairs {
                text = "Заканчиваете вместе"
            } else {
                text = "Вы и \(joined(others)) заканчиваете последними"
            }
            lines.append(Detail(kind: .lastToFinish, text: text))
        } else {
            lines.append(Detail(kind: .lastToFinish, text: lastFinishing(others)))
        }

        if !failed.isEmpty {
            lines.append(Detail(kind: .failed, text: "Без \(joined(failed)): не загрузилось"))
        }
        return lines
    }

    private static func lastFinishing(_ names: [String]) -> String {
        names.count == 1
            ? "Последней заканчивает \(names[0])"
            : "Последними заканчивают \(joined(names))"
    }

    static func joined(_ names: [String]) -> String {
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " и " + names[names.count - 1]
    }

    static func cleanSubject(_ subject: String) -> String {
        subject.components(separatedBy: "(").first?.trimmingCharacters(in: .whitespaces) ?? subject
    }

    private static func normalized(_ subject: String) -> String {
        cleanSubject(subject).lowercased()
    }

    private static func lowercasedFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        let second = text.dropFirst().first
        if let second, second.isUppercase { return text }
        return first.lowercased() + text.dropFirst()
    }
}
