import AppIntents
import Foundation

struct TaskEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Задача")
    static let defaultQuery = TaskEntityQuery()

    let id: String
    let title: String
    let subtitle: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(title)",
            subtitle: subtitle.map { "\($0)" },
            image: .init(systemName: "checklist")
        )
    }

    @MainActor
    init(_ task: TaskItem) {
        id = task.clientID
        title = task.title
        subtitle = TaskDueText.text(for: task, in: nil, now: Date(), calendar: .currentRu)?.string
    }
}

struct TaskEntityQuery: EntityStringQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [TaskEntity] {
        identifiers.compactMap { TasksStore.shared.task($0) }.map(TaskEntity.init)
    }

    @MainActor
    func entities(matching string: String) async throws -> [TaskEntity] {
        let query = string.lowercased()
        return TasksStore.shared.tasks.values
            .filter { !$0.isCompleted && $0.title.lowercased().contains(query) }
            .sorted(by: TaskBuckets.isOrderedBefore)
            .map(TaskEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [TaskEntity] {
        TasksStore.shared.tasks.values
            .filter { !$0.isCompleted }
            .sorted(by: TaskBuckets.isOrderedBefore)
            .prefix(10)
            .map(TaskEntity.init)
    }
}

struct CreateTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Новая задача"
    static let description = IntentDescription("Добавляет задачу в список задач.")

    @Parameter(title: "Название", requestValueDialog: "Что нужно сделать?")
    var name: String

    @Parameter(title: "К следующей паре по предмету")
    var subject: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        ensureStoreIsActive()
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            return .result(dialog: "Название задачи пустое.")
        }
        var due: TaskDue = .none
        if let subject, let lesson = TaskLessonCatalog.nextLesson(subject: subject) {
            due = .lesson(lesson)
        }
        TasksStore.shared.create(title: title, due: due)
        if case let .lesson(lesson) = due {
            return .result(dialog: "Добавил задачу к паре «\(lesson.subject)», \(TaskLessonCatalog.shortDescription(lesson)).")
        }
        return .result(dialog: "Добавил задачу «\(title)».")
    }
}

struct CompleteTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Отметить задачу выполненной"

    @Parameter(title: "Задача")
    var task: TaskEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        ensureStoreIsActive()
        TasksStore.shared.setCompleted(task.id, true)
        return .result(dialog: "Готово: «\(task.title)».")
    }
}

struct OpenTasksIntent: AppIntent {
    static let title: LocalizedStringResource = "Открыть задачи"

    @MainActor
    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(URL(string: "bonchhub-demo://menu/tasks")!))
    }
}

@MainActor
private func ensureStoreIsActive() {
    let userID = UserDefaults.standard.string(forKey: "lastUserId") ?? ""
    TasksStore.shared.activate(userID: userID)
}

struct TaskShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CreateTaskIntent(),
            phrases: [
                "Добавь задачу в \(.applicationName)",
                "Новая задача в \(.applicationName)"
            ],
            shortTitle: "Новая задача",
            systemImageName: "plus.circle"
        )
        AppShortcut(
            intent: OpenTasksIntent(),
            phrases: ["Покажи задачи в \(.applicationName)"],
            shortTitle: "Задачи",
            systemImageName: "checklist"
        )
        AppShortcut(
            intent: CompleteTaskIntent(),
            phrases: ["Отметь задачу в \(.applicationName)"],
            shortTitle: "Отметить задачу",
            systemImageName: "checkmark.circle"
        )
    }
}
