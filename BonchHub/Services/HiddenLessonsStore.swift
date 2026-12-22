import Foundation
import Combine

nonisolated struct HiddenLessonRule: Codable, Hashable, Identifiable, Sendable {
    enum Scope: String, Codable, Sendable {
        case once
        case sameType
        case subject
    }

    let id: UUID
    let groupID: String
    let scope: Scope
    let subject: String
    let type: LessonType?
    let date: Date?
    let startTime: String?
    let createdAt: Date

    func matches(_ lesson: Lesson, calendar: Calendar = .currentRu) -> Bool {
        guard Self.subjectKey(lesson.cleanSubjectName) == Self.subjectKey(subject) else { return false }
        switch scope {
        case .subject:
            return true
        case .sameType:
            return lesson.type == type
        case .once:
            guard lesson.type == type, let date else { return false }
            return calendar.isDate(date, inSameDayAs: lesson.date) && lesson.startTime == startTime
        }
    }

    var scopeDescription: String {
        switch scope {
        case .subject:
            return "Весь предмет"
        case .sameType:
            return "Все: \(type?.pluralTitle ?? "пары этого вида")"
        case .once:
            guard let date else { return "Одна пара" }
            let day = Self.dayFormatter.string(from: date)
            return startTime.map { "Только \(day), \($0)" } ?? "Только \(day)"
        }
    }

    static func subjectKey(_ subject: String) -> String {
        subject.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "d MMMM"
        return formatter
    }()
}

extension LessonType {
    nonisolated var pluralTitle: String {
        switch self {
        case .lecture: return "лекции"
        case .practice: return "практики"
        case .lab: return "лабораторные"
        case .credit: return "зачёты"
        case .exam: return "экзамены"
        case .consultation: return "консультации"
        case .unknown: return "такие пары"
        }
    }
}

final class HiddenLessonsStore: ObservableObject {
    static let shared = HiddenLessonsStore()

    @Published private(set) var rules: [HiddenLessonRule]
    @Published var showsHiddenInSchedule: Bool {
        didSet { defaults.set(showsHiddenInSchedule, forKey: Self.showsKey) }
    }

    private let defaults: UserDefaults
    private static let rulesKey = "hiddenLessons.rules.v1"
    private static let showsKey = "hiddenLessons.showsInSchedule"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.data(forKey: Self.rulesKey)
            .flatMap { try? JSONDecoder().decode([HiddenLessonRule].self, from: $0) } ?? []
        let today = Calendar.currentRu.startOfDay(for: Date())
        rules = stored.filter { rule in
            guard rule.scope == .once, let date = rule.date else { return true }
            return date >= today
        }
        showsHiddenInSchedule = defaults.object(forKey: Self.showsKey) as? Bool ?? true
        if rules.count != stored.count { persist() }
    }

    var currentGroupID: String {
        defaults.string(forKey: "selectedGroupId") ?? ""
    }

    var currentGroupRules: [HiddenLessonRule] {
        rules.filter { $0.groupID == currentGroupID }.sorted { $0.createdAt > $1.createdAt }
    }

    func matchingRules(for lesson: Lesson) -> [HiddenLessonRule] {
        let groupID = currentGroupID
        return rules.filter { $0.groupID == groupID && $0.matches(lesson) }
    }

    func isHidden(_ lesson: Lesson) -> Bool {
        let groupID = currentGroupID
        return rules.contains { $0.groupID == groupID && $0.matches(lesson) }
    }

    @discardableResult
    func hide(_ lesson: Lesson, scope: HiddenLessonRule.Scope) -> HiddenLessonRule {
        let rule = HiddenLessonRule(
            id: UUID(),
            groupID: currentGroupID,
            scope: scope,
            subject: lesson.cleanSubjectName,
            type: scope == .subject ? nil : lesson.type,
            date: scope == .once ? Calendar.currentRu.startOfDay(for: lesson.date) : nil,
            startTime: scope == .once ? lesson.startTime : nil,
            createdAt: Date()
        )
        rules.append(rule)
        persist()
        return rule
    }

    @discardableResult
    func unhide(_ lesson: Lesson) -> [HiddenLessonRule] {
        let removed = matchingRules(for: lesson)
        guard !removed.isEmpty else { return [] }
        let ids = Set(removed.map(\.id))
        rules.removeAll { ids.contains($0.id) }
        persist()
        return removed
    }

    func remove(_ rule: HiddenLessonRule) {
        rules.removeAll { $0.id == rule.id }
        persist()
    }

    func restore(_ restored: [HiddenLessonRule]) {
        let existing = Set(rules.map(\.id))
        rules.append(contentsOf: restored.filter { !existing.contains($0.id) })
        persist()
    }

    func removeAllForCurrentGroup() {
        let groupID = currentGroupID
        rules.removeAll { $0.groupID == groupID }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(rules) {
            defaults.set(data, forKey: Self.rulesKey)
        }
        LessonReminderScheduler.shared.scheduleUpdate()
        CalendarSyncService.shared.scheduleUpdate()
    }
}
