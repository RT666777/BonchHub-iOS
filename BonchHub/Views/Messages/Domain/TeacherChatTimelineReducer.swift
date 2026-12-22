import Foundation

enum TeacherChatTimelineReducer {
    struct CacheWrite {
        let messageID: String
        let content: String
        let box: MessageBox
    }

    struct ReconcileResult {
        let pendingByThread: [String: [TeacherChatMessageItem]]
        let cacheWrites: [CacheWrite]
        let confirmedTimelineIDs: [String: String]
    }

    static func makeOptimisticMessage(
        thread: TeacherChatThread,
        text: String,
        attachments: [TeacherMessageUploadFile],
        now: Date = Date()
    ) -> TeacherChatMessageItem? {
        guard thread.counterparty.recipientID != nil else { return nil }

        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty || !attachments.isEmpty else { return nil }

        let title = deriveTitle(from: trimmedText, hasAttachments: !attachments.isEmpty)
        let message = SUTMessage(
            id: "local-\(UUID().uuidString)",
            date: optimisticDateString(now),
            time: optimisticTimeString(now),
            subject: title,
            sender: thread.counterparty.displayName,
            fileName: attachments.first?.fileName,
            fileLink: nil,
            content: trimmedText,
            files: attachments.map { SUTMessageAttachment(fileName: $0.fileName, fileURL: nil) }
        )
        return TeacherChatMessageItem(
            message: message,
            box: .outbox,
            counterparty: thread.counterparty,
            counterpartyName: thread.counterparty.displayName,
            normalizedCounterpartyKeys: thread.counterparty.normalizedKeys,
            sentAt: now,
            rawDate: message.date,
            rawTime: message.time
        )
    }

    static func overlay(
        rawThreads: [TeacherChatThread],
        pendingByThread: [String: [TeacherChatMessageItem]],
        timelineAliases: [String: String] = [:]
    ) -> [TeacherChatThread] {
        guard !pendingByThread.isEmpty || !timelineAliases.isEmpty else {
            return rawThreads
        }

        return rawThreads.map { thread in
            let pending = pendingByThread[thread.id] ?? []
            let messages = timelineAliases.isEmpty ? thread.messages : thread.messages.map { item in
                timelineAliases[item.id].map(item.aliasingTimeline(to:)) ?? item
            }
            guard !pending.isEmpty || messages != thread.messages else { return thread }
            return TeacherChatThread(counterparty: thread.counterparty, messages: messages + pending)
        }
    }

    static func reconcile(
        rawThreads: [TeacherChatThread],
        pendingByThread: [String: [TeacherChatMessageItem]]
    ) -> ReconcileResult {
        guard !pendingByThread.isEmpty else {
            return ReconcileResult(pendingByThread: pendingByThread, cacheWrites: [], confirmedTimelineIDs: [:])
        }

        let freshnessTolerance: TimeInterval = -120
        var updatedPending = pendingByThread
        var cacheWrites: [CacheWrite] = []
        var confirmedTimelineIDs: [String: String] = [:]

        for (threadID, items) in pendingByThread {
            guard let serverThread = rawThreads.first(where: { $0.id == threadID }) else { continue }

            let serverOutbox = serverThread.messages.filter { $0.box == .outbox }
            var consumedServerIDs: Set<String> = []
            var remaining: [TeacherChatMessageItem] = []

            for pending in items {
                func isFreshCandidate(_ server: TeacherChatMessageItem) -> Bool {
                    !consumedServerIDs.contains(server.message.id)
                        && server.sortableDate.timeIntervalSince(pending.sortableDate) >= freshnessTolerance
                }

                let match = serverOutbox.first {
                    isFreshCandidate($0)
                        && normalizedSubject($0.message.subject) == normalizedSubject(pending.message.subject)
                } ?? serverOutbox.first(where: isFreshCandidate)

                if let match {
                    consumedServerIDs.insert(match.message.id)
                    let body = pending.message.content ?? pending.message.subject
                    cacheWrites.append(CacheWrite(messageID: match.message.id, content: body, box: .outbox))
                    confirmedTimelineIDs[match.id] = pending.timelineID
                } else {
                    remaining.append(pending)
                }
            }

            updatedPending[threadID] = remaining.isEmpty ? nil : remaining
        }

        return ReconcileResult(
            pendingByThread: updatedPending,
            cacheWrites: cacheWrites,
            confirmedTimelineIDs: confirmedTimelineIDs
        )
    }

    static func deriveTitle(from trimmedText: String, hasAttachments: Bool) -> String {
        guard !trimmedText.isEmpty else {
            return hasAttachments ? "Вложение" : "Сообщение"
        }

        let firstLineEnd = trimmedText.firstIndex(where: \.isNewline) ?? trimmedText.endIndex
        let firstLine = trimmedText[trimmedText.startIndex..<firstLineEnd]

        let maxTitleLength = 60
        guard firstLine.count > maxTitleLength else {
            let title = String(firstLine).trimmingCharacters(in: .whitespaces)
            return title.isEmpty ? "Сообщение" : title
        }

        let hardCut = firstLine.index(firstLine.startIndex, offsetBy: maxTitleLength)
        var titleEnd = hardCut
        if let lastSpace = firstLine[..<hardCut].lastIndex(of: " "),
           firstLine.distance(from: firstLine.startIndex, to: lastSpace) >= 20 {
            titleEnd = lastSpace
        }

        let title = String(firstLine[..<titleEnd]).trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? "Сообщение" : title
    }

    private static func normalizedSubject(_ subject: String) -> String {
        subject
            .folding(options: .caseInsensitive, locale: .current)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let optimisticDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = .current
        formatter.dateFormat = "dd.MM.yyyy"
        return formatter
    }()

    private static let optimisticTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = .current
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static func optimisticDateString(_ date: Date) -> String {
        optimisticDateFormatter.string(from: date)
    }

    private static func optimisticTimeString(_ date: Date) -> String {
        optimisticTimeFormatter.string(from: date)
    }
}
