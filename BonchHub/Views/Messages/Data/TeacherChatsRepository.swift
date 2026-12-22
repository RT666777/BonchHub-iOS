import Foundation

struct TeacherChatsSnapshot {
    let threads: [TeacherChatThread]
    let recipients: [TeacherMessageRecipient]
    var needsAttachmentRefresh = false
}

struct TeacherChatsRepository {
    private let messageService = SUTMessageService()
    private let teacherDirectoryService = TeacherDirectoryService.shared

    func cachedSnapshot(userId: String) async -> TeacherChatsSnapshot? {
        guard let snapshot = await TeacherChatsCache.load(for: userId) else {
            return nil
        }

        let threads = TeacherChatThreadBuilder.makeThreads(
            inboxMessages: snapshot.inboxMessages,
            outboxMessages: snapshot.outboxMessages,
            recipients: snapshot.recipients,
            teachers: loadCachedTeachers()
        )
        guard !threads.isEmpty || !snapshot.recipients.isEmpty else { return nil }
        return TeacherChatsSnapshot(
            threads: threads,
            recipients: snapshot.recipients,
            needsAttachmentRefresh: snapshot.needsAttachmentRefresh
        )
    }

    func loadSnapshot(userId: String, forceRefresh: Bool) async throws -> TeacherChatsSnapshot {
        async let inboxMessages = messageService.fetchMessages(userId: userId, box: .inbox)
        async let outboxMessages = messageService.fetchMessages(userId: userId, box: .outbox)
        async let recipients = loadRecipients(userId: userId)
        async let teachers = loadTeachers(forceRefresh: forceRefresh)

        let fetchedInboxMessages = try await inboxMessages
        let fetchedOutboxMessages = try await outboxMessages
        let fetchedRecipients = await recipients
        let fetchedTeachers = await teachers

        let threads = TeacherChatThreadBuilder.makeThreads(
            inboxMessages: fetchedInboxMessages,
            outboxMessages: fetchedOutboxMessages,
            recipients: fetchedRecipients,
            teachers: fetchedTeachers
        )

        TeacherChatsCache.saveInBackground(
            .init(
                inboxMessages: fetchedInboxMessages,
                outboxMessages: fetchedOutboxMessages,
                recipients: fetchedRecipients
            ),
            for: userId
        )

        return TeacherChatsSnapshot(threads: threads, recipients: fetchedRecipients)
    }

    func refreshMessages(userId: String) async throws -> TeacherChatsSnapshot {
        async let inboxMessages = messageService.fetchMessages(userId: userId, box: .inbox)
        async let outboxMessages = messageService.fetchMessages(userId: userId, box: .outbox)

        let cachedRecipients = await TeacherChatsCache.load(for: userId)?.recipients ?? []
        let fetchedInboxMessages = try await inboxMessages
        let fetchedOutboxMessages = try await outboxMessages

        let recipients = cachedRecipients.isEmpty
            ? await loadRecipients(userId: userId)
            : cachedRecipients

        let cachedTeachers = loadCachedTeachers()
        let teachers = cachedTeachers.isEmpty
            ? await loadTeachers(forceRefresh: false)
            : cachedTeachers

        let threads = TeacherChatThreadBuilder.makeThreads(
            inboxMessages: fetchedInboxMessages,
            outboxMessages: fetchedOutboxMessages,
            recipients: recipients,
            teachers: teachers
        )

        TeacherChatsCache.saveInBackground(
            .init(
                inboxMessages: fetchedInboxMessages,
                outboxMessages: fetchedOutboxMessages,
                recipients: recipients
            ),
            for: userId
        )

        return TeacherChatsSnapshot(threads: threads, recipients: recipients)
    }

    func fetchDetail(userId: String, messageId: String, box: MessageBox) async throws -> String {
        try await messageService.fetchMessageDetail(userId: userId, messageId: messageId, box: box)
    }

    func send(
        userId: String,
        recipientID: String,
        title: String,
        messageText: String,
        files: [TeacherMessageUploadFile]
    ) async throws -> SendTeacherMessageResponse {
        try await messageService.sendTeacherMessage(
            userId: userId,
            recipientID: recipientID,
            title: title,
            messageText: messageText,
            files: files
        )
    }

    private func loadRecipients(userId: String) async -> [TeacherMessageRecipient] {
        do {
            return try await messageService.fetchTeacherMessageRecipients(userId: userId)
        } catch {
            print("[TeacherChatsRepository] Failed to load recipients: \(error)")
            return []
        }
    }

    private func loadTeachers(forceRefresh: Bool) async -> [TeacherProfile] {
        if DemoModeStore.isEnabled {
            return TeacherReviewsMockStore().sortedTeachers
        }

        let cachedSnapshot = TeacherDirectoryCache.loadTeachers()
        let cachedTeachers = cachedSnapshot?.value ?? []
        let shouldFetch = forceRefresh || cachedTeachers.isEmpty || (cachedSnapshot?.isExpired ?? true)

        guard shouldFetch else {
            return cachedTeachers
        }

        do {
            let freshTeachers = try await teacherDirectoryService.fetchTeachers()
            TeacherDirectoryCache.saveTeachers(freshTeachers)
            return freshTeachers
        } catch {
            print("[TeacherChatsRepository] Failed to load teachers: \(error)")
            return cachedTeachers
        }
    }

    private func loadCachedTeachers() -> [TeacherProfile] {
        if DemoModeStore.isEnabled {
            return TeacherReviewsMockStore().sortedTeachers
        }

        return TeacherDirectoryCache.loadTeachers()?.value ?? []
    }
}
