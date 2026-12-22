import Foundation
import UserNotifications

@MainActor
final class LessonReminderScheduler {
    static let shared = LessonReminderScheduler()

    private static let identifierPrefix = "lesson-"
    private static let limit = 14

    private let center = UNUserNotificationCenter.current()
    private var pendingUpdate: Task<Void, Never>?
    private var lastScheduled: [String: Request] = [:]

    private struct Request: Equatable {
        let fireDate: Date
        let title: String
        let body: String
    }

    private init() {}

    static var isEnabled: Bool {
        let defaults = UserDefaults.standard
        let master = defaults.object(forKey: "isNotificationsOn") as? Bool ?? true
        let classStart = defaults.object(forKey: "isClassStartNotificationsOn") as? Bool ?? true
        return master && classStart
    }

    func scheduleUpdate() {
        pendingUpdate?.cancel()
        pendingUpdate = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            await self?.apply()
        }
    }

    private func apply() async {
        let pending = await center.pendingNotificationRequests()
        let ours = pending.map(\.identifier).filter { $0.hasPrefix(Self.identifierPrefix) }

        let settings = await center.notificationSettings()
        let authorized = [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus)
        guard authorized, Self.isEnabled else {
            if !ours.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: ours)
            }
            lastScheduled = [:]
            return
        }

        let desired = desiredRequests(
            leadMinutes: NotificationPreferencesStore.shared.pairBeforeMinutes,
            now: Date()
        )

        let obsolete = ours.filter { desired[$0] == nil }
        if !obsolete.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: obsolete)
        }

        let calendar = Calendar.currentRu
        for (identifier, request) in desired {
            if lastScheduled[identifier] == request, ours.contains(identifier) { continue }
            let content = UNMutableNotificationContent()
            content.title = request.title
            content.body = request.body
            content.sound = .default
            content.threadIdentifier = "lessons"
            content.userInfo = [
                "type": PushNotificationLink.Kind.lessonReminder.rawValue,
                "link": "bonchhub-demo://schedule"
            ]
            content.interruptionLevel = .timeSensitive
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: request.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        }
        lastScheduled = desired
    }

    private func desiredRequests(leadMinutes: Int, now: Date) -> [String: Request] {
        let manager = SharedScheduleManager()
        let calendar = Calendar.currentRu
        let weeks = [now, calendar.date(byAdding: .day, value: 7, to: now)].compactMap { $0 }
        let hidden = HiddenLessonsStore.shared
        let lessons = weeks.flatMap { manager.loadSchedule(for: $0) ?? [] }
            .filter { !hidden.isHidden($0) }

        let byStart = Dictionary(grouping: lessons.compactMap { lesson in
            lesson.fullStartDate.map { (start: $0, lesson: lesson) }
        }, by: \.start)

        let lead = TimeInterval(leadMinutes * 60)
        let upcoming = byStart
            .map { (start: $0.key, lessons: $0.value.map(\.lesson)) }
            .filter { $0.start.addingTimeInterval(-lead) > now }
            .sorted { $0.start < $1.start }
            .prefix(Self.limit)

        var result: [String: Request] = [:]
        for slot in upcoming {
            let identifier = Self.identifierPrefix + String(Int(slot.start.timeIntervalSince1970))
            result[identifier] = Request(
                fireDate: slot.start.addingTimeInterval(-lead),
                title: Self.title(for: slot.lessons, leadMinutes: leadMinutes),
                body: Self.body(for: slot.lessons, start: slot.start)
            )
        }
        return result
    }

    private static func title(for lessons: [Lesson], leadMinutes: Int) -> String {
        let subjects = unique(lessons.map(\.cleanSubjectName))
        return "Через \(leadMinutes) мин — \(subjects.joined(separator: " / "))"
    }

    private static func body(for lessons: [Lesson], start: Date) -> String {
        let time = lessons.first.map { LessonTime.displayRange(of: $0.time) } ?? ""
        let types = unique(lessons.map(\.type).filter { $0 != .unknown }.map(\.rawValue))
        let rooms = unique(lessons.map(\.room))
        return ([time] + [types.joined(separator: ", "), rooms.joined(separator: ", ")])
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
