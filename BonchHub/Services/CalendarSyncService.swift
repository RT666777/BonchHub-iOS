import Combine
import EventKit
import UIKit

@MainActor
final class CalendarSyncService: ObservableObject {
    static let shared = CalendarSyncService()

    enum Access: Equatable {
        case notDetermined
        case granted
        case writeOnly
        case denied
        case restricted
    }

    enum Phase: Equatable {
        case idle
        case syncing
        case failed(String)
    }

    static let alarmOptions: [Int] = [5, 10, 15, 30, 60]

    @Published private(set) var isEnabled: Bool
    @Published private(set) var access: Access = .notDetermined
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var lastSyncAt: Date?
    @Published private(set) var eventCount: Int
    @Published private(set) var calendarInfo: CalendarInfo?
    @Published private(set) var wasRemovedExternally: Bool

    @Published var alarmMinutes: Int? {
        didSet {
            guard alarmMinutes != oldValue else { return }
            defaults.set(alarmMinutes ?? 0, forKey: Keys.alarmMinutes)
            scheduleUpdate(immediately: true)
        }
    }

    @Published var includesNotes: Bool {
        didSet {
            guard includesNotes != oldValue else { return }
            defaults.set(includesNotes, forKey: Keys.includesNotes)
            scheduleUpdate(immediately: true)
        }
    }

    struct CalendarInfo: Equatable {
        let title: String
        let sourceTitle: String
        let color: UIColor
    }

    private enum Keys {
        static let isEnabled = "calendarSync.enabled"
        static let calendarID = "calendarSync.calendarID"
        static let groupID = "calendarSync.groupID"
        static let alarmMinutes = "calendarSync.alarmMinutes"
        static let includesNotes = "calendarSync.includesNotes"
        static let lastSyncAt = "calendarSync.lastSyncAt"
        static let eventCount = "calendarSync.eventCount"
        static let removedExternally = "calendarSync.removedExternally"
    }

    private static let horizonWeeks = 30

    private let store = EKEventStore()
    private let defaults = UserDefaults.standard
    private var pendingUpdate: Task<Void, Never>?
    private var isSyncing = false
    private var needsAnotherPass = false

    private init() {
        isEnabled = defaults.bool(forKey: Keys.isEnabled)
        let alarm = defaults.integer(forKey: Keys.alarmMinutes)
        alarmMinutes = alarm > 0 ? alarm : nil
        includesNotes = defaults.object(forKey: Keys.includesNotes) as? Bool ?? true
        lastSyncAt = defaults.object(forKey: Keys.lastSyncAt) as? Date
        eventCount = defaults.integer(forKey: Keys.eventCount)
        wasRemovedExternally = defaults.bool(forKey: Keys.removedExternally)
        refreshAccess()
        refreshCalendarInfo()
    }

    @discardableResult
    func enable() async -> Bool {
        refreshAccess()
        if access == .notDetermined {
            do {
                _ = try await store.requestFullAccessToEvents()
            } catch {
                print("[CalendarSync] Запрос доступа не удался: \(error)")
            }
            refreshAccess()
        }
        guard access == .granted else { return false }

        if let id = defaults.string(forKey: Keys.calendarID), store.calendar(withIdentifier: id) == nil {
            defaults.removeObject(forKey: Keys.calendarID)
        }

        setRemovedExternally(false)
        isEnabled = true
        defaults.set(true, forKey: Keys.isEnabled)
        await sync()
        return true
    }

    func disable(removingCalendar: Bool) {
        pendingUpdate?.cancel()
        isEnabled = false
        defaults.set(false, forKey: Keys.isEnabled)
        phase = .idle

        guard removingCalendar else { return }
        if let calendar = ownCalendar() {
            do {
                try store.removeCalendar(calendar, commit: true)
            } catch {
                print("[CalendarSync] Календарь не удалился: \(error)")
            }
        }
        forgetCalendar()
    }

    func scheduleUpdate(immediately: Bool = false) {
        guard isEnabled else { return }
        pendingUpdate?.cancel()
        pendingUpdate = Task { [weak self] in
            if !immediately {
                try? await Task.sleep(for: .milliseconds(800))
            }
            guard !Task.isCancelled else { return }
            await self?.sync()
        }
    }

    func syncNow() async {
        pendingUpdate?.cancel()
        await sync()
    }

    func refreshAccess() {
        access = switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .writeOnly: .writeOnly
        case .denied: .denied
        case .restricted: .restricted
        case .notDetermined: .notDetermined
        @unknown default: .denied
        }
    }

    private func sync() async {
        guard isEnabled else { return }
        guard !isSyncing else {
            needsAnotherPass = true
            return
        }
        isSyncing = true
        defer {
            isSyncing = false
            if needsAnotherPass {
                needsAnotherPass = false
                scheduleUpdate()
            }
        }

        refreshAccess()
        guard access == .granted else {
            phase = .failed("Нет доступа к Календарю")
            return
        }

        let manager = SharedScheduleManager()
        guard let group = manager.selectedGroup else {
            phase = .failed("Сначала выберите группу в расписании")
            return
        }

        phase = .syncing
        if let groupID = Int(group.group_id) {
            SemesterScheduleStore.shared.load(groupId: groupID)
        }

        let title = Self.calendarTitle(groupName: group.group_name)
        guard let calendar = resolveCalendar(title: title) else { return }

        do {
            let count = try reconcile(calendar: calendar, group: group, manager: manager)
            defaults.set(group.group_id, forKey: Keys.groupID)
            let now = Date()
            lastSyncAt = now
            eventCount = count
            defaults.set(now, forKey: Keys.lastSyncAt)
            defaults.set(count, forKey: Keys.eventCount)
            phase = .idle
        } catch {
            store.reset()
            print("[CalendarSync] Сверка не удалась: \(error)")
            phase = .failed("Не удалось обновить календарь")
        }
        refreshCalendarInfo()
    }

    private func reconcile(calendar: EKCalendar, group: GroupResponse, manager: SharedScheduleManager) throws -> Int {
        let cal = Calendar.currentRu
        let now = Date()
        guard let firstMonday = cal.dateInterval(of: .weekOfYear, for: now)?.start else { return 0 }

        let plan = buildPlan(firstMonday: firstMonday, group: group, manager: manager)
        let rangeEnd = cal.date(byAdding: .weekOfYear, value: Self.horizonWeeks + 1, to: firstMonday) ?? now

        let groupChanged = defaults.string(forKey: Keys.groupID).map { $0 != group.group_id } ?? false

        let predicate = store.predicateForEvents(withStart: firstMonday, end: rangeEnd, calendars: [calendar])
        let existing = store.events(matching: predicate)

        var wanted: [EventDraft: Int] = [:]
        for draft in plan.drafts { wanted[draft, default: 0] += 1 }

        var changed = false
        for event in existing {
            guard event.startDate >= firstMonday else { continue }
            let draft = EventDraft(event: event)
            if !groupChanged, let count = wanted[draft], count > 0 {
                wanted[draft] = count - 1
                continue
            }
            let week = cal.dateInterval(of: .weekOfYear, for: event.startDate)?.start
            guard groupChanged || week.map(plan.knownWeeks.contains) == true else { continue }
            try store.remove(event, span: .thisEvent, commit: false)
            changed = true
        }

        for (draft, count) in wanted where count > 0 {
            for _ in 0..<count {
                try store.save(draft.makeEvent(in: store, calendar: calendar), span: .thisEvent, commit: false)
                changed = true
            }
        }

        if changed {
            try store.commit()
        }
        return plan.drafts.count
    }

    private struct Plan {
        var drafts: [EventDraft] = []
        var knownWeeks: Set<Date> = []
    }

    private func buildPlan(firstMonday: Date, group: GroupResponse, manager: SharedScheduleManager) -> Plan {
        let cal = Calendar.currentRu
        let semester = SemesterScheduleStore.shared
        let snapshot = semester.schedule.flatMap { $0.groupId == Int(group.group_id) ? $0 : nil }
        let hidden = HiddenLessonsStore.shared

        var lastMonday = cal.date(byAdding: .weekOfYear, value: 1, to: firstMonday) ?? firstMonday
        if let lastDay = snapshot?.lastDay, lastDay > lastMonday {
            lastMonday = lastDay
        }
        let horizon = cal.date(byAdding: .weekOfYear, value: Self.horizonWeeks, to: firstMonday) ?? lastMonday
        lastMonday = min(lastMonday, horizon)

        let context = EventDraft.Context(
            groupName: group.group_name,
            alarmMinutes: alarmMinutes,
            includesNotes: includesNotes
        )

        var plan = Plan()
        var monday = firstMonday
        while monday <= lastMonday {
            let snapshotState = snapshot?.state(forWeekContaining: monday) ?? .outsideTerm
            let lessons = weekLessons(
                cached: manager.loadSchedule(for: monday),
                cachedAt: manager.cacheDate(for: monday),
                snapshotState: snapshotState,
                snapshotAt: semester.fetchedAt
            )

            if let lessons {
                plan.knownWeeks.insert(monday)
                plan.drafts += lessons
                    .filter { !hidden.isHidden($0) }
                    .map { EventDraft(lesson: $0, context: context) }
            }

            guard let next = cal.date(byAdding: .weekOfYear, value: 1, to: monday) else { break }
            monday = next
        }
        return plan
    }

    private func weekLessons(
        cached: [Lesson]?,
        cachedAt: Date?,
        snapshotState: SemesterWeekState,
        snapshotAt: Date?
    ) -> [Lesson]? {
        let snapshotLessons: [Lesson]? = if case let .collected(lessons) = snapshotState { lessons } else { nil }

        switch (cached, snapshotLessons) {
        case let (cached?, snapshot?):
            if let cachedAt, let snapshotAt, cachedAt < snapshotAt {
                let ids = Set(snapshot.map(\.id))
                let extras = cached.filter { ($0.type.isAssessment || $0.type == .consultation) && !ids.contains($0.id) }
                return snapshot + extras
            }
            return cached
        case let (cached?, nil):
            return cached.isEmpty ? nil : cached
        case let (nil, snapshot?):
            return snapshot
        case (nil, nil):
            return nil
        }
    }

    private func ownCalendar() -> EKCalendar? {
        defaults.string(forKey: Keys.calendarID).flatMap { store.calendar(withIdentifier: $0) }
    }

    private func resolveCalendar(title: String) -> EKCalendar? {
        if let calendar = ownCalendar() {
            if calendar.title != title, calendar.allowsContentModifications {
                calendar.title = title
                try? store.saveCalendar(calendar, commit: true)
            }
            return calendar
        }

        if defaults.string(forKey: Keys.calendarID) != nil {
            forgetCalendar()
            disable(removingCalendar: false)
            setRemovedExternally(true)
            return nil
        }

        guard let calendar = createCalendar(title: title) else {
            phase = .failed("Не удалось создать календарь")
            return nil
        }
        defaults.set(calendar.calendarIdentifier, forKey: Keys.calendarID)
        defaults.removeObject(forKey: Keys.groupID)
        return calendar
    }

    private func createCalendar(title: String) -> EKCalendar? {
        let iCloud = store.sources.filter { $0.sourceType == .calDAV && $0.title.localizedCaseInsensitiveContains("icloud") }
        let fallback = [store.defaultCalendarForNewEvents?.source].compactMap { $0 }
        let local = store.sources.filter { $0.sourceType == .local }

        var tried = Set<String>()
        for source in iCloud + fallback + local where tried.insert(source.sourceIdentifier).inserted {
            let calendar = EKCalendar(for: .event, eventStore: store)
            calendar.title = title
            calendar.cgColor = Self.calendarColor.cgColor
            calendar.source = source
            do {
                try store.saveCalendar(calendar, commit: true)
                return calendar
            } catch {
                print("[CalendarSync] Источник «\(source.title)» не принял календарь: \(error)")
            }
        }
        return nil
    }

    private func forgetCalendar() {
        defaults.removeObject(forKey: Keys.calendarID)
        defaults.removeObject(forKey: Keys.groupID)
        calendarInfo = nil
    }

    private func refreshCalendarInfo() {
        guard let calendar = ownCalendar() else {
            calendarInfo = nil
            return
        }
        let source = calendar.source
        let sourceTitle = source?.sourceType == .local ? "На iPhone" : (source?.title ?? "")
        calendarInfo = CalendarInfo(
            title: calendar.title,
            sourceTitle: sourceTitle,
            color: calendar.cgColor.map(UIColor.init(cgColor:)) ?? Self.calendarColor
        )
    }

    private func setRemovedExternally(_ value: Bool) {
        wasRemovedExternally = value
        defaults.set(value, forKey: Keys.removedExternally)
    }

    static func calendarTitle(groupName: String) -> String {
        let name = groupName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Пары" : "Пары \(name)"
    }

    nonisolated static func eventTitle(for lesson: Lesson) -> String {
        let subject = lesson.cleanSubjectName
        let kind: String? = switch lesson.type {
        case .lecture: "лекция"
        case .practice: "практика"
        case .lab: "лабораторная"
        case .credit: "зачёт"
        case .exam: "экзамен"
        case .consultation: "консультация"
        case .unknown: nil
        }
        guard let kind else { return subject }
        return "\(subject) · \(kind)"
    }

    static var calendarColor: UIColor {
        UIColor(named: "AccentColor") ?? .systemIndigo
    }

    static func openCalendarApp() {
        guard let url = URL(string: "calshow:\(Date().timeIntervalSinceReferenceDate)") else { return }
        UIApplication.shared.open(url)
    }
}

private struct EventDraft: Hashable {
    struct Context {
        let groupName: String
        let alarmMinutes: Int?
        let includesNotes: Bool
    }

    let title: String
    let location: String
    let notes: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let alarmOffset: TimeInterval?

    static let link = URL(string: "bonchhub-demo://schedule")

    init(lesson: Lesson, context: Context) {
        title = CalendarSyncService.eventTitle(for: lesson)
        location = lesson.room.trimmingCharacters(in: .whitespacesAndNewlines)
        notes = Self.notes(for: lesson, context: context)
        alarmOffset = context.alarmMinutes.map { -TimeInterval($0 * 60) }

        if let start = lesson.fullStartDate {
            let end = lesson.fullEndDate.flatMap { $0 > start ? $0 : nil } ?? start.addingTimeInterval(90 * 60)
            self.start = start
            self.end = end
            isAllDay = false
        } else {
            start = Calendar.currentRu.startOfDay(for: lesson.date)
            end = start
            isAllDay = true
        }
    }

    init(event: EKEvent) {
        title = event.title ?? ""
        location = event.location ?? ""
        notes = event.notes ?? ""
        isAllDay = event.isAllDay
        alarmOffset = event.alarms?.first?.relativeOffset
        if event.isAllDay {
            start = Calendar.currentRu.startOfDay(for: event.startDate)
            end = start
        } else {
            start = event.startDate
            end = event.endDate
        }
    }

    func makeEvent(in store: EKEventStore, calendar: EKCalendar) -> EKEvent {
        let event = EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = title
        event.location = location.isEmpty ? nil : location
        event.notes = notes
        event.isAllDay = isAllDay
        event.startDate = start
        event.endDate = end
        event.availability = .busy
        event.url = Self.link
        if let alarmOffset {
            event.addAlarm(EKAlarm(relativeOffset: alarmOffset))
        }
        return event
    }

    private static func notes(for lesson: Lesson, context: Context) -> String {
        var header: [String] = []
        let number = lesson.number.trimmingCharacters(in: .whitespacesAndNewlines)
        if !number.isEmpty, number != "0" {
            header.append("\(number)-я пара")
        }
        let time = LessonTime.displayRange(of: lesson.time)
        if !time.isEmpty {
            header.append(time)
        }

        var lines: [String] = []
        if !header.isEmpty {
            lines.append(header.joined(separator: " · "))
        }

        let professors = lesson.professor
            .components(separatedBy: ";")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !professors.isEmpty {
            let label = professors.count > 1 ? "Преподаватели" : "Преподаватель"
            lines.append("\(label): \(professors.joined(separator: ", "))")
        }

        let group = context.groupName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !group.isEmpty {
            lines.append("Группа: \(group)")
        }

        if context.includesNotes,
           let note = UserDefaults.standard.string(forKey: lesson.noteStorageKey)?
               .trimmingCharacters(in: .whitespacesAndNewlines),
           !note.isEmpty {
            lines.append("")
            lines.append("Заметка: \(note)")
        }

        lines.append("")
        lines.append("Календарь ведёт Bonch Hub: перенос и отмена пары появятся здесь сами.")
        return lines.joined(separator: "\n")
    }
}
