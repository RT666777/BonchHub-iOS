import Foundation

@MainActor
enum LKDirectService {
    private static var cabinet: LKDirectCabinet { .shared }

    private static var academicCache: (userID: String, value: LKDirectCabinet.Academic, at: Date)?

    static func academic(_ credentials: LKDirectCredentials.Credentials) async throws -> LKDirectCabinet.Academic {
        if let cached = academicCache, cached.userID == credentials.userID, Date().timeIntervalSince(cached.at) < 10 * 60 {
            return cached.value
        }
        let value = try await cabinet.academic(credentials)
        academicCache = (credentials.userID, value, Date())
        return value
    }

    static func zachetka(_ credentials: LKDirectCredentials.Credentials) async throws -> ZachetkaResponse {
        let rows = try await cabinet.zachetka(credentials)

        struct Key: Hashable, Comparable {
            let course: Int
            let semester: Int
            static func < (lhs: Key, rhs: Key) -> Bool { (lhs.course, lhs.semester) < (rhs.course, rhs.semester) }
        }

        var buckets: [Key: [LKWire.ZachetkaEntry]] = [:]
        var grades: [Key: [Int]] = [:]
        for row in rows {
            let key = Key(course: row.course, semester: row.semester)
            buckets[key, default: []].append(LKWire.ZachetkaEntry(
                name: row.name,
                hours: row.hours,
                control: row.control,
                grade: row.grade,
                grade_value: row.gradeValue,
                teachers: row.teachers.map { LKWire.ZachetkaTeacher(name: $0, teacher_id: nil) },
                date: row.date
            ))
            if let value = row.gradeValue { grades[key, default: []].append(value) }
        }

        let semesters = buckets.keys.sorted(by: >).map { key in
            LKWire.ZachetkaSemester(
                course: key.course,
                semester: key.semester,
                entries: buckets[key] ?? [],
                average_grade: average(grades[key] ?? [])
            )
        }
        let all = semesters.flatMap { semester in semester.entries.compactMap(\.grade_value) }
        let wire = LKWire.Zachetka(
            semesters: semesters,
            average_grade: average(all),
            graded_count: all.count,
            updated_at: LKWire.timestamp(),
            is_cached: false
        )
        return try LKWire.transcode(wire, to: ZachetkaResponse.self)
    }

    private static func average(_ values: [Int]) -> Double? {
        guard !values.isEmpty else { return nil }
        let mean = Double(values.reduce(0, +)) / Double(values.count)
        return (mean * 100).rounded() / 100
    }

    static func studyPlan(_ credentials: LKDirectCredentials.Credentials) async throws -> StudyPlanResponse {
        let rows = try await cabinet.studyPlan(credentials)
        var order: [[Int]] = []
        var buckets: [[Int]: [LKWire.StudyPlanSubject]] = [:]
        for row in rows {
            let key = [row.course, row.semester]
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(LKWire.StudyPlanSubject(
                code: row.code,
                name: row.name,
                hours_total: row.hours_total,
                hours_audit: row.hours_audit,
                exam: row.exam,
                zachet: row.zachet,
                zachet_with_grade: row.zachet_with_grade,
                course_project: row.course_project,
                course_work: row.course_work
            ))
        }
        let semesters = order.sorted { ($0[0], $0[1]) < ($1[0], $1[1]) }.map { key in
            LKWire.StudyPlanSemester(course: key[0], semester: key[1], subjects: buckets[key] ?? [])
        }
        let wire = LKWire.StudyPlan(group_id: nil, updated_at: LKWire.timestamp(), is_cached: false, semesters: semesters)
        return try LKWire.transcode(wire, to: StudyPlanResponse.self)
    }

    static func attestations(_ credentials: LKDirectCredentials.Credentials, semester: String?) async throws -> AttestationResponse {
        var wire = try await cabinet.attestations(credentials, semester: semester)
        wire.updated_at = LKWire.timestamp()
        wire.is_cached = false
        return try LKWire.transcode(wire, to: AttestationResponse.self)
    }

    static func serviceAccess(_ credentials: LKDirectCredentials.Credentials) async throws -> ServiceAccessResponse {
        var wire = try await cabinet.serviceAccess(credentials)
        wire.updated_at = LKWire.timestamp()
        wire.is_cached = false
        return try LKWire.transcode(wire, to: ServiceAccessResponse.self)
    }

    static func messages(_ credentials: LKDirectCredentials.Credentials, box: MessageBox) async throws -> MessagesListResponse {
        let messages = try await cabinet.messages(credentials, box: box.rawValue)
        let wire = LKWire.MessagesList(messages: messages, updated_at: LKWire.timestamp(), is_cached: false)
        return try LKWire.transcode(wire, to: MessagesListResponse.self)
    }

    static func messageDetail(_ credentials: LKDirectCredentials.Credentials, messageID: String) async throws -> MessageDetailResponse {
        let rendered = try await cabinet.messageDetail(credentials, messageID: messageID)
        let wire = LKWire.MessageDetail(annotation: rendered.plain, annotation_markdown: rendered.markdown)
        return try LKWire.transcode(wire, to: MessageDetailResponse.self)
    }

    static func recipients(_ credentials: LKDirectCredentials.Credentials) async throws -> [TeacherMessageRecipient] {
        let wire = LKWire.RecipientsList(recipients: try await cabinet.recipients(credentials))
        return try LKWire.transcode(wire, to: TeacherRecipientsListResponse.self).recipients
    }

    static func sendMessage(
        _ credentials: LKDirectCredentials.Credentials,
        recipientID: String,
        title: String,
        text: String,
        files: [TeacherMessageUploadFile]
    ) async throws -> SendTeacherMessageResponse {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { throw LKDirectError.rejected("Тема сообщения обязательна.") }
        let allowed: Set<String> = ["doc", "docx", "rtf", "jpg", "jpeg", "png", "pdf", "xls", "xlsx", "txt"]
        for file in files {
            let ext = (file.fileName as NSString).pathExtension.lowercased()
            guard allowed.contains(ext) else {
                throw LKDirectError.rejected("Недопустимое расширение файла: \(file.fileName)")
            }
            guard file.data.count <= 5 * 1024 * 1024 else {
                throw LKDirectError.rejected("Файл слишком большой: \(file.fileName). Максимум 5 MB.")
            }
        }
        guard !cleanText.isEmpty || !files.isEmpty else {
            throw LKDirectError.rejected("Нужно передать текст сообщения или хотя бы один файл.")
        }

        let result = try await cabinet.sendMessage(
            credentials,
            recipientID: recipientID,
            title: cleanTitle,
            text: cleanText,
            files: files.map { LKDirectCabinet.OutgoingFile(fileName: $0.fileName, data: $0.data) }
        )
        let wire = LKWire.SendMessageResult(
            success: true,
            message: "Сообщение успешно отправлено.",
            recipient_id: recipientID,
            recipient_name: result.recipientName,
            uploaded_files: result.uploadedFiles
        )
        return try LKWire.transcode(wire, to: SendTeacherMessageResponse.self)
    }

    static func groupFiles(_ credentials: LKDirectCredentials.Credentials, cached: GroupFilesResponse?) async throws -> GroupFilesResponse {
        let fetched = try await cabinet.groupFiles(credentials)
        let readByID = Dictionary((cached?.files ?? []).map { ($0.id, $0.isRead) }, uniquingKeysWith: { first, _ in first })

        var entries = fetched.entries.map { entry -> LKWire.GroupFileEntry in
            var entry = entry
            entry.is_read = readByID[entry.id] ?? false
            return entry
        }

        let fetchedIDs = Set(entries.map(\.id))
        let oldestFetched = fetched.entries.compactMap { Int($0.id) }.min()
        if let cached, let oldestFetched {
            for entry in cached.files where !fetchedIDs.contains(entry.id) {
                guard let id = Int(entry.id), id < oldestFetched else { continue }
                entries.append(LKWire.GroupFileEntry(
                    id: entry.id,
                    sender: entry.sender,
                    date: entry.date,
                    time: entry.time,
                    subject: entry.subject,
                    message: entry.message,
                    message_markdown: entry.messageMarkdown,
                    is_read: entry.isRead,
                    files: entry.files.map { LKWire.FileLink(file_name: $0.fileName, file_url: $0.fileUrl) },
                    source: "pps"
                ))
            }
        }

        let wire = LKWire.GroupFiles(
            group_name: fetched.groupName ?? cached?.groupName,
            files: LKPageParsers.sortGroupFiles(entries),
            updated_at: LKWire.timestamp(),
            is_cached: false
        )
        return try LKWire.transcode(wire, to: GroupFilesResponse.self)
    }

    static func availableAttendance(_ credentials: LKDirectCredentials.Credentials) async throws -> [AvailableLessonResponse] {
        let wire = LKWire.AvailableAttendance(lessons: try await cabinet.availableAttendance(credentials))
        return try LKWire.transcode(wire, to: AvailableAttendanceResponse.self).lessons
    }

    static func markAttendance(_ credentials: LKDirectCredentials.Credentials, raspID: String, weekID: String) async throws -> MarkManualAttendanceResponse {
        let result = try await cabinet.markAttendance(credentials, raspID: raspID, weekID: weekID)
        guard result.success else { throw LKDirectError.rejected(result.message) }
        return try LKWire.transcode(result, to: MarkManualAttendanceResponse.self)
    }

    static func journal(_ credentials: LKDirectCredentials.Credentials) async throws -> JournalResponse {
        let marks = try await cabinet.journal(credentials)
        let wire = LKWire.Journal(status: "success", data: marks, updated_at: LKWire.timestamp(), is_cached: false)
        return try LKWire.transcode(wire, to: JournalResponse.self)
    }
}
