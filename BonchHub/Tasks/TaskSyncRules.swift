import Foundation

nonisolated struct LessonTaskBadge: Equatable, Sendable {
    var open: Int
    var hasOverdue: Bool
    var hasShared: Bool = false
}

nonisolated struct MenuTaskBadge: Equatable, Sendable {
    var dueSoon: Int
    var overdue: Int

    var total: Int { dueSoon + overdue }
}

nonisolated enum TaskField: String, Codable, CaseIterable, Hashable, Sendable {
    case title, notes, due, reminder, completion, carryOver

    static func changed(from old: TaskItem, to new: TaskItem) -> Set<TaskField> {
        var fields = Set<TaskField>()
        if old.title != new.title { fields.insert(.title) }
        if old.notes != new.notes { fields.insert(.notes) }
        if old.due != new.due { fields.insert(.due) }
        if old.reminder != new.reminder { fields.insert(.reminder) }
        if old.isCompleted != new.isCompleted { fields.insert(.completion) }
        if old.carryOver != new.carryOver { fields.insert(.carryOver) }
        return fields
    }

    static let sharedPersonal: Set<TaskField> = [.reminder, .completion]

    static func merge(server: TaskItem, local: TaskItem, keeping: Set<TaskField>) -> TaskItem {
        var merged = server
        if keeping.contains(.title) { merged.title = local.title }
        if keeping.contains(.notes) { merged.notes = local.notes }
        if keeping.contains(.due) { merged.due = local.due }
        if keeping.contains(.reminder) { merged.reminder = local.reminder }
        if keeping.contains(.completion) { merged.completedAt = local.completedAt }
        if keeping.contains(.carryOver) { merged.carryOver = local.carryOver }
        return merged
    }
}

nonisolated enum TaskOutboxOperation: Codable, Equatable, Hashable, Sendable {
    case create(clientID: String)
    case patch(clientID: String, fields: Set<TaskField>)
    case delete(clientID: String)

    var clientID: String {
        switch self {
        case let .create(clientID), let .patch(clientID, _), let .delete(clientID): return clientID
        }
    }

    static func coalesced(_ queue: [TaskOutboxOperation], adding operation: TaskOutboxOperation) -> [TaskOutboxOperation] {
        var queue = queue
        let head = queue.first
        let clientID = operation.clientID
        func isMutable(_ index: Int) -> Bool { !(index == 0 && head != nil) }

        switch operation {
        case .create:
            queue.append(operation)
        case let .patch(_, fields):
            if queue.indices.contains(where: { queue[$0] == .create(clientID: clientID) && isMutable($0) }) {
                return queue
            }
            if let index = queue.indices.last(where: {
                if case .patch(clientID, _) = queue[$0] { return isMutable($0) }
                return false
            }), case let .patch(_, existing) = queue[index] {
                queue[index] = .patch(clientID: clientID, fields: existing.union(fields))
            } else {
                queue.append(operation)
            }
        case .delete:
            let pendingCreate = queue.indices.first { queue[$0] == .create(clientID: clientID) && isMutable($0) }
            queue = queue.enumerated().filter { index, item in
                item.clientID != clientID || !isMutable(index)
            }.map(\.element)
            if pendingCreate == nil {
                queue.append(operation)
            }
        }
        return queue
    }
}
