import Foundation
import UniformTypeIdentifiers

nonisolated enum LKDirectError: LocalizedError, Equatable {
    case noCredentials
    case credentialsRejected
    case sessionExpired
    case offline
    case blocked
    case unreachable
    case badStatus(Int)
    case unexpectedPage(String)
    case rejected(String)

    var errorDescription: String? {
        switch self {
        case .noCredentials:
            return "Пароль от личного кабинета на этом телефоне не сохранён. Его можно ввести в настройках приложения, в разделе «Личный кабинет»."
        case .credentialsRejected:
            return "Личный кабинет не принял сохранённый на телефоне пароль. Обновите его в настройках приложения."
        case .sessionExpired:
            return "Сессия личного кабинета истекла."
        case .offline:
            return "Нет подключения к интернету."
        case .blocked:
            return "Личный кабинет отклонил запрос с телефона — так бывает с включённым VPN."
        case .unreachable:
            return "Личный кабинет не отвечает."
        case let .badStatus(code):
            return "Личный кабинет ответил ошибкой \(code)."
        case let .unexpectedPage(message), let .rejected(message):
            return message
        }
    }

    var needsUserAction: Bool {
        self == .noCredentials || self == .credentialsRejected
    }
}

actor LKDirectCabinet {
    static let shared = LKDirectCabinet()

    private let http = LKDirectHTTP()
    private var signInTask: (fingerprint: String, task: Task<String, Error>)?
    private var midenCache: [String: String] = [:]

    private var scheduleFormKey: (value: String, fetchedAt: Date)?
    private static let scheduleFormKeyLifetime: TimeInterval = 6 * 60 * 60

    private var studyPlanCache: (userID: String, rows: [LKWire.StudyPlanRow], fetchedAt: Date)?

    private var base: String { LKPageParsers.cabinetBase }
    private var loggedInReferer: String { "\(base)/?login=yes" }

    func verify(_ credentials: LKDirectCredentials.Credentials) async throws {
        _ = try await signIn(credentials, force: true)
    }

    func forgetSession(userID: String) {
        midenCache[userID] = nil
    }

    private func currentMiden(_ credentials: LKDirectCredentials.Credentials) async throws -> String {
        if let cached = midenCache[credentials.userID] { return cached }
        if let stored = LKDirectCredentials.session(userID: credentials.userID) {
            midenCache[credentials.userID] = stored
            return stored
        }
        return try await signIn(credentials, force: false)
    }

    private func signIn(_ credentials: LKDirectCredentials.Credentials, force: Bool) async throws -> String {
        if let running = signInTask, running.fingerprint == credentials.fingerprint {
            return try await running.task.value
        }
        if !force, LKDirectCredentials.isRejected(credentials) {
            throw LKDirectError.credentialsRejected
        }

        let http = self.http
        let task = Task { () throws -> String in
            try await Self.performSignIn(credentials, http: http)
        }
        signInTask = (credentials.fingerprint, task)
        defer { signInTask = nil }

        do {
            let miden = try await task.value
            midenCache[credentials.userID] = miden
            LKDirectCredentials.saveSession(miden, userID: credentials.userID)
            return miden
        } catch LKDirectError.credentialsRejected {
            if !force {
                LKDirectCredentials.markRejected(credentials)
                midenCache[credentials.userID] = nil
                LKDirectCredentials.clearSession(userID: credentials.userID)
            }
            throw LKDirectError.credentialsRejected
        }
    }

    private static func performSignIn(
        _ credentials: LKDirectCredentials.Credentials,
        http: LKDirectHTTP
    ) async throws -> String {
        let base = LKPageParsers.cabinetBase
        let start = try await http.send(.get(base))
        guard (200..<400).contains(start.status) else { throw LKDirectHTTP.error(forStatus: start.status) }
        guard let miden = start.miden else {
            throw LKDirectError.unexpectedPage("Личный кабинет не выдал сессию.")
        }

        let auth = try await http.send(.post(
            "\(base)/lib/autentificationok.php",
            form: [("users", credentials.login), ("parole", credentials.password)],
            miden: miden
        ))
        guard (200..<400).contains(auth.status) else { throw LKDirectHTTP.error(forStatus: auth.status) }

        let check = try await http.send(.get("\(base)/?login=yes", miden: miden))
        guard (200..<400).contains(check.status) else { throw LKDirectHTTP.error(forStatus: check.status) }
        if LKPageParsers.looksLikeLoginPage(check.text) {
            throw LKDirectError.credentialsRejected
        }
        return miden
    }

    private func withSession<T>(
        _ credentials: LKDirectCredentials.Credentials,
        _ operation: (String) async throws -> T
    ) async throws -> T {
        let miden = try await currentMiden(credentials)
        do {
            return try await operation(miden)
        } catch LKDirectError.sessionExpired {
            midenCache[credentials.userID] = nil
            LKDirectCredentials.clearSession(userID: credentials.userID)
            let fresh = try await signIn(credentials, force: false)
            return try await operation(fresh)
        }
    }

    private func page(_ request: LKDirectHTTP.Request) async throws -> String {
        let response = try await http.send(request)
        guard (200..<300).contains(response.status) else { throw LKDirectHTTP.error(forStatus: response.status) }
        let text = response.text
        if LKPageParsers.looksLikeLoginPage(text) { throw LKDirectError.sessionExpired }
        return text
    }

    private func formPage(_ path: String, key: String, miden: String) async throws -> String {
        try await page(.post("\(base)/project/cabinet/forms/\(path)", form: [("key", key)], miden: miden, referer: loggedInReferer))
    }

    struct Academic: Sendable {
        let course: Int?
        let semester: Int?
        let subjects: [String]
    }

    func academic(_ credentials: LKDirectCredentials.Credentials) async throws -> Academic {
        try await withSession(credentials) { miden in
            let profile = try await formPage("profil.php", key: "1678", miden: miden)
            let course = LKPageParsers.parseProfileCourse(profile)
            let grafik = try await formPage("uch_grafik.php", key: "230", miden: miden)
            let rows = LKPageParsers.parseUchGrafik(grafik)
            let resolved = LKPageParsers.resolveCourseAndSemester(course: course, rows: rows)
            let resolvedCourse = resolved?.course ?? course
            return Academic(
                course: resolvedCourse,
                semester: resolved?.semester,
                subjects: LKPageParsers.selectSubjects(rows, course: resolvedCourse)
            )
        }
    }

    func studyPlan(_ credentials: LKDirectCredentials.Credentials) async throws -> [LKWire.StudyPlanRow] {
        let rows = try await withSession(credentials) { miden in
            LKPageParsers.parseStudyPlan(try await formPage("uch_grafik.php", key: "805", miden: miden))
        }
        studyPlanCache = (credentials.userID, rows, Date())
        return rows
    }

    func zachetka(_ credentials: LKDirectCredentials.Credentials) async throws -> [LKPageParsers.ZachetkaRow] {
        let entries = try await withSession(credentials) { miden in
            LKPageParsers.parseZachetka(try await formPage("zachetka.php", key: "812", miden: miden))
        }
        var plan: [LKWire.StudyPlanRow] = []
        if let cached = studyPlanCache, cached.userID == credentials.userID,
           Date().timeIntervalSince(cached.fetchedAt) < 24 * 60 * 60 {
            plan = cached.rows
        } else {
            plan = (try? await studyPlan(credentials)) ?? []
        }
        return LKPageParsers.refineControls(entries, plan: plan)
    }

    func attestations(_ credentials: LKDirectCredentials.Credentials, semester: String?) async throws -> LKWire.Attestations {
        try await withSession(credentials) { miden in
            let form = semester.map { [("semestr", $0)] } ?? [("key", "1923")]
            let html = try await page(.post(
                "\(base)/project/cabinet/forms/vedomost_attest_stud.php",
                form: form, miden: miden, referer: loggedInReferer
            ))
            return try LKPageParsers.parseAttestations(html)
        }
    }

    func serviceAccess(_ credentials: LKDirectCredentials.Credentials) async throws -> LKWire.ServiceAccess {
        try await withSession(credentials) { miden in
            try LKPageParsers.parseServiceAccess(try await formPage("wifi.php", key: "691", miden: miden))
        }
    }

    func messages(_ credentials: LKDirectCredentials.Credentials, box: String) async throws -> [LKWire.Message] {
        try await withSession(credentials) { miden in
            let url = "\(base)/project/cabinet/forms/message.php"
            let request: LKDirectHTTP.Request = box == "in"
                ? .post(url, form: [("open", "1"), ("open_id", "0"), ("id", "0"), ("key", "840")], miden: miden)
                : .get("\(url)?type=\(box)", miden: miden, referer: loggedInReferer)
            return LKPageParsers.parseMessages(try await page(request))
        }
    }

    func messageDetail(_ credentials: LKDirectCredentials.Credentials, messageID: String) async throws -> LKMessageRenderer.Rendered {
        try await withSession(credentials) { miden in
            let response = try await http.send(.post(
                "\(base)/project/cabinet/forms/sendto2.php",
                form: [("id", messageID), ("prosmotr", "")],
                miden: miden
            ))
            guard (200..<300).contains(response.status) else { throw LKDirectHTTP.error(forStatus: response.status) }
            if LKPageParsers.looksLikeLoginPage(response.text) { throw LKDirectError.sessionExpired }
            guard let object = LKDirectHTTP.jsonObject(response) as? [String: Any] else {
                throw LKDirectError.unexpectedPage("Личный кабинет прислал письмо в непонятном виде.")
            }
            return LKMessageRenderer.render(html: object["annotation"] as? String ?? "")
        }
    }

    func recipients(_ credentials: LKDirectCredentials.Credentials) async throws -> [LKWire.Recipient] {
        try await withSession(credentials) { miden in
            try LKPageParsers.parseRecipients(try await page(.get(
                "\(base)/project/cabinet/forms/message_create_stud.php",
                miden: miden, referer: loggedInReferer
            )))
        }
    }

    struct OutgoingFile: Sendable {
        let fileName: String
        let data: Data
    }

    func sendMessage(
        _ credentials: LKDirectCredentials.Credentials,
        recipientID: String,
        title: String,
        text: String,
        files: [OutgoingFile]
    ) async throws -> (recipientName: String, uploadedFiles: [String]) {
        try await withSession(credentials) { miden in
            let recipients = try LKPageParsers.parseRecipients(try await page(.get(
                "\(base)/project/cabinet/forms/message_create_stud.php",
                miden: miden, referer: loggedInReferer
            )))
            guard let recipient = recipients.first(where: { $0.id == recipientID }) else {
                throw LKDirectError.rejected("Указанный преподаватель недоступен для отправки в ЛК.")
            }

            var idinfo = "0"
            var uploaded: [String] = []
            for file in files {
                let html = try await page(.multipart(
                    "\(base)/project/cabinet/forms/message_create_stud.php",
                    idinfo: idinfo, file: file, miden: miden, referer: loggedInReferer
                ))
                do {
                    let result = try LKPageParsers.parseUploadResponse(html)
                    idinfo = result.idinfo
                    if !result.name.isEmpty { uploaded.append(result.name) }
                } catch let error as LKPageParsers.ParseError {
                    throw LKDirectError.rejected(error.localizedDescription)
                }
            }

            _ = try await page(.post(
                "\(base)/project/cabinet/forms/message.php",
                form: [
                    ("idinfo", idinfo), ("item", "0"), ("title", title),
                    ("mes_otvet", text), ("adresat", recipientID), ("saveotv", "")
                ],
                miden: miden,
                referer: loggedInReferer,
                extraHeaders: ["X-Requested-With": "XMLHttpRequest"]
            ))
            return (recipient.name, uploaded)
        }
    }

    struct GroupFiles: Sendable {
        let groupName: String?
        let entries: [LKWire.GroupFileEntry]
        let unreadOnSite: Set<String>
    }

    func groupFiles(_ credentials: LKDirectCredentials.Credentials) async throws -> GroupFiles {
        try await withSession(credentials) { miden in
            let html = try await formPage("files_group_pr.php", key: "842", miden: miden)
            let pps = LKPageParsers.parseGroupFiles(html)
            var starosta: [LKWire.GroupFileEntry] = []
            if let response = try? await http.send(.get(LKPageParsers.starostaFilesURL, miden: miden)),
               (200..<300).contains(response.status),
               !LKPageParsers.looksLikeLoginPage(response.text),
               let entries = LKPageParsers.parseStarostaEntries(response.text) {
                starosta = entries
            }
            return GroupFiles(
                groupName: pps.groupName,
                entries: LKPageParsers.sortGroupFiles(pps.entries + starosta),
                unreadOnSite: pps.unreadOnSite
            )
        }
    }

    func journal(_ credentials: LKDirectCredentials.Credentials) async throws -> [LKWire.JournalMark] {
        try await withSession(credentials) { miden in
            let html = try await formPage("jurnal_dnevnik.php", key: "6119", miden: miden)
            guard let marks = LKPageParsers.parseJournal(html) else {
                throw LKDirectError.unexpectedPage("Не удалось разобрать дневник из личного кабинета.")
            }
            return marks
        }
    }

    private func scheduleKey(miden: String) async throws -> String? {
        if let cached = scheduleFormKey, Date().timeIntervalSince(cached.fetchedAt) < Self.scheduleFormKeyLifetime {
            return cached.value
        }
        let menu = try await page(.get(loggedInReferer, miden: miden))
        guard let key = LKPageParsers.scheduleFormKey(fromMenu: menu) else { return nil }
        scheduleFormKey = (key, Date())
        return key
    }

    private func schedulePage(miden: String) async throws -> String? {
        guard let key = try await scheduleKey(miden: miden) else { return nil }
        let response = try await http.send(.post(
            "\(base)/project/cabinet/forms/raspisanie.php", form: [("key", key)], miden: miden
        ))
        guard response.status == 200 else {
            scheduleFormKey = nil
            return nil
        }
        if LKPageParsers.looksLikeLoginPage(response.text) { throw LKDirectError.sessionExpired }
        return response.text
    }

    func availableAttendance(_ credentials: LKDirectCredentials.Credentials) async throws -> [LKWire.AvailableLesson] {
        try await withSession(credentials) { miden in
            guard let html = try await schedulePage(miden: miden) else {
                throw LKDirectError.unexpectedPage("Не удалось открыть расписание в личном кабинете.")
            }
            return LKPageParsers.parseAttendancePage(html).compactMap { slot in
                guard slot.state == .open, let rasp = slot.raspID, let week = slot.weekID else { return nil }
                return LKWire.AvailableLesson(
                    rasp_id: rasp,
                    week_id: week,
                    subject: slot.subject.isEmpty ? "Неизвестный предмет" : slot.subject,
                    time: slot.time,
                    type: slot.type.isEmpty ? nil : slot.type
                )
            }
        }
    }

    func markAttendance(_ credentials: LKDirectCredentials.Credentials, raspID: String, weekID: String) async throws -> LKWire.ManualMark {
        try await withSession(credentials) { miden in
            let response = try await http.send(.post(
                "\(base)/project/cabinet/forms/raspisanie.php",
                form: [("open", "1"), ("rasp", raspID), ("week", weekID)],
                miden: miden
            ))
            guard response.status == 200 else {
                return LKWire.ManualMark(success: false, message: "Ошибка сервера ЛК: \(response.status)", time: nil)
            }
            if LKPageParsers.looksLikeLoginPage(response.text) { throw LKDirectError.sessionExpired }
            guard let object = LKDirectHTTP.jsonObject(response) as? [String: Any] else {
                return LKWire.ManualMark(success: false, message: "Ошибка парсинга ответа от ЛК (не JSON)", time: nil)
            }
            if object["id"] != nil, let data = object["data"] {
                return LKWire.ManualMark(success: true, message: "Успешно", time: "\(data)")
            }
            return LKWire.ManualMark(success: false, message: "Неизвестный ответ ЛК", time: nil)
        }
    }
}

nonisolated final class LKDirectHTTP: Sendable {
    struct Request: Sendable {
        let url: URL
        let method: String
        let body: Data?
        let headers: [String: String]

        static func get(_ url: String, miden: String? = nil, referer: String? = nil) -> Request {
            Request(url: URL(string: url)!, method: "GET", body: nil, headers: headers(miden: miden, referer: referer))
        }

        static func post(
            _ url: String,
            form: [(String, String)],
            miden: String? = nil,
            referer: String? = nil,
            extraHeaders: [String: String] = [:]
        ) -> Request {
            var headers = headers(miden: miden, referer: referer)
            headers["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8"
            headers.merge(extraHeaders) { _, new in new }
            let body = form.map { "\(encode($0.0))=\(encode($0.1))" }.joined(separator: "&")
            return Request(url: URL(string: url)!, method: "POST", body: Data(body.utf8), headers: headers)
        }

        static func multipart(
            _ url: String,
            idinfo: String,
            file: LKDirectCabinet.OutgoingFile,
            miden: String,
            referer: String
        ) -> Request {
            let boundary = "----LKBoundary\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
            var body = Data()
            for (name, value) in [("id", idinfo), ("item", "0"), ("upload", "1")] {
                body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
            }
            let safeName = file.fileName
                .replacingOccurrences(of: "\\", with: "_")
                .replacingOccurrences(of: "\"", with: "'")
                .replacingOccurrences(of: "\r", with: "")
                .replacingOccurrences(of: "\n", with: "")
            let nameBytes = (safeName.isEmpty ? "file" : safeName).data(using: .windowsCP1251, allowLossyConversion: true) ?? Data("file".utf8)
            let ext = (safeName as NSString).pathExtension
            let mime = UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"userfile\"; filename=\"".utf8))
            body.append(nameBytes)
            body.append(Data("\"\r\nContent-Type: \(mime)\r\n\r\n".utf8))
            body.append(file.data)
            body.append(Data("\r\n--\(boundary)--\r\n".utf8))

            var headers = headers(miden: miden, referer: referer)
            headers["Content-Type"] = "multipart/form-data; boundary=\(boundary)"
            return Request(url: URL(string: url)!, method: "POST", body: body, headers: headers)
        }

        private static func headers(miden: String?, referer: String?) -> [String: String] {
            var headers = [
                "User-Agent": LKDirectHTTP.userAgent,
                "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
                "Accept-Language": "ru-RU,ru;q=0.9,en-US;q=0.8,en;q=0.7"
            ]
            if let miden { headers["Cookie"] = "miden=\(miden)" }
            if let referer { headers["Referer"] = referer }
            return headers
        }

        private static func encode(_ value: String) -> String {
            var allowed = CharacterSet.alphanumerics
            allowed.insert(charactersIn: "-._~")
            return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
        }
    }

    struct Response: Sendable {
        let data: Data
        let status: Int
        let miden: String?

        var text: String {
            String(data: data, encoding: .windowsCP1251) ?? String(decoding: data, as: UTF8.self)
        }
    }

    static let userAgent: String = {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let os = "\(version.majorVersion)_\(version.minorVersion)"
        return "Mozilla/5.0 (iPhone; CPU iPhone OS \(os) like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(version.majorVersion).0 Mobile/15E148 Safari/604.1"
    }()

    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.waitsForConnectivity = false
        configuration.timeoutIntervalForRequest = 25
        configuration.timeoutIntervalForResource = 60
        session = URLSession(configuration: configuration)
    }

    func send(_ request: Request) async throws -> Response {
        guard !DemoModeStore.isEnabled else { throw LKDirectError.unreachable }
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        urlRequest.httpShouldHandleCookies = false
        for (field, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: field)
        }

        let tracker = LKRedirectTracker()
        do {
            let (data, response) = try await session.data(for: urlRequest, delegate: tracker)
            guard let http = response as? HTTPURLResponse else { throw LKDirectError.unreachable }
            return Response(data: data, status: http.statusCode, miden: Self.miden(in: http) ?? tracker.miden)
        } catch let error as URLError {
            throw Self.map(error)
        }
    }

    static func error(forStatus status: Int) -> LKDirectError {
        status == 403 ? .blocked : .badStatus(status)
    }

    static func map(_ error: URLError) -> Error {
        switch error.code {
        case .cancelled:
            return CancellationError()
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
            return LKDirectError.offline
        default:
            return LKDirectError.unreachable
        }
    }

    static func jsonObject(_ response: Response) -> Any? {
        if let object = try? JSONSerialization.jsonObject(with: response.data) { return object }
        return try? JSONSerialization.jsonObject(with: Data(response.text.utf8))
    }

    static func miden(in response: HTTPURLResponse) -> String? {
        var headers: [String] = []
        for (key, value) in response.allHeaderFields {
            guard let name = key as? String, name.caseInsensitiveCompare("Set-Cookie") == .orderedSame,
                  let value = value as? String else { continue }
            headers.append(value)
        }
        for header in headers {
            for part in header.replacingOccurrences(of: ",", with: ";").split(separator: ";") {
                let trimmed = part.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("miden=") {
                    let value = String(trimmed.dropFirst("miden=".count))
                    if !value.isEmpty { return value }
                }
            }
        }
        return nil
    }
}

nonisolated private final class LKRedirectTracker: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var capturedMiden: String?

    var miden: String? {
        lock.withLock { capturedMiden }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        let fresh = LKDirectHTTP.miden(in: response)
        if let fresh {
            lock.withLock { capturedMiden = fresh }
        }

        var redirected = request
        if let url = request.url, url.host?.lowercased() == "lk.sut.ru", url.scheme == "http",
           var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.scheme = "https"
            if components.port == 443 { components.port = nil }
            redirected.url = components.url ?? url
        }
        if let original = task.originalRequest {
            for (field, value) in original.allHTTPHeaderFields ?? [:] where redirected.value(forHTTPHeaderField: field) == nil {
                if field.caseInsensitiveCompare("Content-Type") == .orderedSame { continue }
                redirected.setValue(value, forHTTPHeaderField: field)
            }
        }
        if let fresh {
            redirected.setValue("miden=\(fresh)", forHTTPHeaderField: "Cookie")
        }
        completionHandler(redirected)
    }
}
