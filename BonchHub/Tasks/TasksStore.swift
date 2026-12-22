import Foundation
import Observation
import UIKit
import UserNotifications
import WidgetKit

@MainActor
@Observable
final class TasksStore {
    static let shared = TasksStore()

    private(set) var tasks: [String: TaskItem] = [:]
    private(set) var isSignedIn = false
    private(set) var isLoaded = false
    private(set) var isRefreshing = false
    private(set) var problem: TasksError?
    private(set) var now = Date()
    private(set) var lessonBadges: [TaskLessonKey: LessonTaskBadge] = [:]
    private(set) var menuBadge = MenuTaskBadge(dueSoon: 0, overdue: 0)
    private(set) var focusRequest: String?
    private(set) var newTaskRequest: Date?

    @ObservationIgnored private var backend: any TasksBackend = TasksRemoteBackend()
    @ObservationIgnored private var activeOwner: String?
    @ObservationIgnored private var cursor: Int?
    @ObservationIgnored private var outbox: [TaskOutboxOperation] = []
    @ObservationIgnored private var serverIDs: [String: Int] = [:]
    @ObservationIgnored private var flushTask: Task<Void, Never>?
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var retryAttempt = 0
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var lifecycleObservers: [NSObjectProtocol] = []
    @ObservationIgnored private let socket = UserMessagingWebSocketClient.shared
    @ObservationIgnored private let subscriberID = UUID()
    @ObservationIgnored private var isSubscribed = false

    private init() {}

    func activate(userID: String) {
        let isDemo = DemoModeStore.isEnabled
        let owner = isDemo ? "demo" : userID
        guard !owner.isEmpty else {
            deactivate()
            return
        }
        guard owner != activeOwner else {
            sync()
            return
        }
        deactivate()
        activeOwner = owner
        isSignedIn = true
        backend = TasksBackendFactory.make()
        restore(owner: owner)
        observeLifecycle()
        startTicking()
        if backend.isLive, !isDemo {
            subscribe(userID: userID)
        }
        absorbWidgetOperations()
        sync()
        flush()
    }

    func deactivate() {
        if isSubscribed {
            socket.removeTopicSubscriber(id: subscriberID)
            isSubscribed = false
        }
        for observer in lifecycleObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        lifecycleObservers = []
        [flushTask, retryTask, syncTask, tickTask].forEach { $0?.cancel() }
        flushTask = nil
        retryTask = nil
        syncTask = nil
        tickTask = nil
        if activeOwner != nil {
            persistNow()
            TaskReminderScheduler.shared.removeAll()
        }
        activeOwner = nil
        isSignedIn = false
        cursor = nil
        outbox = []
        serverIDs = [:]
        tasks = [:]
        isLoaded = false
        problem = nil
        lessonBadges = [:]
        menuBadge = MenuTaskBadge(dueSoon: 0, overdue: 0)
    }

    private func observeLifecycle() {
        let center = NotificationCenter.default
        lifecycleObservers.append(center.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                let store = TasksStore.shared
                store.tick()
                store.startTicking()
                store.absorbWidgetOperations()
                store.sync()
                store.flush()
            }
        })
        lifecycleObservers.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                let store = TasksStore.shared
                store.tickTask?.cancel()
                store.tickTask = nil
                store.persistNow()
            }
        })
        lifecycleObservers.append(center.addObserver(
            forName: .NSCalendarDayChanged, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { TasksStore.shared.tick() }
        })
    }

    private func subscribe(userID: String) {
        isSubscribed = true
        socket.registerTopicSubscriber(
            id: subscriberID,
            topics: ["tasks:\(userID)"],
            handler: { [weak self] _, data in
                await self?.applyFrame(data)
            },
            onResubscribed: { [weak self] in
                await self?.sync()
            }
        )
    }

    private func startTicking() {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                let date = Date()
                let next = Calendar.current.nextDate(
                    after: date, matching: DateComponents(second: 0), matchingPolicy: .nextTime
                ) ?? date.addingTimeInterval(60)
                try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSince(date))))
                guard !Task.isCancelled else { return }
                self?.tick()
            }
        }
    }

    private func tick() {
        let minute = Calendar.current.dateInterval(of: .minute, for: Date())?.start ?? Date()
        guard minute != now else { return }
        now = minute
        recomputeDerived()
    }

    func task(_ clientID: String) -> TaskItem? { tasks[clientID] }

    func tasks(for key: TaskLessonKey) -> [TaskItem] {
        tasks.values
            .filter { $0.lesson?.key == key }
            .sorted { lhs, rhs in
                if lhs.isCompleted != rhs.isCompleted { return !lhs.isCompleted }
                return lhs.createdAt < rhs.createdAt
            }
    }

    func task(forPost postID: Int) -> TaskItem? {
        tasks.values.first { $0.shared?.postID == postID }
    }

    func resolve(reference: String) -> String? {
        if tasks[reference] != nil { return reference }
        if let number = Int(reference) {
            return tasks.values.first { $0.serverID == number }?.clientID
        }
        return nil
    }

    func requestFocus(reference: String) {
        focusRequest = reference
    }

    func requestNewTask() {
        newTaskRequest = Date()
    }

    func takeNewTaskRequest() -> Bool {
        defer { newTaskRequest = nil }
        guard let newTaskRequest else { return false }
        return Date().timeIntervalSince(newTaskRequest) < 8
    }

    func takeFocusRequest() -> String? {
        defer { focusRequest = nil }
        guard let focusRequest else { return nil }
        return resolve(reference: focusRequest) ?? focusRequest
    }

    @discardableResult
    func create(
        title: String,
        notes: String? = nil,
        due: TaskDue = .none,
        reminder: TaskReminder = .none,
        carryOver: Bool = false,
        clientID: String = UUID().uuidString
    ) -> TaskItem {
        let task = TaskItem(
            clientID: clientID,
            serverID: nil,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: notes,
            due: due,
            reminder: reminder,
            completedAt: nil,
            createdAt: Date(),
            version: 0,
            carryOver: carryOver && due.isLesson
        )
        tasks[task.clientID] = task
        enqueue(.create(clientID: task.clientID))
        didMutate()
        return task
    }

    func update(_ clientID: String, _ change: (inout TaskItem) -> Void) {
        guard var task = tasks[clientID] else { return }
        let before = task
        change(&task)
        if !task.due.isLesson { task.carryOver = false }
        if before.isShared {
            let reminder = task.reminder
            let completedAt = task.completedAt
            task = before
            task.reminder = reminder
            task.completedAt = completedAt
        }
        let fields = TaskField.changed(from: before, to: task)
        guard !fields.isEmpty else { return }
        tasks[clientID] = task
        enqueue(.patch(clientID: clientID, fields: fields))
        didMutate()
    }

    func setCompleted(_ clientID: String, _ isCompleted: Bool) {
        update(clientID) { task in
            guard task.isCompleted != isCompleted else { return }
            task.completedAt = isCompleted ? Date() : nil
        }
    }

    @discardableResult
    func delete(_ clientID: String) -> TaskItem? {
        guard let task = tasks.removeValue(forKey: clientID) else { return nil }
        enqueue(.delete(clientID: clientID))
        if let postID = task.shared?.postID {
            GroupBoardStore.shared.noteHidden(postID: postID)
        }
        didMutate()
        return task
    }

    func restore(_ task: TaskItem) {
        if let postID = task.shared?.postID {
            Task { try? await GroupBoardStore.shared.restore(postID: postID) }
            return
        }
        let revived = TaskItem(
            clientID: UUID().uuidString,
            serverID: nil,
            title: task.title,
            notes: task.notes,
            due: task.due,
            reminder: task.reminder,
            completedAt: task.completedAt,
            createdAt: task.createdAt,
            version: 0,
            carryOver: task.carryOver
        )
        tasks[revived.clientID] = revived
        enqueue(.create(clientID: revived.clientID))
        didMutate()
    }

    func deleteCompleted() -> [TaskItem] {
        let completed = tasks.values.filter(\.isCompleted)
        for task in completed {
            tasks.removeValue(forKey: task.clientID)
            enqueue(.delete(clientID: task.clientID))
            if let postID = task.shared?.postID { GroupBoardStore.shared.noteHidden(postID: postID) }
        }
        if !completed.isEmpty { didMutate() }
        return completed
    }

    private func didMutate() {
        recomputeDerived()
        scheduleSave()
        flush()
    }

    private func enqueue(_ operation: TaskOutboxOperation) {
        outbox = TaskOutboxOperation.coalesced(outbox, adding: operation)
    }

    func flush() {
        guard flushTask == nil, activeOwner != nil, !outbox.isEmpty else { return }
        retryTask?.cancel()
        retryTask = nil
        flushTask = Task { [weak self] in
            await self?.drainOutbox()
            self?.flushTask = nil
        }
    }

    private func drainOutbox() async {
        while let operation = outbox.first, !Task.isCancelled {
            do {
                try await send(operation)
                if outbox.first == operation {
                    outbox.removeFirst()
                } else if let index = outbox.firstIndex(of: operation) {
                    outbox.remove(at: index)
                }
                retryAttempt = 0
                problem = nil
                scheduleSave()
            } catch is CancellationError {
                return
            } catch let error as TasksError where error.isPermanent {
                outbox.removeAll { $0 == operation }
                scheduleSave()
                sync()
            } catch {
                if let error = error as? TasksError, case .signInRequired = error {
                    problem = error
                }
                scheduleRetry()
                return
            }
        }
    }

    private func scheduleRetry() {
        let delays: [Double] = [2, 5, 15, 30, 60]
        let delay = delays[min(retryAttempt, delays.count - 1)]
        retryAttempt += 1
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    private func send(_ operation: TaskOutboxOperation) async throws {
        switch operation {
        case let .create(clientID):
            guard let task = tasks[clientID] else { return }
            let response = try await backend.create(.full(task))
            adopt(response, sentFields: Set(TaskField.allCases), clientID: clientID)
        case let .patch(clientID, fields):
            guard let task = tasks[clientID] else { return }
            guard let serverID = task.serverID ?? serverIDs[clientID] else {
                return
            }
            var body = TaskFieldsBody()
            for field in fields {
                switch field {
                case .title: body.title = task.title
                case .notes: body.notes = .some(task.notes)
                case .due: body.setDue(task.due)
                case .reminder: body.setReminder(task.reminder)
                case .completion: body.isCompleted = task.isCompleted
                case .carryOver: body.carryOver = task.carryOver
                }
            }
            let response = try await backend.update(serverID: serverID, body)
            adopt(response, sentFields: fields, clientID: clientID)
        case let .delete(clientID):
            guard let serverID = serverIDs[clientID] else { return }
            let tombstones = try await backend.delete(serverID: serverID)
            for tombstone in tombstones {
                apply(tombstone)
            }
            serverIDs.removeValue(forKey: clientID)
        }
    }

    private func adopt(_ dto: TaskDTO, sentFields: Set<TaskField>, clientID: String) {
        serverIDs[clientID] = dto.id
        guard let server = dto.item, var local = tasks[clientID] else { return }
        let pending = pendingFields(for: clientID, excludingHead: true)
        local = TaskField.merge(server: server, local: local, keeping: pending)
        if local != tasks[clientID] {
            tasks[clientID] = local
            recomputeDerived()
        }
    }

    private func pendingFields(for clientID: String, excludingHead: Bool = false) -> Set<TaskField> {
        var operations = outbox[...]
        if excludingHead, !operations.isEmpty { operations = operations.dropFirst() }
        var fields = Set<TaskField>()
        for operation in operations where operation.clientID == clientID {
            switch operation {
            case .create: fields.formUnion(TaskField.allCases)
            case let .patch(_, changed): fields.formUnion(changed)
            case .delete: break
            }
        }
        return fields
    }

    func sync() {
        guard activeOwner != nil, syncTask == nil else { return }
        syncTask = Task { [weak self] in
            await self?.performSync()
            self?.syncTask = nil
        }
    }

    func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }
        if let syncTask {
            await syncTask.value
        } else {
            sync()
            await syncTask?.value
        }
        flush()
    }

    private func performSync() async {
        do {
            let snapshot = try await backend.snapshot(since: cursor)
            apply(snapshot)
            problem = nil
        } catch {
            if let error = error as? TasksError, case .signInRequired = error {
                problem = error
            }
        }
    }

    private func apply(_ snapshot: TaskSnapshotDTO) {
        if snapshot.full {
            var next: [String: TaskItem] = [:]
            var ids: [String: Int] = [:]
            for dto in snapshot.tasks {
                ids[dto.clientId] = dto.id
                guard let server = dto.item else { continue }
                let pending = pendingFields(for: dto.clientId)
                if let local = tasks[dto.clientId], !pending.isEmpty {
                    next[dto.clientId] = TaskField.merge(server: server, local: local, keeping: pending)
                } else if !outbox.contains(.delete(clientID: dto.clientId)) {
                    next[dto.clientId] = server
                }
            }
            for (clientID, task) in tasks where next[clientID] == nil && outbox.contains(.create(clientID: clientID)) {
                next[clientID] = task
            }
            for (clientID, id) in serverIDs where ids[clientID] == nil && outbox.contains(.delete(clientID: clientID)) {
                ids[clientID] = id
            }
            serverIDs = ids
            if next != tasks { tasks = next }
        } else {
            for dto in snapshot.tasks {
                apply(dto, recompute: false)
            }
        }
        cursor = snapshot.cursor
        isLoaded = true
        recomputeDerived()
        scheduleSave()
    }

    private func apply(_ dto: TaskDTO, recompute: Bool = true) {
        if dto.isDeleted {
            serverIDs.removeValue(forKey: dto.clientId)
            outbox.removeAll { $0.clientID == dto.clientId && $0 != .delete(clientID: dto.clientId) }
            if tasks.removeValue(forKey: dto.clientId) != nil, recompute {
                recomputeDerived()
                scheduleSave()
            }
            return
        }
        serverIDs[dto.clientId] = dto.id
        guard let server = dto.item else { return }
        if outbox.contains(.delete(clientID: dto.clientId)) { return }
        if let local = tasks[dto.clientId] {
            guard server.version > local.version else { return }
            let merged = TaskField.merge(server: server, local: local, keeping: pendingFields(for: dto.clientId))
            guard merged != local else { return }
            tasks[dto.clientId] = merged
        } else {
            tasks[dto.clientId] = server
        }
        if recompute {
            recomputeDerived()
            scheduleSave()
        }
    }

    private struct Frame: Decodable {
        let type: String
        let task: TaskDTO?
    }

    private func applyFrame(_ data: Data) {
        guard let frame = try? JSONDecoder().decode(Frame.self, from: data),
              frame.type == "task_upserted", let dto = frame.task else { return }
        apply(dto)
    }

    private func recomputeDerived() {
        var badges: [TaskLessonKey: LessonTaskBadge] = [:]
        var dueSoon = 0
        var overdue = 0
        let calendar = Calendar.currentRu
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        for task in tasks.values where !task.isCompleted {
            let isOverdue = TaskBuckets.isOverdue(task, now: now, calendar: calendar)
            if isOverdue {
                overdue += 1
            } else if let moment = task.dueMoment, moment < endOfToday {
                dueSoon += 1
            }
            if let key = task.lesson?.key {
                var badge = badges[key] ?? LessonTaskBadge(open: 0, hasOverdue: false)
                badge.open += 1
                badge.hasOverdue = badge.hasOverdue || isOverdue
                badge.hasShared = badge.hasShared || task.isShared
                badges[key] = badge
            }
        }
        if badges != lessonBadges { lessonBadges = badges }
        let menu = MenuTaskBadge(dueSoon: dueSoon, overdue: overdue)
        if menu != menuBadge { menuBadge = menu }
        TaskReminderScheduler.shared.scheduleUpdate(for: Array(tasks.values))
    }

    nonisolated private struct Persisted: Codable, Sendable {
        var tasks: [TaskItem]
        var cursor: Int?
        var outbox: [TaskOutboxOperation]
        var serverIDs: [String: Int]
    }

    private static func fileURL(owner: String) -> URL? {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: TaskWidgetBridge.appGroup
        ) else { return nil }
        let directory = container.appendingPathComponent("Tasks", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let safe = owner.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" }
        return directory.appendingPathComponent("tasks-\(String(safe)).json")
    }

    private func restore(owner: String) {
        guard let url = Self.fileURL(owner: owner),
              let data = try? Data(contentsOf: url),
              let persisted = try? JSONDecoder().decode(Persisted.self, from: data) else {
            return
        }
        tasks = Dictionary(uniqueKeysWithValues: persisted.tasks.map { ($0.clientID, $0) })
        cursor = persisted.cursor
        outbox = persisted.outbox
        serverIDs = persisted.serverIDs
        isLoaded = true
        recomputeDerived()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.persistNow()
        }
    }

    private func persistNow() {
        guard let owner = activeOwner, let url = Self.fileURL(owner: owner) else { return }
        let persisted = Persisted(
            tasks: Array(tasks.values),
            cursor: cursor,
            outbox: outbox,
            serverIDs: serverIDs
        )
        let widgetTasks = TaskWidgetBridge.widgetEntries(from: Array(tasks.values), now: Date())
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(persisted) {
                try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
            TaskWidgetBridge.writeWidgetSnapshot(widgetTasks)
        }
    }

    func handleRemoteChange() async -> Bool {
        if activeOwner == nil {
            let userID = UserDefaults.standard.string(forKey: "lastUserId") ?? ""
            activate(userID: userID)
        }
        guard activeOwner != nil else { return false }
        let before = tasks
        if let syncTask {
            await syncTask.value
        } else {
            sync()
            await syncTask?.value
        }
        await TaskReminderScheduler.shared.updateNow(for: Array(tasks.values))
        return tasks != before
    }

    func handleNotificationAction(_ identifier: String, content: UNNotificationContent) async {
        if activeOwner == nil {
            let userID = UserDefaults.standard.string(forKey: "lastUserId") ?? ""
            activate(userID: userID)
        }
        switch identifier {
        case TaskReminderScheduler.completeActionIdentifier:
            guard let clientID = content.userInfo[TaskReminderScheduler.clientIDKey] as? String,
                  tasks[clientID] != nil else { return }
            setCompleted(clientID, true)
            persistNow()
            flush()
            if let flushTask {
                _ = await withTaskGroup(of: Void.self) { group in
                    group.addTask { await flushTask.value }
                    group.addTask { try? await Task.sleep(for: .seconds(8)) }
                    await group.next()
                    group.cancelAll()
                }
            }
        case TaskReminderScheduler.snoozeActionIdentifier:
            await TaskReminderScheduler.shared.snooze(content)
        default:
            break
        }
    }

    func absorbWidgetOperations() {
        for operation in TaskWidgetBridge.takePendingOperations() {
            guard let clientID = resolve(reference: operation.clientID) else { continue }
            setCompleted(clientID, operation.isCompleted)
        }
    }
}
