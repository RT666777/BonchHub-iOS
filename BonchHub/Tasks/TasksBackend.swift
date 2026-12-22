import Foundation

enum TasksError: LocalizedError {
    case signInRequired
    case notFound
    case refused(code: String, message: String)
    case unavailable

    var errorDescription: String? {
        switch self {
        case .signInRequired: return "Войдите в аккаунт, чтобы вести задачи."
        case .notFound: return "Задача не найдена."
        case let .refused(_, message): return message
        case .unavailable: return "Не удалось связаться с сервером."
        }
    }

    var isPermanent: Bool {
        switch self {
        case .notFound, .refused: return true
        case .signInRequired, .unavailable: return false
        }
    }
}

@MainActor
protocol TasksBackend: AnyObject {
    var isLive: Bool { get }
    func snapshot(since cursor: Int?) async throws -> TaskSnapshotDTO
    func create(_ body: TaskFieldsBody) async throws -> TaskDTO
    func update(serverID: Int, _ body: TaskFieldsBody) async throws -> TaskDTO
    func delete(serverID: Int) async throws -> [TaskDTO]
}

@MainActor
enum TasksBackendFactory {
    static func make() -> any TasksBackend {
        if DemoModeStore.isEnabled {
            return TasksDemoBackend.shared
        }
        return TasksRemoteBackend()
    }
}

@MainActor
final class TasksRemoteBackend: TasksBackend {
    private let client = APIClient.shared
    private static let timeout: TimeInterval = 20

    var isLive: Bool { true }

    func snapshot(since cursor: Int?) async throws -> TaskSnapshotDTO {
        let query = cursor.map { [URLQueryItem(name: "since", value: String($0))] }
        return try await request("tasks", method: "GET", body: nil as TaskFieldsBody?, queryItems: query)
    }

    func create(_ body: TaskFieldsBody) async throws -> TaskDTO {
        try await request("tasks", method: "POST", body: body)
    }

    func update(serverID: Int, _ body: TaskFieldsBody) async throws -> TaskDTO {
        try await request("tasks/\(serverID)", method: "PATCH", body: body)
    }

    func delete(serverID: Int) async throws -> [TaskDTO] {
        let response: TaskDeletionDTO = try await request(
            "tasks/\(serverID)", method: "DELETE", body: nil as TaskFieldsBody?
        )
        return response.deleted
    }

    private func request<Response: Decodable>(
        _ endpoint: String,
        method: String,
        body: TaskFieldsBody?,
        queryItems: [URLQueryItem]? = nil
    ) async throws -> Response {
        do {
            return try await client.performRequest(
                endpoint: endpoint,
                method: method,
                body: body,
                queryItems: queryItems,
                timeoutInterval: Self.timeout,
                requiresAuthenticatedSession: true
            )
        } catch {
            throw Self.tasksError(for: error)
        }
    }

    private struct RefusalDTO: Decodable {
        struct Detail: Decodable {
            let code: String
            let message: String
        }

        let detail: Detail
    }

    static func tasksError(for error: Error) -> Error {
        if error.isCancellation { return CancellationError() }
        if error is URLError || error is DecodingError { return TasksError.unavailable }
        guard let apiError = error as? APIClientError else { return error }
        switch apiError {
        case .missingSession, .sessionExpired:
            return TasksError.signInRequired
        case .rateLimited:
            return TasksError.unavailable
        case .unsupported:
            return TasksError.unavailable
        case let .httpStatus(status, body):
            if let data = body?.data(using: .utf8),
               let refusal = try? JSONDecoder().decode(RefusalDTO.self, from: data) {
                if refusal.detail.code == "task_not_found" { return TasksError.notFound }
                return TasksError.refused(code: refusal.detail.code, message: refusal.detail.message)
            }
            switch status {
            case 401: return TasksError.signInRequired
            case 404: return TasksError.notFound
            case 400..<500 where status != 408 && status != 429: return TasksError.refused(code: "http_\(status)", message: "Сервер отклонил изменение.")
            default: return TasksError.unavailable
            }
        }
    }
}

@MainActor
final class TasksDemoBackend: TasksBackend {
    static let shared = TasksDemoBackend()

    private struct Row: Codable {
        var task: TaskItem
        var seq: Int
        var deleted: Bool
    }

    private var rows: [String: Row] = [:]
    private var seq = 0
    private var nextID = 1

    private init() {
        seed()
    }

    private func seed() {
        let calendar = Calendar.currentRu
        let today = calendar.startOfDay(for: Date())
        func day(_ offset: Int) -> TaskDue {
            .day(calendar.date(byAdding: .day, value: offset, to: today) ?? today)
        }
        let samples: [(title: String, notes: String?, due: TaskDue, done: Bool)] = [
            ("Сдать отчёт по практике", "Подпись руководителя уже есть.", day(-1), false),
            ("Забрать справку в деканате", "Работают до 17:00, нужен студенческий.", day(0), false),
            ("Повторить неправильные глаголы", nil, day(1), false),
            ("Диаграмма классов для курсового", "Показать Игорю перед сдачей.", day(4), false),
            ("Выбрать тему диплома", nil, .none, false),
            ("Записаться на консультацию", nil, day(-1), true)
        ]
        for sample in samples {
            seq += 1
            let clientID = "demo-task-\(nextID)"
            let task = TaskItem(
                clientID: clientID,
                serverID: nextID,
                title: sample.title,
                notes: sample.notes,
                due: sample.due,
                reminder: .none,
                completedAt: sample.done ? Date().addingTimeInterval(-7_200) : nil,
                createdAt: Date().addingTimeInterval(-3 * 86_400),
                version: 1
            )
            rows[clientID] = Row(task: task, seq: seq, deleted: false)
            nextID += 1
        }
    }

    var isLive: Bool { false }

    func snapshot(since cursor: Int?) async throws -> TaskSnapshotDTO {
        let selected = rows.values.filter { row in
            if let cursor { return row.seq > cursor }
            return !row.deleted
        }
        return TaskSnapshotDTO(
            tasks: selected.sorted { $0.seq < $1.seq }.map(dto),
            cursor: seq,
            full: cursor == nil
        )
    }

    func create(_ body: TaskFieldsBody) async throws -> TaskDTO {
        guard let clientID = body.clientId else { throw TasksError.refused(code: "client_id", message: "") }
        if let existing = rows[clientID] { return dto(existing) }
        var task = TaskItem(
            clientID: clientID,
            serverID: nextID,
            title: body.title ?? "",
            notes: nil,
            due: .none,
            reminder: .none,
            completedAt: nil,
            createdAt: Date(),
            version: 1
        )
        nextID += 1
        apply(body, to: &task)
        seq += 1
        rows[clientID] = Row(task: task, seq: seq, deleted: false)
        return dto(rows[clientID]!)
    }

    func update(serverID: Int, _ body: TaskFieldsBody) async throws -> TaskDTO {
        guard var row = rows.values.first(where: { $0.task.serverID == serverID }), !row.deleted else {
            throw TasksError.notFound
        }
        if row.task.isShared {
            var personal = TaskFieldsBody()
            personal.reminder = body.reminder
            personal.reminderAt = body.reminderAt
            personal.isCompleted = body.isCompleted
            apply(personal, to: &row.task)
        } else {
            apply(body, to: &row.task)
        }
        row.task.version += 1
        seq += 1
        row.seq = seq
        rows[row.task.clientID] = row
        return dto(row)
    }

    func delete(serverID: Int) async throws -> [TaskDTO] {
        guard var row = rows.values.first(where: { $0.task.serverID == serverID }), !row.deleted else {
            return []
        }
        row.deleted = true
        row.task.version += 1
        seq += 1
        row.seq = seq
        rows[row.task.clientID] = row
        if let postID = row.task.shared?.postID {
            GroupBoardDemoBackend.shared.hideCopy(postID: postID)
        }
        return [dto(row)]
    }

    func upsertSharedCopy(postID: Int, title: String, notes: String?, lesson: TaskLessonLink, shared: TaskSharedInfo) {
        let clientID = "gp-\(postID)"
        var row = rows[clientID] ?? Row(
            task: TaskItem(
                clientID: clientID, serverID: nextID, title: title, notes: notes, due: .lesson(lesson),
                reminder: .none, completedAt: nil, createdAt: Date(), version: 0
            ),
            seq: 0,
            deleted: false
        )
        if rows[clientID] == nil { nextID += 1 }
        if row.deleted {
            row.task.completedAt = nil
            row.task.reminder = .none
        }
        row.deleted = false
        row.task.title = title
        row.task.notes = notes
        row.task.due = .lesson(lesson)
        row.task.carryOver = false
        row.task.shared = shared
        row.task.version += 1
        seq += 1
        row.seq = seq
        rows[clientID] = row
    }

    func removeSharedCopy(postID: Int) {
        guard var row = rows["gp-\(postID)"], !row.deleted else { return }
        row.deleted = true
        row.task.version += 1
        seq += 1
        row.seq = seq
        rows[row.task.clientID] = row
    }

    private func apply(_ body: TaskFieldsBody, to task: inout TaskItem) {
        if let title = body.title { task.title = title }
        if let notes = body.notes { task.notes = notes }
        if let kind = body.dueKind {
            switch kind {
            case "date": task.due = TaskDates.day(from: body.dueDate).map(TaskDue.day) ?? .none
            case "datetime": task.due = TaskDates.moment(from: body.dueAt).map(TaskDue.moment) ?? .none
            case "lesson":
                if let lesson = body.lesson, let day = TaskDates.day(from: lesson.date) {
                    task.due = .lesson(TaskLessonLink(
                        groupID: lesson.groupId, groupName: lesson.groupName, day: day,
                        pairNumber: lesson.pairNumber ?? "", subject: lesson.subject, type: lesson.type ?? "",
                        timeStart: lesson.timeStart, timeEnd: lesson.timeEnd, room: lesson.room,
                        teacher: lesson.teacher,
                        startsAt: TaskDates.moscowStart(day: day, time: lesson.timeStart) ?? day,
                        state: .ok, movedFrom: nil
                    ))
                }
            default: task.due = .none
            }
        }
        if let reminder = body.reminder {
            task.reminder = TaskReminder.from(wire: reminder, at: TaskDates.moment(from: body.reminderAt))
        }
        if let isCompleted = body.isCompleted, isCompleted != task.isCompleted {
            task.completedAt = isCompleted ? Date() : nil
        }
        if let carryOver = body.carryOver { task.carryOver = carryOver }
        if !task.due.isLesson { task.carryOver = false }
    }

    private func dto(_ row: Row) -> TaskDTO {
        let task = row.task
        var lesson: TaskLessonDTO?
        var dueKind = "none"
        var dueDate: String?
        var dueAt: String?
        switch task.due {
        case .none: break
        case let .day(day):
            dueKind = "date"
            dueDate = TaskDates.dayString(day)
        case let .moment(moment):
            dueKind = "datetime"
            dueAt = TaskDates.string(from: moment)
        case let .lesson(link):
            dueKind = "lesson"
            dueAt = TaskDates.string(from: link.startsAt)
            lesson = TaskLessonDTO(link)
            lesson?.state = link.state.rawValue
        }
        return TaskDTO(
            id: task.serverID ?? 0,
            clientId: task.clientID,
            title: row.deleted ? nil : task.title,
            notes: task.notes,
            dueKind: dueKind,
            dueDate: dueDate,
            dueAt: dueAt,
            lesson: lesson,
            reminder: task.reminder.wireValue,
            reminderAt: task.reminder.customMoment.map(TaskDates.string(from:)),
            carryOver: task.carryOver,
            completedAt: task.completedAt.map(TaskDates.string(from:)),
            createdAt: TaskDates.string(from: task.createdAt),
            version: task.version,
            seq: row.seq,
            deleted: row.deleted,
            shared: task.shared.map(TaskSharedDTO.init)
        )
    }
}
