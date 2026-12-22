import Foundation
import UserNotifications

@MainActor
final class TaskReminderScheduler {
    static let shared = TaskReminderScheduler()

    static let categoryIdentifier = "TASK_REMINDER"
    static let completeActionIdentifier = "TASK_COMPLETE"
    static let snoozeActionIdentifier = "TASK_SNOOZE"
    static let clientIDKey = "taskClientID"
    private static let identifierPrefix = "task-"
    private static let snoozePrefix = "taskSnooze-"
    private static let limit = 48

    private let center = UNUserNotificationCenter.current()
    private var pendingUpdate: Task<Void, Never>?
    private var lastScheduled: [String: Request] = [:]

    private struct Request: Equatable {
        let fireDate: Date
        let title: String
        let body: String
    }

    private init() {}

    static func category() -> UNNotificationCategory {
        UNNotificationCategory(
            identifier: categoryIdentifier,
            actions: [
                UNNotificationAction(
                    identifier: completeActionIdentifier,
                    title: "Выполнено",
                    options: [],
                    icon: UNNotificationActionIcon(systemImageName: "checkmark.circle")
                ),
                UNNotificationAction(
                    identifier: snoozeActionIdentifier,
                    title: "Напомнить через час",
                    options: [],
                    icon: UNNotificationActionIcon(systemImageName: "clock.arrow.circlepath")
                )
            ],
            intentIdentifiers: [],
            options: []
        )
    }

    static func registerCategory() async {
        let center = UNUserNotificationCenter.current()
        var categories = await center.notificationCategories().filter { $0.identifier != categoryIdentifier }
        categories.insert(category())
        center.setNotificationCategories(categories)
    }

    func requestAuthorizationIfNeeded() async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        default:
            return false
        }
    }

    func scheduleUpdate(for tasks: [TaskItem]) {
        pendingUpdate?.cancel()
        pendingUpdate = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            await self?.apply(tasks)
        }
    }

    func updateNow(for tasks: [TaskItem]) async {
        pendingUpdate?.cancel()
        pendingUpdate = nil
        await apply(tasks)
    }

    func removeAll() {
        pendingUpdate?.cancel()
        pendingUpdate = nil
        lastScheduled = [:]
        Task {
            let center = UNUserNotificationCenter.current()
            let pending = await center.pendingNotificationRequests().map(\.identifier).filter(Self.isOurs)
            center.removePendingNotificationRequests(withIdentifiers: pending)
            let delivered = await center.deliveredNotifications().map(\.request.identifier).filter(Self.isOurs)
            center.removeDeliveredNotifications(withIdentifiers: delivered)
        }
    }

    private static func isOurs(_ identifier: String) -> Bool {
        identifier.hasPrefix(identifierPrefix) || identifier.hasPrefix(snoozePrefix)
    }

    private static func clientID(of identifier: String) -> String? {
        for prefix in [identifierPrefix, snoozePrefix] where identifier.hasPrefix(prefix) {
            return String(identifier.dropFirst(prefix.count))
        }
        return nil
    }

    private func apply(_ tasks: [TaskItem]) async {
        let open = Set(tasks.filter { !$0.isCompleted }.map(\.clientID))
        let stale: (String) -> Bool = { identifier in
            Self.clientID(of: identifier).map { !open.contains($0) } ?? false
        }
        let delivered = await center.deliveredNotifications().map(\.request.identifier).filter(stale)
        if !delivered.isEmpty {
            center.removeDeliveredNotifications(withIdentifiers: delivered)
        }
        let snoozed = await center.pendingNotificationRequests().map(\.identifier)
            .filter { $0.hasPrefix(Self.snoozePrefix) && stale($0) }
        if !snoozed.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: snoozed)
        }

        let settings = await center.notificationSettings()
        guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else { return }

        let now = Date()
        let calendar = Calendar.currentRu
        let wanted: [(TaskItem, Date)] = tasks
            .filter { !$0.isCompleted }
            .compactMap { task in task.reminder.fireDate(for: task.due, calendar: calendar).map { (task, $0) } }
            .filter { $0.1 > now }
            .sorted { $0.1 < $1.1 }
            .prefix(Self.limit)
            .map { $0 }

        var desired: [String: (TaskItem, Request)] = [:]
        for (task, fireDate) in wanted {
            let body = [
                task.lesson.map(TaskDueText.lessonLine),
                TaskDueText.text(for: task, in: nil, now: fireDate, calendar: calendar)?.string
            ].compactMap { $0 }.joined(separator: " · ")
            desired[Self.identifierPrefix + task.clientID] = (task, Request(fireDate: fireDate, title: task.title, body: body))
        }

        let pending = await center.pendingNotificationRequests()
        let ours = pending.map(\.identifier).filter { $0.hasPrefix(Self.identifierPrefix) }
        let obsolete = ours.filter { desired[$0] == nil }
        if !obsolete.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: obsolete)
        }

        for (identifier, (task, request)) in desired {
            if lastScheduled[identifier] == request, ours.contains(identifier) { continue }
            let content = UNMutableNotificationContent()
            content.title = request.title
            content.body = request.body
            content.sound = .default
            content.categoryIdentifier = Self.categoryIdentifier
            content.threadIdentifier = "tasks"
            content.userInfo = [
                "type": "task_reminder",
                "link": "bonchhub-demo://tasks/\(task.clientID)",
                Self.clientIDKey: task.clientID
            ]
            content.interruptionLevel = .timeSensitive
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: request.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        }
        lastScheduled = desired.mapValues(\.1)
    }

    func snooze(_ content: UNNotificationContent) async {
        guard let clientID = content.userInfo[Self.clientIDKey] as? String else { return }
        let copy = (content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)
        try? await center.add(UNNotificationRequest(
            identifier: Self.snoozePrefix + clientID, content: copy, trigger: trigger
        ))
    }
}
