import Foundation

enum MessageBox: String, CaseIterable, Identifiable, Codable, Hashable {
    case inbox = "in"
    case outbox = "out"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .inbox:
            return "Входящие"
        case .outbox:
            return "Отправленные"
        }
    }
}

struct SUTMessageAttachment: Codable, Hashable {
    let fileName: String
    let fileURL: String?

    enum CodingKeys: String, CodingKey {
        case fileName = "file_name"
        case fileURL = "file_url"
    }

    var resolvedURL: URL? { RemoteFileLink.resolve(fileURL) }
}

struct SUTMessage: Identifiable, Codable, Hashable {
    let id: String
    let date: String
    let time: String
    let subject: String
    let sender: String
    let fileName: String?
    let fileLink: String?
    let content: String?
    let files: [SUTMessageAttachment]?

    enum CodingKeys: String, CodingKey {
        case id
        case date
        case time
        case subject
        case sender
        case fileName
        case fileLink
        case content
        case file_name
        case file_link
        case message
        case files
    }

    init(
        id: String,
        date: String,
        time: String,
        subject: String,
        sender: String,
        fileName: String?,
        fileLink: String?,
        content: String?,
        files: [SUTMessageAttachment]? = nil
    ) {
        self.id = id
        self.date = date
        self.time = time
        self.subject = subject
        self.sender = sender
        self.files = files
        self.fileName = files == nil ? fileName?.trimmingCharacters(in: .whitespacesAndNewlines) : files?.first?.fileName
        self.fileLink = files == nil ? fileLink?.trimmingCharacters(in: .whitespacesAndNewlines) : files?.first?.fileURL
        self.content = content
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        self.init(
            id: try container.decode(String.self, forKey: .id),
            date: try container.decode(String.self, forKey: .date),
            time: try container.decode(String.self, forKey: .time),
            subject: try container.decode(String.self, forKey: .subject),
            sender: try container.decode(String.self, forKey: .sender),
            fileName: try container.decodeIfPresent(String.self, forKey: .fileName)
                ?? container.decodeIfPresent(String.self, forKey: .file_name),
            fileLink: try container.decodeIfPresent(String.self, forKey: .fileLink)
                ?? container.decodeIfPresent(String.self, forKey: .file_link),
            content: try container.decodeIfPresent(String.self, forKey: .content)
                ?? container.decodeIfPresent(String.self, forKey: .message),
            files: try container.decodeIfPresent([SUTMessageAttachment].self, forKey: .files)
        )
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(date, forKey: .date)
        try container.encode(time, forKey: .time)
        try container.encode(subject, forKey: .subject)
        try container.encode(sender, forKey: .sender)
        try container.encodeIfPresent(fileName, forKey: .fileName)
        try container.encodeIfPresent(fileLink, forKey: .fileLink)
        try container.encodeIfPresent(content, forKey: .content)
        try container.encodeIfPresent(files, forKey: .files)
    }

    var attachments: [SUTMessageAttachment] {
        if let files { return files }
        let name = fileName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let link = fileLink?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty || !link.isEmpty else { return [] }
        let fallbackName = resolvedFileURL?.lastPathComponent ?? ""
        return [SUTMessageAttachment(
            fileName: name.isEmpty ? (fallbackName.isEmpty ? "Файл" : fallbackName) : name,
            fileURL: link.isEmpty ? nil : link
        )]
    }

    var resolvedFileURL: URL? {
        RemoteFileLink.resolve(fileLink)
    }

    func updatingContent(_ newContent: String?) -> SUTMessage {
        SUTMessage(
            id: id,
            date: date,
            time: time,
            subject: subject,
            sender: sender,
            fileName: fileName,
            fileLink: fileLink,
            content: newContent,
            files: files
        )
    }
}

struct MessagesListResponse: Codable {
    let messages: [SUTMessage]
    var is_cached: Bool? = nil
    var updated_at: String? = nil
}

struct GetMessageDetailRequest: Codable {
    let user_id: String
    let message_id: String
    let box: String
}

struct MessageDetailResponse: Codable {
    let annotation: String
    let annotationMarkdown: String?

    enum CodingKeys: String, CodingKey {
        case annotation
        case annotationMarkdown = "annotation_markdown"
    }
}

nonisolated struct GroupFileAttachment: Codable, Hashable {
    let fileName: String
    let fileUrl: String

    enum CodingKeys: String, CodingKey {
        case fileName = "file_name"
        case fileUrl = "file_url"
    }

    var resolvedURL: URL? {
        RemoteFileLink.resolve(fileUrl)
    }
}

nonisolated struct GroupFileEntry: Codable, Identifiable, Hashable {
    let id: String
    let sender: String
    let date: String
    let time: String
    let subject: String
    let message: String
    var messageMarkdown: String? = nil
    let isRead: Bool
    let files: [GroupFileAttachment]

    enum CodingKeys: String, CodingKey {
        case id, sender, date, time, subject, message
        case messageMarkdown = "message_markdown"
        case isRead = "is_read"
        case files
    }
}

nonisolated struct GroupFilesResponse: Codable, Hashable {
    let groupName: String?
    let files: [GroupFileEntry]
    var isCached: Bool? = nil
    var updatedAt: String? = nil

    enum CodingKeys: String, CodingKey {
        case groupName = "group_name"
        case files
        case isCached = "is_cached"
        case updatedAt = "updated_at"
    }
}

nonisolated struct GroupFilesResult: Hashable {
    let response: GroupFilesResponse
    let isFromCache: Bool
}

struct TeacherMessageRecipient: Codable, Identifiable, Hashable {
    let id: String
    let name: String
}

struct TeacherRecipientsListResponse: Codable {
    let recipients: [TeacherMessageRecipient]
}

struct SendTeacherMessageResponse: Codable {
    let success: Bool
    let message: String
    let recipient_id: String
    let recipient_name: String
    let uploaded_files: [String]
}

extension SendTeacherMessageResponse {
    enum CodingKeys: String, CodingKey {
        case success
        case message
        case recipient_id
        case recipient_name
        case uploaded_files
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        success = try container.decode(Bool.self, forKey: .success)
        message = (try? container.decodeIfPresent(String.self, forKey: .message)) ?? ""
        recipient_id = (try? container.decodeIfPresent(String.self, forKey: .recipient_id)) ?? ""
        recipient_name = (try? container.decodeIfPresent(String.self, forKey: .recipient_name)) ?? ""
        uploaded_files = (try? container.decodeIfPresent([String].self, forKey: .uploaded_files)) ?? []
    }
}

struct TeacherMessageUploadFile: Hashable {
    let fileName: String
    let mimeType: String
    let data: Data
}

class MessageCache {
    static let shared = MessageCache()
    
    private var namespace = DemoModeStore.cacheNamespace
    
    private var groupFilesKey: String { "cachedGroupFiles_\(namespace)" }
    
    private var messagesByBox: [MessageBox: [String: SUTMessage]] = [:]
    private var messageDetailsByBox: [MessageBox: [String: String]] = [:]
    private var messageMarkdownByBox: [MessageBox: [String: String]] = [:]
    private var groupFilesCache: GroupFilesResponse?
    
    private init() {
        loadFromDisk()
    }
    
    private func loadFromDisk() {
        messagesByBox = [:]
        messageDetailsByBox = [:]
        messageMarkdownByBox = [:]

        for box in MessageBox.allCases {
            if let data = UserDefaults.standard.data(forKey: messagesKey(for: box)),
               let cachedMessages = try? JSONDecoder().decode([String: SUTMessage].self, from: data) {
                messagesByBox[box] = cachedMessages
            } else {
                messagesByBox[box] = [:]
            }

            if let cachedDetails = UserDefaults.standard.dictionary(forKey: messageDetailsKey(for: box)) as? [String: String] {
                messageDetailsByBox[box] = cachedDetails
            } else {
                messageDetailsByBox[box] = [:]
            }
            messageMarkdownByBox[box] = UserDefaults.standard.dictionary(forKey: messageMarkdownKey(for: box)) as? [String: String] ?? [:]
        }

        if let data = UserDefaults.standard.data(forKey: groupFilesKey),
           let cachedGroupFiles = try? JSONDecoder().decode(GroupFilesResponse.self, from: data) {
            groupFilesCache = cachedGroupFiles
        }
    }
    
    private func saveToDisk() {
        for box in MessageBox.allCases {
            let messages = messagesByBox[box] ?? [:]
            if let encoded = try? JSONEncoder().encode(messages) {
                UserDefaults.standard.set(encoded, forKey: messagesKey(for: box))
            }

            let details = messageDetailsByBox[box] ?? [:]
            UserDefaults.standard.set(details, forKey: messageDetailsKey(for: box))
            UserDefaults.standard.set(messageMarkdownByBox[box] ?? [:], forKey: messageMarkdownKey(for: box))
        }
        
        if let encodedGroupFiles = try? JSONEncoder().encode(groupFilesCache) {
            UserDefaults.standard.set(encodedGroupFiles, forKey: groupFilesKey)
        }
    }
    
    private func ensureNamespaceLoaded() {
        let currentNamespace = DemoModeStore.cacheNamespace
        guard currentNamespace != namespace else { return }
        namespace = currentNamespace
        loadFromDisk()
    }
    
    private func messagesKey(for box: MessageBox) -> String {
        "cachedMessages_\(box.rawValue)_\(namespace)"
    }

    private func messageDetailsKey(for box: MessageBox) -> String {
        "cachedMessageDetails_\(box.rawValue)_\(namespace)"
    }

    private func messageMarkdownKey(for box: MessageBox) -> String {
        "cachedMessageMarkdown_\(box.rawValue)_\(namespace)"
    }

    func getMessages(for box: MessageBox) -> [SUTMessage] {
        ensureNamespaceLoaded()
        return Array((messagesByBox[box] ?? [:]).values).sorted { $0.id > $1.id }
    }
    
    @discardableResult
    func cacheMessages(_ newMessages: [SUTMessage], for box: MessageBox) -> Bool {
        ensureNamespaceLoaded()
        
        var updated = false
        var messages = messagesByBox[box] ?? [:]
        for message in newMessages {
            let previous = messages[message.id]
            let merged = SUTMessage(
                id: message.id, date: message.date, time: message.time,
                subject: message.subject, sender: message.sender,
                fileName: message.fileName, fileLink: message.fileLink,
                content: message.content ?? previous?.content,
                files: message.files ?? previous?.files
            )
            if previous != merged {
                messages[message.id] = merged
                updated = true
            }
        }

        messagesByBox[box] = messages
        
        if updated {
            saveToDisk()
        }
        return updated
    }
    
    func getMessageDetail(for id: String, box: MessageBox) -> String? {
        ensureNamespaceLoaded()
        return messageDetailsByBox[box]?[id]
    }
    
    func getMessageMarkdown(for id: String, box: MessageBox) -> String? {
        ensureNamespaceLoaded()
        return messageMarkdownByBox[box]?[id]
    }

    func cacheMessageDetail(id: String, content: String, markdown: String, box: MessageBox) {
        ensureNamespaceLoaded()
        messageDetailsByBox[box, default: [:]][id] = content
        messageMarkdownByBox[box, default: [:]][id] = markdown
        saveToDisk()
    }
    
    func getGroupFiles() -> GroupFilesResponse? {
        ensureNamespaceLoaded()
        return groupFilesCache
    }
    
    func cacheGroupFiles(_ response: GroupFilesResponse) {
        ensureNamespaceLoaded()
        groupFilesCache = response
        saveToDisk()
    }
    
    func clear() {
        ensureNamespaceLoaded()
        messagesByBox = [:]
        messageDetailsByBox = [:]
        messageMarkdownByBox = [:]
        groupFilesCache = nil
        for box in MessageBox.allCases {
            UserDefaults.standard.removeObject(forKey: messagesKey(for: box))
            UserDefaults.standard.removeObject(forKey: messageDetailsKey(for: box))
            UserDefaults.standard.removeObject(forKey: messageMarkdownKey(for: box))
        }
        UserDefaults.standard.removeObject(forKey: groupFilesKey)
    }
}

class SUTMessageService {
    private let client = APIClient.shared
    
    func fetchMessages(userId: String? = nil, box: MessageBox = .inbox) async throws -> [SUTMessage] {
        if DemoModeStore.isEnabled {
            let messages = DemoDataFactory.messages(for: box)
            MessageCache.shared.cacheMessages(messages, for: box)
            return MessageCache.shared.getMessages(for: box)
        }
        
        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let requestBody = GetLKMidenRequest(user_id: resolvedUserId)
        
        let endpoint = box == .inbox ? "get_messages" : "get_sent_messages"

        let response: MessagesListResponse = try await LKAccess.shared.perform(
            box == .inbox ? "messages" : "sent_messages",
            server: { try await client.performRequest(endpoint: endpoint, body: requestBody) },
            phone: { try await LKDirectService.messages($0, box: box) },
            isStale: { LKAccess.isStale(isCached: $0.is_cached, updatedAt: $0.updated_at) }
        )
        
        let fetchedMessages = response.messages
        MessageCache.shared.cacheMessages(fetchedMessages, for: box)
        return MessageCache.shared.getMessages(for: box)
    }
    
    func fetchMessageDetail(userId: String? = nil, messageId: String, box: MessageBox = .inbox) async throws -> String {
        if let cachedContent = MessageCache.shared.getMessageDetail(for: messageId, box: box),
           MessageCache.shared.getMessageMarkdown(for: messageId, box: box) != nil {
            return cachedContent
        }

        if DemoModeStore.isEnabled {
            let fullContent = DemoDataFactory.messageDetail(for: messageId)
            MessageCache.shared.cacheMessageDetail(id: messageId, content: fullContent, markdown: "", box: box)
            return fullContent
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let requestBody = GetMessageDetailRequest(user_id: resolvedUserId, message_id: messageId, box: box.rawValue)

        let response: MessageDetailResponse = try await LKAccess.shared.perform(
            "message_detail",
            server: { try await client.performRequest(endpoint: "get_message_detail", body: requestBody) },
            phone: { try await LKDirectService.messageDetail($0, messageID: messageId) }
        )

        let plain = response.annotationMarkdown == nil
            ? stripHTML(from: response.annotation)
            : response.annotation
        let fullContent = plain.trimmingCharacters(in: .whitespacesAndNewlines)

        MessageCache.shared.cacheMessageDetail(
            id: messageId,
            content: fullContent,
            markdown: response.annotationMarkdown ?? "",
            box: box
        )

        return fullContent
    }

    func fetchGroupFiles(userId: String? = nil) async throws -> GroupFilesResult {
        if DemoModeStore.isEnabled {
            MessageCache.shared.cacheGroupFiles(DemoDataFactory.groupFiles)
            return GroupFilesResult(response: DemoDataFactory.groupFiles, isFromCache: false)
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let requestBody = GetLKMidenRequest(user_id: resolvedUserId)

        do {
            let cached = MessageCache.shared.getGroupFiles()
            let response: GroupFilesResponse = try await LKAccess.shared.perform(
                "group_files",
                server: { try await client.performRequest(endpoint: "get_group_files", body: requestBody) },
                phone: { try await LKDirectService.groupFiles($0, cached: cached) },
                isStale: { LKAccess.isStale(isCached: $0.isCached, updatedAt: $0.updatedAt) }
            )
            MessageCache.shared.cacheGroupFiles(response)
            return GroupFilesResult(response: response, isFromCache: false)
        } catch {
            if !error.isCancellation, let cached = MessageCache.shared.getGroupFiles() {
                return GroupFilesResult(response: cached, isFromCache: true)
            }
            throw error
        }
    }

    func fetchTeacherMessageRecipients(userId: String? = nil) async throws -> [TeacherMessageRecipient] {
        if DemoModeStore.isEnabled {
            return [
                TeacherMessageRecipient(id: "demo-teacher-1", name: "Иванов Иван Иванович"),
                TeacherMessageRecipient(id: "demo-teacher-2", name: "Петров Петр Петрович"),
                TeacherMessageRecipient(id: "demo-teacher-3", name: "Соколова Анна Викторовна")
            ]
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let requestBody = GetLKMidenRequest(user_id: resolvedUserId)
        return try await LKAccess.shared.perform(
            "teacher_recipients",
            server: {
                let response: TeacherRecipientsListResponse = try await client.performRequest(
                    endpoint: "get_teacher_message_recipients",
                    body: requestBody
                )
                return response.recipients
            },
            phone: { try await LKDirectService.recipients($0) }
        )
    }

    func sendTeacherMessage(
        userId: String? = nil,
        recipientID: String,
        title: String,
        messageText: String,
        files: [TeacherMessageUploadFile]
    ) async throws -> SendTeacherMessageResponse {
        if DemoModeStore.isEnabled {
            return SendTeacherMessageResponse(
                success: true,
                message: "Сообщение успешно отправлено.",
                recipient_id: recipientID,
                recipient_name: "Демо-преподаватель",
                uploaded_files: files.map(\.fileName)
            )
        }

        let resolvedUserId = try client.resolvedCurrentUserId(fallback: userId)
        let parameters = [
            "user_id": resolvedUserId,
            "recipient_id": recipientID,
            "title": title,
            "message_text": messageText
        ]

        let multipartFiles = files.map {
            MultipartFormFile(
                fieldName: "files",
                fileName: $0.fileName,
                mimeType: $0.mimeType,
                data: $0.data
            )
        }

        return try await LKAccess.shared.perform(
            "send_teacher_message",
            kind: .action,
            server: {
                try await client.performMultipartRequest(
                    endpoint: "send_teacher_message",
                    parameters: parameters,
                    files: multipartFiles
                )
            },
            phone: { credentials in
                try await LKDirectService.sendMessage(
                    credentials,
                    recipientID: recipientID,
                    title: title,
                    text: messageText,
                    files: files
                )
            }
        )
    }
    
    private func stripHTML(from text: String) -> String {
        let decoded = text.replacingOccurrences(of: "&nbsp;", with: " ")
        guard let regex = try? NSRegularExpression(pattern: "<[^>]+>", options: .caseInsensitive) else { return decoded }
        let range = NSRange(location: 0, length: decoded.utf16.count)
        return regex.stringByReplacingMatches(in: decoded, options: [], range: range, withTemplate: "")
    }
}
