import Foundation

nonisolated struct TaskLessonDTO: Codable, Sendable {
    struct OriginDTO: Codable, Sendable {
        let date: String
        let pairNumber: String?
        let timeStart: String?
    }

    let groupId: Int
    let groupName: String?
    let date: String
    let pairNumber: String?
    let subject: String
    let type: String?
    let timeStart: String
    let timeEnd: String?
    let room: String?
    let teacher: String?
    var state: String?
    var movedFrom: OriginDTO?

    init(_ link: TaskLessonLink) {
        groupId = link.groupID
        groupName = link.groupName
        date = TaskDates.dayString(link.day)
        pairNumber = link.pairNumber
        subject = link.subject
        type = link.type
        timeStart = link.timeStart
        timeEnd = link.timeEnd
        room = link.room
        teacher = link.teacher
        state = nil
        movedFrom = nil
    }
}

nonisolated extension TaskLessonDTO {
    func link(dueAt: String?) -> TaskLessonLink? {
        guard let day = TaskDates.day(from: date) else { return nil }
        let startsAt = TaskDates.moment(from: dueAt)
            ?? TaskDates.moscowStart(day: day, time: timeStart)
            ?? day
        return TaskLessonLink(
            groupID: groupId,
            groupName: groupName,
            day: day,
            pairNumber: pairNumber ?? "",
            subject: subject,
            type: type ?? "",
            timeStart: timeStart,
            timeEnd: timeEnd,
            room: room,
            teacher: teacher,
            startsAt: startsAt,
            state: TaskLessonLink.State(rawValue: state ?? "ok") ?? .ok,
            movedFrom: movedFrom.flatMap { origin in
                TaskDates.day(from: origin.date).map {
                    TaskLessonLink.Origin(day: $0, pairNumber: origin.pairNumber ?? "", timeStart: origin.timeStart)
                }
            }
        )
    }
}

nonisolated struct TaskDTO: Decodable, Sendable {
    let id: Int
    let clientId: String
    let title: String?
    let notes: String?
    let dueKind: String?
    let dueDate: String?
    let dueAt: String?
    let lesson: TaskLessonDTO?
    let reminder: String?
    let reminderAt: String?
    let carryOver: Bool?
    let completedAt: String?
    let createdAt: String?
    let version: Int
    let seq: Int
    let deleted: Bool?
    var shared: TaskSharedDTO? = nil

    var isDeleted: Bool { deleted ?? false }

    var item: TaskItem? {
        guard !isDeleted, let title else { return nil }
        let due: TaskDue
        switch dueKind ?? "none" {
        case "date":
            guard let day = TaskDates.day(from: dueDate) else { return nil }
            due = .day(day)
        case "datetime":
            guard let moment = TaskDates.moment(from: dueAt) else { return nil }
            due = .moment(moment)
        case "lesson":
            guard let link = lesson?.link(dueAt: dueAt) else { return nil }
            due = .lesson(link)
        case "none":
            due = .none
        default:
            return nil
        }
        return TaskItem(
            clientID: clientId,
            serverID: id,
            title: title,
            notes: notes,
            due: due,
            reminder: TaskReminder.from(wire: reminder, at: TaskDates.moment(from: reminderAt)),
            completedAt: TaskDates.moment(from: completedAt),
            createdAt: TaskDates.moment(from: createdAt) ?? Date(),
            version: version,
            carryOver: carryOver ?? false,
            shared: shared?.info
        )
    }
}

nonisolated struct TaskSharedDTO: Codable, Sendable {
    let postId: Int
    let groupId: Int
    let authorName: String?
    let authorRole: String?
    let subgroup: Int?
    let attachments: [TaskSharedAttachment]?
    let canEdit: Bool?

    var info: TaskSharedInfo {
        TaskSharedInfo(
            postID: postId, groupID: groupId, authorName: authorName, authorRole: authorRole,
            subgroup: subgroup, attachments: attachments ?? [], canEdit: canEdit ?? false
        )
    }

    init(_ info: TaskSharedInfo) {
        postId = info.postID
        groupId = info.groupID
        authorName = info.authorName
        authorRole = info.authorRole
        subgroup = info.subgroup
        attachments = info.attachments
        canEdit = info.canEdit
    }
}

nonisolated struct TaskSnapshotDTO: Decodable, Sendable {
    let tasks: [TaskDTO]
    let cursor: Int
    let full: Bool
}

nonisolated struct TaskDeletionDTO: Decodable, Sendable {
    let deleted: [TaskDTO]
}

nonisolated struct TaskFieldsBody: Encodable, Sendable {
    var clientId: String?
    var title: String?
    var notes: String??
    var dueKind: String?
    var dueDate: String?
    var dueAt: String?
    var lesson: TaskLessonDTO?
    var reminder: String?
    var reminderAt: String?
    var isCompleted: Bool?
    var carryOver: Bool?

    private enum CodingKeys: String, CodingKey {
        case clientId, title, notes, dueKind, dueDate, dueAt, lesson, reminder, reminderAt, isCompleted, carryOver
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(clientId, forKey: .clientId)
        try container.encodeIfPresent(title, forKey: .title)
        if let notes {
            try container.encode(notes, forKey: .notes)
        }
        try container.encodeIfPresent(dueKind, forKey: .dueKind)
        if dueKind != nil {
            try container.encode(dueDate, forKey: .dueDate)
            try container.encode(dueAt, forKey: .dueAt)
            try container.encode(lesson, forKey: .lesson)
        }
        try container.encodeIfPresent(reminder, forKey: .reminder)
        if reminder != nil {
            try container.encode(reminderAt, forKey: .reminderAt)
        }
        try container.encodeIfPresent(isCompleted, forKey: .isCompleted)
        try container.encodeIfPresent(carryOver, forKey: .carryOver)
    }

    mutating func setDue(_ due: TaskDue) {
        switch due {
        case .none:
            dueKind = "none"
        case let .day(day):
            dueKind = "date"
            dueDate = TaskDates.dayString(day)
        case let .moment(moment):
            dueKind = "datetime"
            dueAt = TaskDates.string(from: moment)
        case let .lesson(link):
            dueKind = "lesson"
            lesson = TaskLessonDTO(link)
        }
    }

    mutating func setReminder(_ value: TaskReminder) {
        reminder = value.wireValue
        reminderAt = value.customMoment.map(TaskDates.string(from:))
    }

    static func full(_ task: TaskItem) -> TaskFieldsBody {
        var body = TaskFieldsBody(clientId: task.clientID, title: task.title, notes: .some(task.notes))
        body.setDue(task.due)
        body.setReminder(task.reminder)
        body.isCompleted = task.isCompleted ? true : nil
        body.carryOver = task.carryOver ? true : nil
        return body
    }
}

