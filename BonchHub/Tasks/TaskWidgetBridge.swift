import Foundation
import WidgetKit

nonisolated enum TaskWidgetBridge {
    static let appGroup = "group.org.bonchhub.community"
    static let widgetKind = "TasksWidget"

    struct Entry: Codable, Hashable, Sendable, Identifiable {
        var id: String { clientID }
        let clientID: String
        let title: String
        let dueMoment: Date?
        let isAllDay: Bool
        let lessonLine: String?
        let isCompleted: Bool
    }

    struct Operation: Codable, Hashable, Sendable {
        let clientID: String
        let isCompleted: Bool
    }

    private static var directory: URL? {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
            return nil
        }
        let directory = container.appendingPathComponent("Tasks", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private static var snapshotURL: URL? { directory?.appendingPathComponent("widget-snapshot.json") }
    private static var operationsURL: URL? { directory?.appendingPathComponent("widget-operations.json") }

    static func widgetEntries(from tasks: [TaskItem], now: Date, limit: Int = 12) -> [Entry] {
        let recent = now.addingTimeInterval(-3600)
        return tasks
            .filter { !$0.isCompleted || ($0.completedAt ?? .distantPast) > recent }
            .sorted(by: TaskBuckets.isOrderedBefore)
            .prefix(limit)
            .map { task in
                Entry(
                    clientID: task.clientID,
                    title: task.title,
                    dueMoment: task.dueMoment,
                    isAllDay: task.due.isAllDay,
                    lessonLine: task.lesson.map(TaskDueText.lessonLine),
                    isCompleted: task.isCompleted
                )
            }
    }

    static func writeWidgetSnapshot(_ entries: [Entry]) {
        guard let url = snapshotURL else { return }
        if let existing = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([Entry].self, from: existing),
           decoded == entries {
            return
        }
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: url, options: .atomic)
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
    }

    static func readWidgetSnapshot() -> [Entry] {
        guard let url = snapshotURL, let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    static func record(_ operation: Operation) {
        coordinate { url in
            var operations = read(url)
            operations.removeAll { $0.clientID == operation.clientID }
            operations.append(operation)
            if let data = try? JSONEncoder().encode(operations) {
                try? data.write(to: url, options: .atomic)
            }
        }
        let entries = readWidgetSnapshot().map { entry in
            guard entry.clientID == operation.clientID else { return entry }
            return Entry(
                clientID: entry.clientID, title: entry.title, dueMoment: entry.dueMoment,
                isAllDay: entry.isAllDay, lessonLine: entry.lessonLine, isCompleted: operation.isCompleted
            )
        }
        if let url = snapshotURL, let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func takePendingOperations() -> [Operation] {
        var taken: [Operation] = []
        coordinate { url in
            taken = read(url)
            if !taken.isEmpty {
                try? FileManager.default.removeItem(at: url)
            }
        }
        return taken
    }

    private static func read(_ url: URL) -> [Operation] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Operation].self, from: data)) ?? []
    }

    private static func coordinate(_ body: (URL) -> Void) {
        guard let url = operationsURL else { return }
        var error: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging, error: &error) { coordinated in
            body(coordinated)
        }
    }
}
