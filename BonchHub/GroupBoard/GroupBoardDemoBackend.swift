import Foundation

@MainActor
final class GroupBoardDemoBackend: GroupBoardBackend {
    static let shared = GroupBoardDemoBackend()

    private struct Row {
        var post: GroupPost
        var deleted: Bool
    }

    private var rows: [Int: Row] = [:]
    private var seq = 0
    private var nextID = 1
    private var subgroup: Int?
    private var assistants: [GroupOverview.Staff] = []
    private var readIDs: Set<Int> = []
    private var hiddenIDs: Set<Int> = []
    private var didSeed = false

    nonisolated private static let me = GroupPerson(userId: "demo", name: "Вы", role: GroupRole.starosta)
    private static let classmates: [GroupMember] = [
        GroupMember(userId: "demo-anna", name: "Анна Смирнова", avatarUrl: nil, role: nil),
        GroupMember(userId: "demo-boris", name: "Борис Кузнецов", avatarUrl: nil, role: nil),
        GroupMember(userId: "demo-vera", name: "Вера Орлова", avatarUrl: nil, role: nil),
    ]

    var isLive: Bool { false }

    private var group: (id: Int, name: String) {
        TaskLessonCatalog.currentGroup ?? (id: 1, name: "ИКПИ-31")
    }

    func overview() async throws -> GroupOverview {
        seedIfNeeded()
        return currentOverview
    }

    private var currentOverview: GroupOverview {
        let starosta = GroupOverview.Staff(userId: "demo", name: "Вы", role: GroupRole.starosta, source: "demo")
        return GroupOverview(
            group: .init(id: group.id, name: group.name),
            role: GroupRole.starosta,
            subgroup: subgroup,
            staff: [starosta] + assistants,
            memberCount: 25,
            canPublish: true,
            canManageAssistants: true,
            maxAssistants: 2
        )
    }

    func setSubgroup(_ value: Int?) async throws -> GroupOverview {
        subgroup = value
        return currentOverview
    }

    func members() async throws -> [GroupMember] {
        Self.classmates.map { member in
            let role = assistants.contains { $0.userId == member.userId } ? GroupRole.assistant : nil
            return GroupMember(userId: member.userId, name: member.name, avatarUrl: nil, role: role)
        }
    }

    func setAssistant(userID: String, isAssistant: Bool) async throws -> GroupOverview {
        if isAssistant {
            guard assistants.count < 2 else {
                throw GroupBoardError.refused(code: "too_many_assistants", message: "Помощников — не больше 2.")
            }
            if let member = Self.classmates.first(where: { $0.userId == userID }),
               !assistants.contains(where: { $0.userId == userID }) {
                assistants.append(.init(userId: member.userId, name: member.name, role: GroupRole.assistant, source: "starosta"))
            }
        } else {
            assistants.removeAll { $0.userId == userID }
        }
        return currentOverview
    }

    func posts(since cursor: Int?, groupID: Int?) async throws -> GroupPostsSnapshotDTO {
        seedIfNeeded()
        let full = cursor == nil || groupID != group.id || (cursor ?? 0) > seq
        let selected = rows.values.filter { row in
            full ? !row.deleted : row.post.seq > (cursor ?? 0)
        }
        return GroupPostsSnapshotDTO(
            groupId: group.id,
            posts: selected.sorted { $0.post.seq < $1.post.seq }.map(dto),
            cursor: seq,
            full: full,
            readIds: Array(readIDs),
            hiddenIds: Array(hiddenIDs)
        )
    }

    func lessonHomework(day: String, pairNumber: String) async throws -> [GroupPostDTO] {
        rows.values.filter { row in
            !row.deleted && row.post.isHomework && row.post.isPublished
                && row.post.lesson.map { TaskDates.dayString($0.day) == day && $0.pairNumber == pairNumber } == true
        }.map(dto)
    }

    func create(_ body: GroupPostBody) async throws -> GroupPostDTO {
        if let existing = rows.values.first(where: { $0.post.clientID == body.clientId && !$0.deleted }) {
            return dto(existing)
        }
        guard let kind = body.kind else { throw GroupBoardError.refused(code: "kind_invalid", message: "") }
        var post = GroupPost(
            id: nextID, clientID: body.clientId ?? UUID().uuidString, groupID: group.id, kind: kind,
            status: .published, title: body.title ?? "", body: nil, subgroup: nil, lesson: nil,
            isImportant: false, expiresAt: nil, author: Self.me, proposedBy: nil, attachments: [],
            isRead: false, isHidden: false, canEdit: true, canDelete: true, isMine: true,
            readCount: 0, audienceCount: 24, createdAt: Date(), version: 0, seq: 0
        )
        nextID += 1
        apply(body, to: &post)
        if kind == .announcement, post.expiresAt == nil {
            post.expiresAt = GroupBoardRules.defaultExpiry(lesson: post.lesson, now: Date())
        }
        if kind == .announcement { readIDs.insert(post.id) }
        save(&post)
        if let source = body.sourceTaskId {
            TasksDemoBackend.shared.adoptSource(serverID: source, postID: post.id)
        }
        return dto(rows[post.id]!)
    }

    func update(postID: Int, _ body: GroupPostBody) async throws -> GroupPostDTO {
        guard var row = rows[postID], !row.deleted else { throw GroupBoardError.notFound }
        apply(body, to: &row.post)
        save(&row.post)
        return dto(rows[postID]!)
    }

    func delete(postID: Int) async throws {
        guard var row = rows[postID], !row.deleted else { throw GroupBoardError.notFound }
        row.deleted = true
        seq += 1
        row.post.seq = seq
        row.post.version += 1
        rows[postID] = row
        TasksDemoBackend.shared.removeSharedCopy(postID: postID)
    }

    func resolve(postID: Int, _ body: GroupPostBody) async throws -> GroupPostDTO {
        guard var row = rows[postID], !row.deleted, row.post.status == .proposed else {
            throw GroupBoardError.refused(code: "already_resolved", message: "Предложение уже рассмотрено.")
        }
        if body.approve == true {
            apply(body, to: &row.post)
            row.post.status = .published
            row.post.author = Self.me
        } else {
            row.post.status = .rejected
        }
        save(&row.post)
        return dto(rows[postID]!)
    }

    func markRead(_ ids: [Int]) async throws {
        readIDs.formUnion(ids)
    }

    func restore(postID: Int) async throws -> GroupPostDTO {
        guard let row = rows[postID], !row.deleted else { throw GroupBoardError.notFound }
        hiddenIDs.remove(postID)
        syncCopy(row.post)
        return dto(row)
    }

    func hideCopy(postID: Int) {
        hiddenIDs.insert(postID)
    }

    func upload(data: Data, fileName: String, mimeType: String,
                progress: @escaping @Sendable (Double) -> Void) async throws -> TaskSharedAttachment {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("GroupBoardDemo", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(UUID().uuidString)-\(fileName)")
        try data.write(to: url)
        progress(1)
        let isPhoto = mimeType.hasPrefix("image/")
        let attachment = TaskSharedAttachment(
            id: 10_000 + nextID, kind: isPhoto ? "photo" : "file", fileName: fileName, size: data.count,
            mimeType: mimeType, url: url.absoluteString, previewUrl: isPhoto ? url.absoluteString : nil,
            width: nil, height: nil, placeholder: nil
        )
        nextID += 1
        uploads[attachment.id] = attachment
        return attachment
    }

    private var uploads: [Int: TaskSharedAttachment] = [:]

    private func apply(_ body: GroupPostBody, to post: inout GroupPost) {
        if let title = body.title { post.title = title }
        if let text = body.body { post.body = text?.isEmpty == true ? nil : text }
        if let value = body.subgroup { post.subgroup = value == 0 ? nil : value }
        if let lesson = body.lesson { post.lesson = lesson?.link(dueAt: nil) }
        if let important = body.isImportant { post.isImportant = important }
        if let expires = body.expiresAt { post.expiresAt = TaskDates.moment(from: expires) }
        if let ids = body.attachmentIds {
            post.attachments = ids.compactMap { id in
                uploads[id] ?? post.attachments.first { $0.id == id }
            }
        }
    }

    private func save(_ post: inout GroupPost) {
        seq += 1
        post.seq = seq
        post.version += 1
        post.isRead = readIDs.contains(post.id)
        rows[post.id] = Row(post: post, deleted: false)
        syncCopy(post)
    }

    private func syncCopy(_ post: GroupPost) {
        guard post.isHomework else { return }
        guard post.isPublished, !hiddenIDs.contains(post.id), let lesson = post.lesson,
              post.subgroup == nil || subgroup == nil || post.subgroup == subgroup else {
            TasksDemoBackend.shared.removeSharedCopy(postID: post.id)
            return
        }
        TasksDemoBackend.shared.upsertSharedCopy(
            postID: post.id, title: post.title, notes: post.body, lesson: lesson,
            shared: TaskSharedInfo(
                postID: post.id, groupID: post.groupID, authorName: post.author?.name,
                authorRole: post.author?.role, subgroup: post.subgroup, attachments: post.attachments,
                canEdit: true
            )
        )
    }

    private func dto(_ row: Row) -> GroupPostDTO {
        let post = row.post
        return GroupPostDTO(
            id: post.id, clientId: post.clientID, groupId: post.groupID, kind: post.kind.rawValue,
            status: post.status.rawValue, title: post.title, body: post.body, subgroup: post.subgroup,
            lesson: post.lesson.map { link in
                var dto = TaskLessonDTO(link)
                dto.state = link.state.rawValue
                return dto
            },
            dueAt: post.lesson.map { TaskDates.string(from: $0.startsAt) },
            isImportant: post.isImportant, expiresAt: post.expiresAt.map(TaskDates.string(from:)),
            author: post.author, proposedBy: post.proposedBy, attachments: post.attachments,
            isRead: readIDs.contains(post.id), isHidden: hiddenIDs.contains(post.id),
            canEdit: post.status == .published || post.status == .proposed, canDelete: true,
            isMine: post.author?.userId == "demo",
            readCount: post.isPublished ? min(post.audienceCount ?? 24, 3 + post.id * 5 % 17) : nil,
            audienceCount: post.isPublished ? 24 : nil,
            createdAt: TaskDates.string(from: post.createdAt), version: post.version, seq: post.seq,
            deleted: row.deleted
        )
    }

    private func seedIfNeeded() {
        guard !didSeed else { return }
        didSeed = true
        let lessons = TaskLessonCatalog.upcoming()
        let now = Date()
        func add(_ kind: GroupPostKind, _ title: String, body: String?, lesson: TaskLessonLink?, important: Bool = false,
                 status: GroupPostStatus = .published, author: GroupPerson? = GroupBoardDemoBackend.me,
                 proposedBy: GroupPerson? = nil, ago: TimeInterval, read: Bool = false) {
            var post = GroupPost(
                id: nextID, clientID: "demo-\(nextID)", groupID: group.id, kind: kind, status: status,
                title: title, body: body, subgroup: nil, lesson: lesson, isImportant: important,
                expiresAt: kind == .announcement ? now.addingTimeInterval(5 * 86_400) : nil,
                author: author, proposedBy: proposedBy, attachments: [], isRead: read, isHidden: false,
                canEdit: true, canDelete: true, isMine: author?.userId == "demo", readCount: nil,
                audienceCount: nil, createdAt: now.addingTimeInterval(-ago), version: 0, seq: 0
            )
            nextID += 1
            if read { readIDs.insert(post.id) }
            save(&post)
        }
        let anna = GroupPerson(userId: "demo-anna", name: "Анна Смирнова", role: nil)
        let helper = GroupPerson(userId: "demo-vera", name: "Вера Орлова", role: GroupRole.assistant)
        add(.announcement, "Завтра пары в 337 не будет",
            body: "Переносят в 520, вход со двора. Возьмите зачётки — преподаватель будет ставить автоматы.",
            lesson: nil, important: true, author: helper, ago: 3 * 3600)
        add(.announcement, "Сбор на субботник в пятницу",
            body: "В 14:00 у главного входа. Кто не может — напишите мне до четверга.",
            lesson: nil, ago: 26 * 3600)
        add(.announcement, "Стипендию перечислят 25-го", body: nil, lesson: nil, ago: 6 * 86_400, read: true)
        if let first = lessons.first {
            add(.homework, "Задачи 4–9 из сборника", body: "Стр. 40, без 7-й. Решение — в тетради.",
                lesson: first, ago: 5 * 3600)
        }
        if lessons.count > 2 {
            add(.homework, "Подготовить отчёт по лабораторной №3", body: nil, lesson: lessons[2], ago: 30 * 3600)
            add(.homework, "Прочитать главу 5 учебника", body: "Будет опрос в начале пары.", lesson: lessons[2],
                status: .proposed, author: nil, proposedBy: anna, ago: 2 * 3600)
        }
    }
}

extension TasksDemoBackend {
    func adoptSource(serverID: Int, postID: Int) {
        Task {
            guard let tombstones = try? await delete(serverID: serverID), !tombstones.isEmpty else { return }
            TasksStore.shared.sync()
        }
    }
}
