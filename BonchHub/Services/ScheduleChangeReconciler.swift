import Foundation

nonisolated struct LessonSnapshot: Equatable {
    let subject: String?
    let teacher: String?
    let room: String?
    let type: String?

    var isEmpty: Bool {
        [subject, teacher, room, type].allSatisfy { ($0 ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
    }

    static let empty = LessonSnapshot(subject: nil, teacher: nil, room: nil, type: nil)
}

nonisolated struct ScheduleFieldDiff: Equatable, Identifiable {
    enum Field: String { case subject, teacher, room, type }

    let field: Field
    let old: String?
    let new: String?

    var id: String { field.rawValue }

    var label: String {
        switch field {
        case .subject: return "Предмет"
        case .teacher: return "Преподаватель"
        case .room:    return "Аудитория"
        case .type:    return "Тип занятия"
        }
    }
}

nonisolated enum ScheduleChangeKind {
    case added
    case removed
    case modified
    case moved
}

nonisolated struct ScheduleSlotOrigin: Equatable {
    let dayIndex: Int
    let pairNumber: String
    let timeStart: String
    let lessonDate: Date?
}

nonisolated struct ResolvedScheduleChange: Identifiable, Equatable {
    let id: String
    let weekDate: String
    let dayIndex: Int
    let pairNumber: String
    let timeStart: String
    let timeEnd: String
    let detectedAt: String
    let lessonDate: Date?
    let kind: ScheduleChangeKind
    let old: LessonSnapshot
    let new: LessonSnapshot
    let diffs: [ScheduleFieldDiff]
    let origin: ScheduleSlotOrigin?

    var primary: LessonSnapshot { kind == .removed ? old : new }

    var subjectChanged: Bool { diffs.contains { $0.field == .subject } }
}

nonisolated enum ScheduleChangeReconciler {

    static func resolve(_ items: [ScheduleChangeItem]) -> [ResolvedScheduleChange] {
        let groups = Dictionary(grouping: items) { slotKey(for: $0) }
        let folded = groups.values.compactMap { fold($0) }

        return linkMoves(folded).sorted(by: ordering)
    }

    private static func fold(_ slotItems: [ScheduleChangeItem]) -> ResolvedScheduleChange? {
        let ordered = slotItems.sorted { $0.detected_at < $1.detected_at }
        guard let first = ordered.first, let last = ordered.last else { return nil }

        let initial = snapshot(oldOf: first)
        let final = snapshot(newOf: last)

        let kind: ScheduleChangeKind
        switch (initial.isEmpty, final.isEmpty) {
        case (true, false):  kind = .added
        case (false, true):  kind = .removed
        case (false, false): kind = .modified
        case (true, true):   return nil
        }

        let diffs = kind == .modified ? fieldDiffs(from: initial, to: final) : []

        if kind == .modified && diffs.isEmpty { return nil }

        return ResolvedScheduleChange(
            id: slotKey(for: last),
            weekDate: last.week_date,
            dayIndex: last.day_index,
            pairNumber: last.pair_number,
            timeStart: last.time_start,
            timeEnd: last.time_end,
            detectedAt: last.detected_at,
            lessonDate: lessonDate(weekStart: last.week_date, dayIndex: last.day_index),
            kind: kind,
            old: initial,
            new: final,
            diffs: diffs,
            origin: nil
        )
    }

    private static func linkMoves(_ changes: [ResolvedScheduleChange]) -> [ResolvedScheduleChange] {
        let removals = changes.filter { $0.kind == .removed }
        let additions = changes.filter { $0.kind == .added }
        guard !removals.isEmpty, !additions.isEmpty else { return changes }

        let others = changes.filter { $0.kind != .removed && $0.kind != .added }
        var moves: [ResolvedScheduleChange] = []

        func key(_ c: ResolvedScheduleChange) -> String {
            "\(c.weekDate)|\(ScheduleFieldNormalizer.subject(c.primary.subject))"
        }
        let addedByKey = Dictionary(grouping: additions.indices, by: { key(additions[$0]) })
        var usedAdditions = Set<Int>()
        var matchedRemovals = Set<Int>()

        for (ri, removal) in removals.enumerated() {
            guard let candidates = addedByKey[key(removal)] else { continue }
            let match = candidates
                .filter { !usedAdditions.contains($0) && !sameSlot(removal, additions[$0]) }
                .min { slotDistance(removal, additions[$0]) < slotDistance(removal, additions[$1]) }
            guard let ai = match else { continue }
            usedAdditions.insert(ai)
            matchedRemovals.insert(ri)
            moves.append(makeMove(from: removal, to: additions[ai]))
        }

        let leftoverRemovals = removals.enumerated()
            .filter { !matchedRemovals.contains($0.offset) }.map { $0.element }
        let leftoverAdditions = additions.enumerated()
            .filter { !usedAdditions.contains($0.offset) }.map { $0.element }

        return others + moves + leftoverRemovals + leftoverAdditions
    }

    private static func makeMove(from removal: ResolvedScheduleChange,
                                 to addition: ResolvedScheduleChange) -> ResolvedScheduleChange {
        let diffs = fieldDiffs(from: removal.old, to: addition.new).filter { $0.field != .subject }
        let detected = max(removal.detectedAt, addition.detectedAt)
        return ResolvedScheduleChange(
            id: "move|\(addition.id)|\(removal.id)",
            weekDate: addition.weekDate,
            dayIndex: addition.dayIndex,
            pairNumber: addition.pairNumber,
            timeStart: addition.timeStart,
            timeEnd: addition.timeEnd,
            detectedAt: detected,
            lessonDate: addition.lessonDate,
            kind: .moved,
            old: removal.old,
            new: addition.new,
            diffs: diffs,
            origin: ScheduleSlotOrigin(
                dayIndex: removal.dayIndex,
                pairNumber: removal.pairNumber,
                timeStart: removal.timeStart,
                lessonDate: removal.lessonDate
            )
        )
    }

    private static func sameSlot(_ a: ResolvedScheduleChange, _ b: ResolvedScheduleChange) -> Bool {
        a.dayIndex == b.dayIndex &&
        ScheduleFieldNormalizer.time(a.timeStart) == ScheduleFieldNormalizer.time(b.timeStart) &&
        a.pairNumber.trimmingCharacters(in: .whitespaces) == b.pairNumber.trimmingCharacters(in: .whitespaces)
    }

    private static func slotDistance(_ a: ResolvedScheduleChange, _ b: ResolvedScheduleChange) -> Int {
        let dayGap = abs(a.dayIndex - b.dayIndex) * 100
        let pairGap = abs((Int(a.pairNumber) ?? 0) - (Int(b.pairNumber) ?? 0))
        return dayGap + pairGap
    }

    private static func snapshot(oldOf item: ScheduleChangeItem) -> LessonSnapshot {
        guard item.change_type != "added" else { return .empty }
        return LessonSnapshot(subject: item.old_subject, teacher: item.old_teacher,
                              room: item.old_room, type: item.old_type)
    }

    private static func snapshot(newOf item: ScheduleChangeItem) -> LessonSnapshot {
        guard item.change_type != "removed" else { return .empty }
        return LessonSnapshot(subject: item.new_subject, teacher: item.new_teacher,
                              room: item.new_room, type: item.new_type)
    }

    private static func fieldDiffs(from old: LessonSnapshot, to new: LessonSnapshot) -> [ScheduleFieldDiff] {
        var result: [ScheduleFieldDiff] = []
        let N = ScheduleFieldNormalizer.self

        if N.subject(old.subject) != N.subject(new.subject) {
            result.append(.init(field: .subject, old: old.subject, new: new.subject))
        }
        if N.teacher(old.teacher) != N.teacher(new.teacher) {
            result.append(.init(field: .teacher, old: old.teacher, new: new.teacher))
        }
        if N.room(old.room) != N.room(new.room) {
            result.append(.init(field: .room, old: old.room, new: new.room))
        }
        if N.type(old.type) != N.type(new.type) {
            result.append(.init(field: .type, old: old.type, new: new.type))
        }
        return result
    }

    private static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }()

    private static let weekDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static func lessonDate(weekStart: String, dayIndex: Int) -> Date? {
        guard let start = weekDateFormatter.date(from: weekStart) else { return nil }
        return calendar.date(byAdding: .day, value: dayIndex, to: start)
    }

    private static func slotKey(for item: ScheduleChangeItem) -> String {
        let pair = item.pair_number.trimmingCharacters(in: .whitespaces)
        let slot = pair.isEmpty ? ScheduleFieldNormalizer.time(item.time_start) : pair
        return "\(item.week_date)|\(item.day_index)|\(slot)"
    }

    private static func ordering(_ lhs: ResolvedScheduleChange, _ rhs: ResolvedScheduleChange) -> Bool {
        if lhs.detectedAt != rhs.detectedAt { return lhs.detectedAt > rhs.detectedAt }
        if lhs.dayIndex != rhs.dayIndex { return lhs.dayIndex < rhs.dayIndex }
        return lhs.pairNumber.localizedStandardCompare(rhs.pairNumber) == .orderedAscending
    }
}

nonisolated enum ScheduleFieldNormalizer {

    static func subject(_ value: String?) -> String {
        collapsed(value).trimmingCharacters(in: CharacterSet(charactersIn: ".,;"))
    }

    static func teacher(_ value: String?) -> String {
        let cleaned = collapsed(value)
        guard !cleaned.isEmpty else { return "" }
        let parts = cleaned
            .components(separatedBy: CharacterSet(charactersIn: " ."))
            .filter { !$0.isEmpty }
        guard let surname = parts.first else { return cleaned }
        let initials = parts.dropFirst().compactMap { $0.first.map(String.init) }
        return ([surname] + initials).joined(separator: "|")
    }

    static func room(_ value: String?) -> String {
        let tokens = collapsed(value)
            .components(separatedBy: CharacterSet(charactersIn: " ,;/"))
            .filter { !$0.isEmpty }
        return Set(tokens).sorted().joined(separator: ",")
    }

    static func type(_ value: String?) -> String {
        let key = collapsed(value).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return typeCanon[key] ?? key
    }

    static func time(_ value: String?) -> String {
        collapsed(value).replacingOccurrences(of: ".", with: ":")
    }

    private static func collapsed(_ value: String?) -> String {
        (value ?? "")
            .lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static let typeCanon: [String: String] = [
        "лк": "лекция", "лек": "лекция", "лекция": "лекция", "лекции": "лекция",
        "пр": "практика", "пз": "практика", "практ": "практика",
        "практика": "практика", "практическое": "практика",
        "практическое занятие": "практика",
        "лаб": "лабораторная", "лб": "лабораторная",
        "лабораторная": "лабораторная", "лабораторная работа": "лабораторная",
        "конс": "консультация", "консультация": "консультация",
    ]
}
