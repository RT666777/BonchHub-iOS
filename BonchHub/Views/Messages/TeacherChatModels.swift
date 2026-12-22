import Foundation

struct TeacherChatResolvedCounterparty: Identifiable, Hashable {
    let id: String
    let teacherID: Int?
    let recipientID: String?
    let displayName: String
    let shortDisplayName: String
    let avatarURL: String?
    let normalizedKeys: Set<String>

    func merging(recipient: TeacherMessageRecipient) -> TeacherChatResolvedCounterparty {
        let recipientKeys = TeacherChatCounterpartyKey.candidates(for: recipient.name)
        let resolvedName = Self.preferredDisplayName(
            current: displayName,
            incoming: recipient.name
        )

        return TeacherChatResolvedCounterparty(
            id: id,
            teacherID: teacherID,
            recipientID: recipient.id,
            displayName: resolvedName,
            shortDisplayName: TeacherNameFormatter.shortName(from: resolvedName),
            avatarURL: avatarURL,
            normalizedKeys: normalizedKeys.union(recipientKeys)
        )
    }

    static func makeIndex(
        recipients: [TeacherMessageRecipient],
        teachers: [TeacherProfile]
    ) -> [TeacherChatResolvedCounterparty] {
        var counterparties: [TeacherChatResolvedCounterparty] = teachers.map { teacher in
            let baseName = teacher.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
            let shortName = teacher.shortName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalizedKeys = TeacherChatCounterpartyKey.candidates(for: baseName)
                .union(shortName.map { TeacherChatCounterpartyKey.candidates(for: $0) } ?? [])

            return TeacherChatResolvedCounterparty(
                id: "teacher-\(teacher.id)",
                teacherID: teacher.id,
                recipientID: nil,
                displayName: baseName,
                shortDisplayName: TeacherNameFormatter.shortName(from: baseName),
                avatarURL: teacher.avatarURL,
                normalizedKeys: normalizedKeys
            )
        }

        for recipient in recipients {
            let recipientName = recipient.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !recipientName.isEmpty else { continue }

            if let teacherID = Int(recipient.id),
               let index = counterparties.firstIndex(where: { $0.teacherID == teacherID }) {
                counterparties[index] = counterparties[index].merging(recipient: recipient)
                continue
            }

            if let index = bestCounterpartyIndex(
                for: recipientName,
                keys: TeacherChatCounterpartyKey.candidates(for: recipientName),
                in: counterparties
            ) {
                counterparties[index] = counterparties[index].merging(recipient: recipient)
                continue
            }

            counterparties.append(
                TeacherChatResolvedCounterparty(
                    id: "recipient-\(recipient.id)",
                    teacherID: nil,
                    recipientID: recipient.id,
                    displayName: recipientName,
                    shortDisplayName: TeacherNameFormatter.shortName(from: recipientName),
                    avatarURL: nil,
                    normalizedKeys: TeacherChatCounterpartyKey.candidates(for: recipientName)
                )
            )
        }

        return counterparties
    }

    static func resolve(
        rawName: String,
        counterparties: [TeacherChatResolvedCounterparty]
    ) -> TeacherChatResolvedCounterparty? {
        let trimmedName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return nil }

        let keys = TeacherChatCounterpartyKey.candidates(for: trimmedName)
        guard let index = bestCounterpartyIndex(for: trimmedName, keys: keys, in: counterparties) else {
            return nil
        }
        return counterparties[index]
    }

    private static func bestCounterpartyIndex(
        for rawName: String,
        keys: Set<String>,
        in counterparties: [TeacherChatResolvedCounterparty]
    ) -> Int? {
        let normalizedName = TeacherChatCounterpartyKey.normalize(rawName)
        let scoredCounterparties = counterparties.enumerated().map { item in
            (
                offset: item.offset,
                score: resolutionScore(
                    for: item.element,
                    keys: keys,
                    normalizedName: normalizedName
                )
            )
        }

        guard let bestMatch = scoredCounterparties.max(by: { lhs, rhs in
            lhs.score < rhs.score
        }), bestMatch.score > .min else {
            return nil
        }

        return bestMatch.offset
    }

    private static func resolutionScore(
        for counterparty: TeacherChatResolvedCounterparty,
        keys: Set<String>,
        normalizedName: String
    ) -> Int {
        let overlapCount = counterparty.normalizedKeys.intersection(keys).count
        guard overlapCount > 0 else { return .min }

        var score = overlapCount * 1_000
        if counterparty.normalizedKeys.contains(normalizedName) {
            score += 10_000
        }
        if TeacherChatCounterpartyKey.normalize(counterparty.displayName) == normalizedName {
            score += 20_000
        }
        if counterparty.teacherID != nil {
            score += 100
        }

        score += TeacherChatCounterpartyKey.score(for: counterparty.displayName)
        return score
    }

    private static func preferredDisplayName(current: String, incoming: String) -> String {
        let currentScore = TeacherChatCounterpartyKey.score(for: current)
        let incomingScore = TeacherChatCounterpartyKey.score(for: incoming)

        if incomingScore > currentScore {
            return incoming
        }
        if incomingScore == currentScore && incoming.count > current.count {
            return incoming
        }
        return current
    }
}

struct TeacherChatMessageItem: Identifiable, Hashable {
    let message: SUTMessage
    let box: MessageBox
    let counterparty: TeacherChatResolvedCounterparty
    let counterpartyName: String
    let normalizedCounterpartyKeys: Set<String>
    let sentAt: Date?
    let rawDate: String
    let rawTime: String
    var timelineAlias: String? = nil

    var id: String {
        "\(box.rawValue)-\(message.id)"
    }

    var timelineID: String {
        timelineAlias ?? id
    }

    func aliasingTimeline(to alias: String) -> TeacherChatMessageItem {
        var copy = self
        copy.timelineAlias = alias
        return copy
    }

    var isOutgoing: Bool {
        box == .outbox
    }

    var subjectText: String {
        message.subject.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var bodyText: String {
        let cachedDetail = MessageCache.shared.getMessageDetail(for: message.id, box: box)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !cachedDetail.isEmpty {
            return cachedDetail
        }

        let directContent = message.content?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !directContent.isEmpty {
            return directContent
        }

        return subjectText
    }

    var previewText: String {
        let normalizedBody = bodyText
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if isOutgoing {
            return normalizedBody.isEmpty ? "Вы: \(subjectText)" : "Вы: \(normalizedBody)"
        }

        return normalizedBody.isEmpty ? subjectText : normalizedBody
    }

    var hasAttachment: Bool {
        !message.attachments.isEmpty
    }

    var hasBodyOnlyContent: Bool {
        !bodyText.isEmpty && bodyText != subjectText
    }

    var prefersDetachedIncomingCorners: Bool {
        guard !isOutgoing, !hasAttachment else { return false }

        let normalizedBody = bodyText
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !normalizedBody.isEmpty else { return false }
        return normalizedBody.count <= 24
    }

    var bodyMarkdown: String? {
        guard MessageCache.shared.getMessageDetail(for: message.id, box: box) != nil else { return nil }
        return MessageCache.shared.getMessageMarkdown(for: message.id, box: box)
    }

    var needsRemoteDetail: Bool {
        let cache = MessageCache.shared
        guard cache.getMessageDetail(for: message.id, box: box) != nil else {
            return message.content?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true
        }
        return cache.getMessageMarkdown(for: message.id, box: box) == nil
    }

    var sortableDate: Date {
        sentAt ?? .distantPast
    }

    var bubbleTimestamp: String {
        ChatDateFormatter.bubbleTimestamp(for: sentAt, rawTime: rawTime)
    }

    var threadListTimestamp: String {
        ChatDateFormatter.listTimestamp(for: sentAt, rawDate: rawDate, rawTime: rawTime)
    }

    var dayIdentifier: String {
        ChatDateFormatter.dayIdentifier(for: sentAt, rawDate: rawDate)
    }

    func updatingContent(_ newContent: String?) -> TeacherChatMessageItem {
        TeacherChatMessageItem(
            message: message.updatingContent(newContent),
            box: box,
            counterparty: counterparty,
            counterpartyName: counterpartyName,
            normalizedCounterpartyKeys: normalizedCounterpartyKeys,
            sentAt: sentAt,
            rawDate: rawDate,
            rawTime: rawTime,
            timelineAlias: timelineAlias
        )
    }
}

struct TeacherChatTimelineMessageItem: Identifiable, Hashable {
    let message: TeacherChatMessageItem
    let bubblePosition: ChatBubblePosition

    var id: String {
        message.timelineID
    }
}

enum TeacherChatTimelineItem: Identifiable, Hashable {
    case dateHeader(id: String, title: String)
    case message(TeacherChatTimelineMessageItem)

    var id: String {
        switch self {
        case let .dateHeader(id, _):
            return id
        case let .message(item):
            return item.id
        }
    }
}

struct TeacherChatThread: Identifiable, Hashable {
    let counterparty: TeacherChatResolvedCounterparty
    let messages: [TeacherChatMessageItem]
    var unreadCount = 0

    var id: String {
        counterparty.id
    }

    var counterpartyName: String {
        counterparty.displayName
    }

    var shortCounterpartyName: String {
        counterparty.shortDisplayName
    }

    var avatarURL: String? {
        counterparty.avatarURL
    }

    var latestMessage: TeacherChatMessageItem? {
        messages.last
    }

    var latestActivity: Date {
        latestMessage?.sortableDate ?? .distantPast
    }

    var attachmentCount: Int {
        messages.reduce(into: 0) { count, item in
            count += item.message.attachments.count
        }
    }

    var timelineItems: [TeacherChatTimelineItem] {
        TeacherChatTimelineBuilder.makeTimelineItems(messages: messages)
    }

    func updatingMessageContent(messageID: String, box: MessageBox, content: String?) -> TeacherChatThread {
        TeacherChatThread(
            counterparty: counterparty,
            messages: messages.map { item in
                guard item.message.id == messageID, item.box == box else {
                    return item
                }
                return item.updatingContent(content)
            },
            unreadCount: unreadCount
        )
    }
}

enum TeacherChatThreadBuilder {
    static func makeThreads(
        inboxMessages: [SUTMessage],
        outboxMessages: [SUTMessage],
        recipients: [TeacherMessageRecipient],
        teachers: [TeacherProfile]
    ) -> [TeacherChatThread] {
        let counterparties = TeacherChatResolvedCounterparty.makeIndex(
            recipients: recipients,
            teachers: teachers
        )

        let inboxItems = inboxMessages.compactMap { makeItem(from: $0, box: .inbox, counterparties: counterparties) }
        let outboxItems = outboxMessages.compactMap { makeItem(from: $0, box: .outbox, counterparties: counterparties) }

        let groupedItems = Dictionary(grouping: inboxItems + outboxItems, by: \.counterparty.id)
        let threads = groupedItems.compactMap { _, items -> TeacherChatThread? in
            guard let counterparty = items.first?.counterparty else {
                return nil
            }

            let sortedMessages = items.sorted { lhs, rhs in
                messageSort(lhs: lhs, rhs: rhs)
            }
            return TeacherChatThread(
                counterparty: counterparty,
                messages: sortedMessages
            )
        }

        return threads.sorted { lhs, rhs in
            if lhs.latestActivity != rhs.latestActivity {
                return lhs.latestActivity > rhs.latestActivity
            }
            return lhs.counterpartyName.localizedStandardCompare(rhs.counterpartyName) == .orderedAscending
        }
    }

    private static func makeItem(
        from message: SUTMessage,
        box: MessageBox,
        counterparties: [TeacherChatResolvedCounterparty]
    ) -> TeacherChatMessageItem? {
        let counterpartyName = message.sender.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !counterpartyName.isEmpty else { return nil }

        let normalizedKeys = TeacherChatCounterpartyKey.candidates(for: counterpartyName)
        let resolvedCounterparty = TeacherChatResolvedCounterparty.resolve(
            rawName: counterpartyName,
            counterparties: counterparties
        ) ?? TeacherChatResolvedCounterparty(
            id: "message-\(TeacherChatCounterpartyKey.normalize(counterpartyName))",
            teacherID: nil,
            recipientID: nil,
            displayName: counterpartyName,
            shortDisplayName: TeacherNameFormatter.shortName(from: counterpartyName),
            avatarURL: nil,
            normalizedKeys: normalizedKeys
        )

        return TeacherChatMessageItem(
            message: message,
            box: box,
            counterparty: resolvedCounterparty,
            counterpartyName: counterpartyName,
            normalizedCounterpartyKeys: normalizedKeys,
            sentAt: ChatDateFormatter.parse(date: message.date, time: message.time),
            rawDate: message.date,
            rawTime: message.time
        )
    }

    private static func messageSort(lhs: TeacherChatMessageItem, rhs: TeacherChatMessageItem) -> Bool {
        if lhs.sortableDate != rhs.sortableDate {
            return lhs.sortableDate < rhs.sortableDate
        }

        if lhs.rawDate != rhs.rawDate {
            return lhs.rawDate < rhs.rawDate
        }

        if lhs.rawTime != rhs.rawTime {
            return lhs.rawTime < rhs.rawTime
        }

        return lhs.id < rhs.id
    }
}

private enum TeacherChatTimelineBuilder {
    static func makeTimelineItems(messages: [TeacherChatMessageItem]) -> [TeacherChatTimelineItem] {
        guard !messages.isEmpty else { return [] }

        var items: [TeacherChatTimelineItem] = []
        var startIndex = 0

        while startIndex < messages.count {
            let dayIdentifier = messages[startIndex].dayIdentifier
            let sectionMessages = messages[startIndex...].prefix { $0.dayIdentifier == dayIdentifier }

            if let firstMessage = sectionMessages.first {
                items.append(
                    .dateHeader(
                        id: "date-\(dayIdentifier)",
                        title: ChatDateFormatter.sectionTitle(
                            for: firstMessage.sentAt,
                            rawDate: firstMessage.rawDate
                        )
                    )
                )
            }

            let dayMessages = Array(sectionMessages)
            var runStart = 0
            while runStart < dayMessages.count {
                let isOutgoing = dayMessages[runStart].isOutgoing
                var runEnd = runStart + 1
                while runEnd < dayMessages.count && dayMessages[runEnd].isOutgoing == isOutgoing {
                    runEnd += 1
                }

                let runMessages = Array(dayMessages[runStart..<runEnd])
                let useDetachedIncomingCorners = !isOutgoing
                    && runMessages.count > 1
                    && runMessages.allSatisfy(\.prefersDetachedIncomingCorners)

                for (offset, message) in runMessages.enumerated() {
                    items.append(
                        .message(
                            TeacherChatTimelineMessageItem(
                                message: message,
                                bubblePosition: ChatBubblePosition.position(
                                    offset: offset,
                                    runCount: runMessages.count,
                                    detached: useDetachedIncomingCorners
                                )
                            )
                        )
                    )
                }

                runStart = runEnd
            }

            startIndex += dayMessages.count
        }

        return items
    }
}

enum TeacherNameFormatter {
    static func shortName(from fullName: String) -> String {
        let tokens = fullName
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
            .filter { !$0.isEmpty }

        guard tokens.count >= 2 else {
            return fullName
        }

        let surname = tokens[0]
        let initials = tokens
            .dropFirst()
            .prefix(2)
            .compactMap(\.first)
            .map { "\($0)." }
            .joined()

        guard !initials.isEmpty else {
            return surname
        }

        return "\(surname) \(initials)"
    }
}

enum TeacherChatCounterpartyKey {
    nonisolated static func candidates(for name: String) -> Set<String> {
        let normalized = normalize(name)
        guard !normalized.isEmpty else { return ["unknown"] }

        let tokens = normalized
            .split(separator: " ")
            .map(String.init)
            .filter { !$0.isEmpty }

        guard !tokens.isEmpty else { return [normalized] }

        var result: Set<String> = [normalized]

        let longTokens = tokens.filter { $0.count > 1 }
        for surname in longTokens {
            let initials = tokens
                .filter { $0 != surname }
                .prefix(2)
                .compactMap(\.first)
                .map(String.init)
                .joined()

            result.insert(initials.isEmpty ? surname : "\(surname)|\(initials)")
        }

        if let firstLongToken = longTokens.first {
            let initials = tokens.dropFirst().prefix(2).compactMap(\.first).map(String.init).joined()
            result.insert(initials.isEmpty ? firstLongToken : "\(firstLongToken)|\(initials)")
        }

        if let lastLongToken = longTokens.last {
            let initials = tokens.dropLast().suffix(2).compactMap(\.first).map(String.init).joined()
            result.insert(initials.isEmpty ? lastLongToken : "\(lastLongToken)|\(initials)")
        }

        return result
    }

    static func preferredDisplayName(from items: [TeacherChatMessageItem]) -> String {
        items
            .map(\.counterpartyName)
            .max { lhs, rhs in
                let lhsScore = score(for: lhs)
                let rhsScore = score(for: rhs)
                if lhsScore != rhsScore {
                    return lhsScore < rhsScore
                }
                return lhs.count < rhs.count
            } ?? "Преподаватель"
    }

    nonisolated static func normalize(_ name: String) -> String {
        name
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
            .replacingOccurrences(of: "[^\\p{L}\\p{N}]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated static func score(for name: String) -> Int {
        let tokenCount = name.split(whereSeparator: \.isWhitespace).count
        let letterCount = name.filter(\.isLetter).count
        return tokenCount * 100 + letterCount
    }
}
