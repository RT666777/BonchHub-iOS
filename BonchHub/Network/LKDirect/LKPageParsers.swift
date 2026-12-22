import CryptoKit
import Foundation

nonisolated enum LKPageParsers {
    static let cabinetBase = "https://lk.sut.ru/cabinet"

    enum ParseError: LocalizedError {
        case unexpectedPage(String)
        case rejected(String)

        var errorDescription: String? {
            switch self {
            case let .unexpectedPage(message), let .rejected(message):
                return message
            }
        }
    }

    static func looksLikeLoginPage(_ html: String) -> Bool {
        guard !html.isEmpty else { return false }
        let lowered = html.lowercased()
        if lowered.contains("autorize_h") || lowered.contains("autentificationok.php") {
            return true
        }
        if html.unicodeScalars.count > 1000 { return false }
        if lowered.contains("нет прав доступа") || lowered.contains("undefined index: fizlico") {
            return true
        }
        return lowered.contains("login=no") && !lowered.contains("session_error")
    }

    static func cleanText(_ raw: String) -> String {
        let unescaped = LKHTMLEntities.decode(raw)
        let untagged = LKRegex.tags.replace(in: unescaped, with: "")
        return LKRegex.whitespace.replace(in: untagged, with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func stripTags(_ raw: String) -> String {
        LKRegex.tags.replace(in: raw, with: "")
    }

    static func safeInt(_ value: String?) -> Int? {
        guard let value, let match = LKRegex("-?\\d+").firstMatch(in: value)?[0] else { return nil }
        return Int(match)
    }

    static func resolve(_ href: String, against base: String) -> String? {
        guard let baseURL = URL(string: base) else { return nil }
        let trimmed = href.trimmingCharacters(in: .whitespacesAndNewlines)
        if let absolute = URL(string: trimmed, relativeTo: baseURL) {
            return absolute.absoluteString
        }
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? trimmed
        return URL(string: encoded, relativeTo: baseURL)?.absoluteString
    }

    static let pageSize = 20

    struct Pager {
        var lastPage: Int?
        var total: Int?
        var found = false

        func hasNext(_ page: Int) -> Bool {
            guard let lastPage else { return false }
            return page < lastPage
        }
    }

    static func parsePager(_ html: String) -> Pager {
        var pager = Pager()
        let link = LKRegex("<a\\b[^>]*?openpage\\(\\s*[\"']([^\"']*)[\"']\\s*\\)[^>]*>(.*?)</a>")
        let pageParam = LKRegex("[?&]page=(\\d+)")
        for groups in link.allMatches(in: html) {
            guard let target = groups[1], let page = pageParam.firstMatch(in: target)?[1] else { continue }
            pager.found = true
            let text = LKHTMLEntities.decode(stripTags(groups[2] ?? "")).trimmingCharacters(in: .whitespacesAndNewlines)
            if text == ">>" {
                pager.lastPage = Int(page)
                break
            }
        }
        if let total = LKRegex("<small>\\s*\\d+\\s*-\\s*\\d+\\s+из\\s+(\\d+)\\s*</small>").firstMatch(in: html)?[1] {
            pager.total = Int(total)
        }
        return pager
    }

    static func parseAttestations(_ html: String) throws -> LKWire.Attestations {
        var terms: [LKWire.AttestationTerm] = []
        if let select = LKRegex("<select[^>]+name=['\"]semestr['\"][^>]*>(.*?)</select>").firstMatch(in: html)?[1] {
            let option = LKRegex("<option\\b([^>]*)value\\s*=\\s*['\"]?([^'\"\\s>]+)['\"]?([^>]*)>(.*?)</option>")
            for groups in option.allMatches(in: select) {
                let attributes = "\(groups[1] ?? "") \(groups[3] ?? "")"
                let value = (groups[2] ?? "").trimmingCharacters(in: .whitespaces)
                let label = cleanText(groups[4] ?? "")
                guard !value.isEmpty, value != "0", !label.isEmpty, label != "..." else { continue }
                terms.append(LKWire.AttestationTerm(
                    value: value,
                    label: label,
                    is_selected: attributes.lowercased().contains("selected")
                ))
            }
        }

        let tablePattern = LKRegex("<table\\b[^>]*class=['\"][^'\"]*simple-little-table[^'\"]*['\"][^>]*>(.*?)</table>")
        guard let table = tablePattern.firstMatch(in: html)?[1] else {
            if !terms.isEmpty { return LKWire.Attestations(terms: terms, attestations: []) }
            if LKRegex("<h2[^>]*>\\s*Итоги\\s+промежуточной\\s+аттестации").firstMatch(in: html) != nil,
               LKRegex("Записей\\s+не\\s+найдено").firstMatch(in: html) != nil {
                return LKWire.Attestations(terms: [], attestations: [])
            }
            throw ParseError.unexpectedPage("Не удалось найти таблицу аттестаций в ответе ЛК.")
        }

        var sections: [LKWire.AttestationSection] = []
        let section = LKRegex("<td\\b([^>]*)colspan\\s*=\\s*['\"]?5['\"]?([^>]*)>(.*?)</td>")
        let cell = LKRegex("<td\\b[^>]*>(.*?)</td>")
        for row in LKRegex("<tr\\b[^>]*>(.*?)</tr>").allMatches(in: table) {
            let rowHTML = row[1] ?? ""
            if let title = section.firstMatch(in: rowHTML)?[3] {
                sections.append(LKWire.AttestationSection(title: cleanText(title), entries: []))
                continue
            }
            guard !sections.isEmpty else { continue }
            let cells = cell.allMatches(in: rowHTML).map { $0[1] ?? "" }
            guard cells.count >= 5 else { continue }
            let entry = LKWire.AttestationEntry(
                index: cleanText(cells[0]),
                discipline: cleanText(cells[1]),
                grade: cleanText(cells[2]),
                reason: cleanText(cells[3]),
                teacher: cleanText(cells[4])
            )
            if !entry.discipline.isEmpty {
                sections[sections.count - 1].entries.append(entry)
            }
        }
        return LKWire.Attestations(terms: terms, attestations: sections)
    }

    static func parseMessages(_ html: String) -> [LKWire.Message] {
        var messages: [LKWire.Message] = []
        let cell = LKRegex("<td\\b[^>]*>(.*?)</td>")
        for match in LKRegex("<tr[^>]+id=['\"]tr_(\\d+)['\"][^>]*>(.*?)</tr>").allMatches(in: html) {
            guard let id = match[1] else { continue }
            let cells = cell.allMatches(in: match[2] ?? "").map { $0[1] ?? "" }
            guard cells.count >= 4 else { continue }

            let firstCell = cleanText(cells[0])
            let date = LKRegex("\\d{2}-\\d{2}-\\d{4}").firstMatch(in: firstCell)?[0] ?? ""
            let time = LKRegex("\\d{2}:\\d{2}:\\d{2}").firstMatch(in: firstCell)?[0] ?? ""
            let subject = cleanText(cells[1])

            var files: [LKWire.FileLink] = []
            for link in LKHTMLParser.parse(cells[2]).elements("a") {
                guard let href = link.attribute("href")?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !href.isEmpty,
                      let url = resolve(href, against: cabinetBase + "/"),
                      let scheme = URL(string: url)?.scheme?.lowercased(),
                      scheme == "http" || scheme == "https" else { continue }
                var name = link.text(separator: " ")
                if name.isEmpty {
                    let last = URL(string: url)?.lastPathComponent ?? ""
                    name = last.removingPercentEncoding ?? last
                    if name.isEmpty || name == "/" { name = "Файл" }
                }
                files.append(LKWire.FileLink(file_name: name, file_url: url))
            }

            let counterpart = cleanText(cells[3])
            var content = ""
            let escapedID = NSRegularExpression.escapedPattern(for: id)
            if let body = LKRegex("<span[^>]+id=['\"]annotation_\(escapedID)['\"]>(.*?)</span>").firstMatch(in: html)?[1] {
                content = LKMessageRenderer.render(html: body).plain
            }

            messages.append(LKWire.Message(
                id: id,
                date: date,
                time: time,
                subject: subject,
                sender: counterpart,
                fileName: files.first?.file_name,
                fileLink: files.first?.file_url,
                files: files,
                content: content
            ))
        }
        return messages
    }

    static func parseRecipients(_ html: String) throws -> [LKWire.Recipient] {
        guard let select = LKRegex("<select[^>]+name=\"adresat\"[^>]*>(.*?)</select>").firstMatch(in: html)?[1] else {
            throw ParseError.unexpectedPage("Не удалось получить список преподавателей из ЛК.")
        }
        return LKRegex("<option\\s+value\\s*=\\s*['\"]?(\\d+)['\"]?[^>]*>(.*?)</option>")
            .allMatches(in: select)
            .compactMap { groups in
                let value = groups[1] ?? ""
                let name = cleanText(groups[2] ?? "")
                guard value != "0", !name.isEmpty else { return nil }
                return LKWire.Recipient(id: value, name: name)
            }
    }

    static func jsAssignment(_ script: String, key: String) -> String? {
        let pattern = "data\\.\(NSRegularExpression.escapedPattern(for: key))\\s*=\\s*\"((?:\\\\.|[^\"])*)\""
        guard let raw = LKRegex(pattern, dotAll: false).firstMatch(in: script)?[1] else { return nil }
        return raw
            .replacingOccurrences(of: "\\\\", with: "\\")
            .replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\'", with: "'")
            .replacingOccurrences(of: "\\r", with: "\r")
            .replacingOccurrences(of: "\\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parseUploadResponse(_ text: String) throws -> (idinfo: String, name: String) {
        let errors = cleanText(jsAssignment(text, key: "errors") ?? "")
        if !errors.isEmpty { throw ParseError.rejected(errors) }
        guard let idinfo = jsAssignment(text, key: "idinfo"), !idinfo.isEmpty else {
            throw ParseError.unexpectedPage("ЛК вернул неожиданный ответ при загрузке файла.")
        }
        return (idinfo, cleanText(jsAssignment(text, key: "name") ?? ""))
    }

    static func parseProfileCourse(_ html: String) -> Int? {
        guard let value = LKRegex("<th>\\s*Курс:?\\s*</th>\\s*<td[^>]*>\\s*(\\d+)\\s*</td>").firstMatch(in: html)?[1] else {
            return nil
        }
        return Int(value)
    }

    struct UchGrafikRow: Equatable {
        let course: Int
        let semester: Int
        let name: String
    }

    static func parseUchGrafik(_ html: String) -> [UchGrafikRow] {
        let pattern = LKRegex(
            "<tr>\\s*<td[^>]*>\\s*(\\d+)\\s*</td>\\s*<td[^>]*>\\s*(\\d+)\\s*</td>"
            + "\\s*<td[^>]*>.*?</td>\\s*<td[^>]*>(.*?)</td>"
        )
        return pattern.allMatches(in: html).compactMap { groups in
            guard let course = Int(groups[1] ?? ""), let semester = Int(groups[2] ?? "") else { return nil }
            let name = LKHTMLEntities.decode(stripTags(groups[3] ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
            guard !name.isEmpty else { return nil }
            return UchGrafikRow(course: course, semester: semester, name: name)
        }
    }

    private static var moscowCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow") ?? .current
        return calendar
    }

    static func semesterForCourse(_ course: Int, today: Date = Date()) -> Int {
        let month = moscowCalendar.component(.month, from: today)
        let isAutumn = [7, 8, 9, 10, 11, 12, 1].contains(month)
        return isAutumn ? course * 2 - 1 : course * 2
    }

    static func resolveSemester(course: Int, today: Date = Date(), published: [Int]) -> Int {
        let expected = semesterForCourse(course, today: today)
        let matching = published.filter { $0 > 0 && $0 % 2 == expected % 2 }
        guard !matching.isEmpty else { return expected }
        return matching.min { lhs, rhs in
            (abs(lhs - expected), lhs) < (abs(rhs - expected), rhs)
        } ?? expected
    }

    static func courseForSemester(_ semester: Int) -> Int? {
        semester <= 0 ? nil : (semester + 1) / 2
    }

    static func resolveCourseAndSemester(course: Int?, rows: [UchGrafikRow]) -> (course: Int, semester: Int)? {
        if let course {
            let published = rows.filter { $0.course == course }.map(\.semester)
            return (course, resolveSemester(course: course, published: published))
        }
        let all = rows.map(\.semester)
        if let maximum = all.max(), let inferred = courseForSemester(maximum) {
            return (inferred, resolveSemester(course: inferred, published: all))
        }
        return nil
    }

    static func subjectNames(_ rows: [UchGrafikRow], semester: Int? = nil, course: Int? = nil) -> [String] {
        Set(rows.filter { row in
            (semester == nil || row.semester == semester) && (course == nil || row.course == course)
        }.map(\.name)).sorted()
    }

    static func selectSubjects(_ rows: [UchGrafikRow], course: Int?) -> [String] {
        guard let course else {
            guard let earliest = rows.map(\.semester).min() else { return [] }
            return subjectNames(rows, semester: earliest)
        }
        let published = rows.filter { $0.course == course }.map(\.semester)
        let semester = resolveSemester(course: course, published: published)
        let names = subjectNames(rows, semester: semester)
        return names.isEmpty ? subjectNames(rows, course: course) : names
    }

    static func parseStudyPlan(_ html: String) -> [LKWire.StudyPlanRow] {
        let cellPattern = LKRegex("<td[^>]*>(.*?)</td>")
        var rows: [LKWire.StudyPlanRow] = []
        for match in LKRegex("<tr[^>]*>(.*?)</tr>").allMatches(in: html) {
            let rowHTML = match[1] ?? ""
            if rowHTML.lowercased().contains("<th") { continue }
            let cells = cellPattern.allMatches(in: rowHTML).map {
                stripTags($0[1] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard cells.count >= 12,
                  let course = safeInt(cells[0]),
                  let semester = safeInt(cells[1]) else { continue }
            let name = LKHTMLEntities.decode(cells[3]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }

            func hasMark(_ value: String) -> Bool {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                return !trimmed.isEmpty && trimmed != "0"
            }

            rows.append(LKWire.StudyPlanRow(
                course: course,
                semester: semester,
                code: LKHTMLEntities.decode(cells[2]).trimmingCharacters(in: .whitespacesAndNewlines),
                name: name,
                hours_total: safeInt(cells[5]),
                hours_audit: safeInt(cells[6]),
                exam: hasMark(cells[7]),
                zachet: hasMark(cells[8]),
                zachet_with_grade: hasMark(cells[9]),
                course_project: hasMark(cells[10]),
                course_work: hasMark(cells[11])
            ))
        }
        return rows
    }

    struct ZachetkaRow {
        let course: Int
        let semester: Int
        let name: String
        let hours: Int?
        var control: String
        let grade: String
        let gradeValue: Int?
        let teachers: [String]
        let date: String?
    }

    static func parseZachetka(_ html: String) -> [ZachetkaRow] {
        let table = LKRegex("<table[^>]*>(.*?)</table>").firstMatch(in: html)?[1] ?? html
        let cellPattern = LKRegex("<td[^>]*>(.*?)</td>")
        var entries: [ZachetkaRow] = []

        for rowHTML in LKRegex("<tr[^>]*>").split(table).dropFirst() {
            if rowHTML.lowercased().contains("<th") { continue }
            let cells = cellPattern.allMatches(in: rowHTML).map { $0[1] ?? "" }
            guard cells.count >= 7,
                  let course = safeInt(cells[0]),
                  let semester = safeInt(cells[1]) else { continue }
            let name = cleanText(cells[2])
            guard !name.isEmpty else { continue }

            let examGrade = cleanText(cells[4])
            let zachetGrade = cleanText(cells[5])
            let control: String
            let grade: String
            if !examGrade.isEmpty {
                (control, grade) = ("exam", examGrade)
            } else if !zachetGrade.isEmpty {
                (control, grade) = ("zachet", zachetGrade)
            } else {
                (control, grade) = ("unknown", "")
            }

            let (teachers, examDate) = parseZachetkaTeachers(cells[6])
            let isPoint = grade.count == 1 && ["2", "3", "4", "5"].contains(grade)
            entries.append(ZachetkaRow(
                course: course,
                semester: semester,
                name: name,
                hours: safeInt(cells[3]),
                control: control,
                grade: grade,
                gradeValue: isPoint ? Int(grade) : nil,
                teachers: teachers,
                date: examDate
            ))
        }
        return entries
    }

    private static func parseZachetkaTeachers(_ cell: String) -> ([String], String?) {
        let examDate = LKRegex("(\\d{4}-\\d{2}-\\d{2})").firstMatch(in: cell)?[1]
        let namesPart = LKRegex("<br\\s*/?>").split(cell, maxSplits: 1).first ?? cell
        var namesText = cleanText(namesPart)
        if let examDate {
            namesText = namesText.replacingOccurrences(of: examDate, with: " ")
        }
        let teachers = namesText.split(separator: ",").map { cleanText(String($0)) }.filter { !$0.isEmpty }
        return (teachers, examDate)
    }

    private static func normalizedDisciplineName(_ name: String) -> String {
        let text = name.replacingOccurrences(of: "ё", with: "е").replacingOccurrences(of: "Ё", with: "Е").lowercased()
        let punctuation = LKRegex("[\"'«»()\\[\\].,;:]+").replace(in: text, with: " ")
        return LKRegex.whitespace.replace(in: punctuation, with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func refineControls(_ entries: [ZachetkaRow], plan: [LKWire.StudyPlanRow]) -> [ZachetkaRow] {
        guard !entries.isEmpty, !plan.isEmpty else { return entries }

        struct Key: Hashable { let course: Int; let semester: Int; let name: String }
        var index: [Key: Set<String>] = [:]
        for row in plan {
            let name = normalizedDisciplineName(row.name)
            guard !name.isEmpty else { continue }
            var flags = index[Key(course: row.course, semester: row.semester, name: name)] ?? []
            if row.exam { flags.insert("exam") }
            if row.course_project { flags.insert("course_project") }
            if row.course_work { flags.insert("course_work") }
            if row.zachet { flags.insert("zachet") }
            if row.zachet_with_grade { flags.insert("zachet_with_grade") }
            index[Key(course: row.course, semester: row.semester, name: name)] = flags
        }

        let examColumn: [(String, String)] = [("exam", "exam"), ("course_project", "course_project"), ("course_work", "course_work")]
        let allForms = examColumn + [("zachet", "zachet"), ("zachet_with_grade", "zachet")]

        return entries.map { entry in
            let candidates = entry.control == "exam" ? examColumn : entry.control == "unknown" ? allForms : []
            guard !candidates.isEmpty,
                  let flags = index[Key(course: entry.course, semester: entry.semester, name: normalizedDisciplineName(entry.name))]
            else { return entry }
            let marked = Set(candidates.filter { flags.contains($0.0) }.map(\.1))
            guard marked.count == 1, let resolved = marked.first else { return entry }
            var refined = entry
            refined.control = resolved
            return refined
        }
    }

    static func parseServiceAccess(_ html: String) throws -> LKWire.ServiceAccess {
        guard cleanText(html).lowercased().contains("доступ к информационным сервисам") else {
            throw ParseError.unexpectedPage("Ответ ЛК не похож на страницу доступов к сервисам.")
        }

        func boldAfter(_ label: String, in chunk: String) -> (String?, String) {
            let pattern = LKRegex(NSRegularExpression.escapedPattern(for: label) + "\\s*<b>(.*?)</b>")
            guard let match = pattern.firstMatchWithRange(in: chunk) else { return (nil, "") }
            let value = cleanText(match.groups[1] ?? "")
            let rest = String(chunk[match.range.upperBound...])
            return (value.isEmpty ? nil : value, rest)
        }

        var networks: [LKWire.WifiNetwork] = []
        var serviceLogin: String?
        let wifi = LKRegex("wi-?fi")

        for rawChunk in LKRegex("<p\\b[^>]*>").split(html).dropFirst() {
            let chunk = LKRegex("</p>").split(rawChunk, maxSplits: 1).first ?? rawChunk
            let text = cleanText(chunk)
            if serviceLogin == nil { serviceLogin = boldAfter("Ваш логин:", in: chunk).0 }

            guard let heading = LKRegex("^\\s*([^<>:]+):\\s*<b>(.*?)</b>", caseInsensitive: false).firstMatch(in: chunk),
                  let headingLabel = heading[1], wifi.firstMatch(in: headingLabel) != nil else { continue }
            let label = cleanText(headingLabel)
            let ssid = cleanText(heading[2] ?? "")
            guard !ssid.isEmpty else { continue }

            let (security, afterSecurity) = boldAfter("Тип безопасности:", in: chunk)
            let eapMethods = LKRegex("<b>(.*?)</b>").allMatches(in: afterSecurity)
                .map { cleanText($0[1] ?? "") }
                .filter { !$0.isEmpty }

            networks.append(LKWire.WifiNetwork(
                ssid: ssid,
                label: label,
                password: boldAfter("Ключ сети:", in: chunk).0,
                security: security,
                eap_methods: eapMethods,
                web_auth: label.lowercased().contains("web-аутентификац"),
                validate_server_certificate: text.lowercased().contains("без проверки сертификата") ? false : nil
            ))
        }

        if networks.isEmpty, wifi.firstMatch(in: cleanText(html)) != nil {
            throw ParseError.unexpectedPage("Страница доступов говорит про WiFi, но ни одной сети из неё не разобрано.")
        }
        return LKWire.ServiceAccess(wifi_networks: networks, service_login: serviceLogin)
    }

    enum AttendanceState: Equatable {
        case open
        case pending(opensAt: String?)
        case marked(time: String)
        case unknown
    }

    struct AttendanceSlot: Equatable {
        let lessonDate: String?
        let time: String
        let subject: String
        let type: String
        let state: AttendanceState
        let raspID: String?
        let weekID: String?
    }

    static func scheduleFormKey(fromMenu html: String) -> String? {
        let document = LKHTMLParser.parse(html)
        let link = document.first { $0.name == "a" && $0.attribute("title") == "Расписание" && $0.attribute("itemnumber") != nil }
            ?? document.first { node in
                guard node.name == "a", node.attribute("itemnumber") != nil else { return false }
                let texts = node.children.filter { $0.kind == .text }
                return node.children.count == 1 && texts.first?.text.contains("Расписание") == true
            }
        guard let key = link?.attribute("key"), !key.isEmpty else { return nil }
        return key
    }

    static func parseAttendancePage(_ html: String) -> [AttendanceSlot] {
        let document = LKHTMLParser.parse(html)
        let pageWeekID = LKRegex("неделю\\s*№\\s*(\\d+)").firstMatch(in: document.text(separator: " "))?[1]
        let openZan = LKRegex("open_zan\\s*\\(\\s*(\\d+)\\s*,\\s*(\\d+)\\s*\\)")
        let updateZan = LKRegex("update_zan\\s*\\(\\s*(\\d+)\\s*\\)")
        let dayPattern = LKRegex("(\\d{2})\\.(\\d{2})\\.(\\d{4})")

        var slots: [AttendanceSlot] = []
        var seenOpen = Set<String>()
        var lessonDate: String?

        for row in document.elements("tr") {
            let cells = row.elements("td")
            if cells.count == 1, let day = dayPattern.firstMatch(in: cells[0].text(separator: " ")),
               let dd = day[1], let mm = day[2], let yyyy = day[3] {
                lessonDate = "\(yyyy)-\(mm)-\(dd)"
                continue
            }
            guard cells.count >= 3 else { continue }

            let time = cells[0].text()
            let (subject, type) = attendanceLessonDetails(cells[1])

            let buttons = row.elements { node in
                guard let onclick = node.attribute("onclick") else { return false }
                return openZan.firstMatch(in: onclick) != nil
            }.compactMap { openZan.firstMatch(in: $0.attribute("onclick") ?? "") }

            if !buttons.isEmpty {
                for groups in buttons {
                    guard let rasp = groups[1], let week = groups[2], seenOpen.insert("\(rasp)|\(week)").inserted else { continue }
                    slots.append(AttendanceSlot(
                        lessonDate: lessonDate, time: time, subject: subject, type: type,
                        state: .open, raspID: rasp, weekID: week
                    ))
                }
                continue
            }

            guard let cell = cells.last else { continue }
            let text = cell.text()
            guard !text.isEmpty else { continue }

            if let pending = cell.first(where: { updateZan.firstMatch(in: $0.attribute("onclick") ?? "") != nil }) {
                var opensAt: String?
                if let match = LKRegex("появится\\s+в\\s+(\\d{1,2}):(\\d{2})").firstMatch(in: text),
                   let hours = Int(match[1] ?? ""), let minutes = Int(match[2] ?? ""), hours < 24, minutes < 60 {
                    opensAt = String(format: "%02d:%02d", hours, minutes)
                }
                slots.append(AttendanceSlot(
                    lessonDate: lessonDate, time: time, subject: subject, type: type,
                    state: .pending(opensAt: opensAt),
                    raspID: updateZan.firstMatch(in: pending.attribute("onclick") ?? "")?[1],
                    weekID: pageWeekID
                ))
                continue
            }

            let knopID = ([cell] + cell.elements { $0.attribute("id") != nil }).lazy.compactMap { node -> String? in
                let id = (node.attribute("id") ?? "").trimmingCharacters(in: .whitespaces)
                return LKRegex("^knop(\\d+)$").firstMatch(in: id)?[1]
            }.first

            if let match = LKRegex("^(\\d{1,2}):(\\d{2})$").firstMatch(in: text),
               let hours = Int(match[1] ?? ""), let minutes = Int(match[2] ?? ""), hours < 24, minutes < 60 {
                slots.append(AttendanceSlot(
                    lessonDate: lessonDate, time: time, subject: subject, type: type,
                    state: .marked(time: String(format: "%02d:%02d", hours, minutes)),
                    raspID: knopID, weekID: pageWeekID
                ))
                continue
            }

            slots.append(AttendanceSlot(
                lessonDate: lessonDate, time: time, subject: subject, type: type,
                state: .unknown, raspID: knopID, weekID: pageWeekID
            ))
        }
        return slots
    }

    private static func attendanceLessonDetails(_ cell: LKHTMLNode) -> (String, String) {
        var subject = cell.first("b")?.text() ?? ""
        var type = cell.first { $0.hasClass("vt243") }?.text() ?? ""
        let strings = cell.strippedStrings
        if subject.isEmpty, let first = strings.first { subject = first }

        if type.isEmpty {
            for text in strings where text != subject {
                if ["lecture", "practice", "lab", "seminar"].contains(attendanceTypeCode(text)) {
                    type = text
                    break
                }
            }
        }
        if type.isEmpty {
            let full = cell.text(separator: " ")
            var cleaned = full
            if !subject.isEmpty, let range = cleaned.range(of: subject) {
                cleaned.removeSubrange(range)
            }
            cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: " -—–,;:()[]"))
            if ["lecture", "practice", "lab", "seminar"].contains(attendanceTypeCode(cleaned)) {
                type = cleaned
            }
        }
        return (subject, type)
    }

    static func attendanceTypeCode(_ value: String) -> String {
        let normalized = LKRegex.whitespace.replace(
            in: value.replacingOccurrences(of: "ё", with: "е").trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            with: " "
        )
        guard !normalized.isEmpty else { return "" }
        if normalized.contains("лекц") || LKRegex("\\b(лк|лек)\\b").firstMatch(in: normalized) != nil { return "lecture" }
        if normalized.contains("практ") || LKRegex("\\b(пр|пз)\\b").firstMatch(in: normalized) != nil { return "practice" }
        if normalized.contains("лаб") || LKRegex("\\bлр\\b").firstMatch(in: normalized) != nil { return "lab" }
        if normalized.contains("семинар") { return "seminar" }
        return normalized
    }

    struct GroupFilesPage {
        var groupName: String?
        var entries: [LKWire.GroupFileEntry]
        var pager: Pager
        var unreadOnSite: Set<String>
    }

    static func parseGroupFiles(_ html: String) -> GroupFilesPage {
        let document = LKHTMLParser.parse(html)
        var groupName: String?
        for heading in document.elements("h2") {
            let text = heading.text()
            if text.hasPrefix("Группа") {
                groupName = text.replacingOccurrences(of: "Группа", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }

        var entries: [LKWire.GroupFileEntry] = []
        var unread = Set<String>()
        for row in document.elements(where: { $0.name == "tr" && ($0.attribute("id") ?? "").hasPrefix("tr_") }) {
            let id = String((row.attribute("id") ?? "").dropFirst(3))
            let cells = row.elements("td")
            guard cells.count >= 6 else { continue }

            let sender = cells[1].text()
            let dateText = cells[2].text()
            let time = cells[2].first("small")?.text() ?? ""
            let date = (time.isEmpty ? dateText : dateText.replacingOccurrences(of: time, with: ""))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let subject = cells[3].text()
            let message = LKMessageRenderer.render(node: cells[4])
            let files = cells[5].elements("a").compactMap { link -> LKWire.FileLink? in
                let name = link.text()
                let url = link.attribute("href") ?? ""
                guard !name.isEmpty, !url.isEmpty else { return nil }
                return LKWire.FileLink(file_name: name, file_url: url)
            }

            if (row.attribute("style") ?? "").contains("font-weight: bold") { unread.insert(id) }
            entries.append(LKWire.GroupFileEntry(
                id: id,
                sender: sender,
                date: date,
                time: time,
                subject: subject,
                message: message.plain,
                message_markdown: message.markdown,
                is_read: false,
                files: files,
                source: "pps"
            ))
        }
        return GroupFilesPage(groupName: groupName, entries: entries, pager: parsePager(html), unreadOnSite: unread)
    }

    static let starostaFilesURL = "https://lk.sut.ru/cabinet/project/cabinet/forms/files_group.php?star"

    static func parseStarostaEntries(_ html: String) -> [LKWire.GroupFileEntry]? {
        let document = LKHTMLParser.parse(html)
        guard document.elements("h2").contains(where: { $0.text() == "Файлы группы" }) else { return nil }

        let stampPattern = LKRegex("(\\d{2}-\\d{2}-\\d{4})\\s+(\\d{2}:\\d{2}(?::\\d{2})?)")
        var entries: [LKWire.GroupFileEntry] = []
        for table in document.elements(where: { $0.name == "table" && $0.hasClass("simple-little-table") }) {
            for row in table.elements("tr") {
                let cells = row.elements("td")
                guard let first = cells.first,
                      let stamp = stampPattern.firstMatch(in: first.text(separator: " ")),
                      let date = stamp[1], let time = stamp[2] else { continue }

                let files = row.elements("a").compactMap { link -> LKWire.FileLink? in
                    guard let href = link.attribute("href")?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !href.isEmpty, !href.hasPrefix("#"), !href.hasPrefix("javascript:") else { return nil }
                    let name = link.text().isEmpty ? String(href.split(separator: "/").last ?? "") : link.text()
                    guard let url = resolve(href, against: starostaFilesURL) else { return nil }
                    return LKWire.FileLink(file_name: name, file_url: url)
                }
                guard !files.isEmpty else { continue }

                let digest = Insecure.SHA1.hash(data: Data(([date, time] + files.map(\.file_url)).joined(separator: "|").utf8))
                let hex = digest.map { String(format: "%02x", $0) }.joined()
                entries.append(LKWire.GroupFileEntry(
                    id: "starosta-\(hex.prefix(16))",
                    sender: "Староста группы",
                    date: date,
                    time: time,
                    subject: "",
                    message: "",
                    message_markdown: "",
                    is_read: false,
                    files: files,
                    source: "starosta"
                ))
            }
        }
        return entries
    }

    static func sortGroupFiles(_ entries: [LKWire.GroupFileEntry]) -> [LKWire.GroupFileEntry] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Europe/Moscow")

        func sentAt(_ entry: LKWire.GroupFileEntry) -> Date? {
            let stamp = "\(entry.date) \(entry.time)".trimmingCharacters(in: .whitespaces)
            for format in ["dd-MM-yyyy HH:mm:ss", "dd-MM-yyyy HH:mm", "dd-MM-yyyy"] {
                formatter.dateFormat = format
                if let date = formatter.date(from: stamp) { return date }
            }
            return nil
        }

        let keyed = entries.map { entry in (entry, sentAt(entry)) }
        return keyed.sorted { lhs, rhs in
            switch (lhs.1, rhs.1) {
            case let (l?, r?) where l != r: return l > r
            case (.some, .none): return true
            case (.none, .some): return false
            default:
                let li = Int(lhs.0.id) ?? 0
                let ri = Int(rhs.0.id) ?? 0
                if li != ri { return li > ri }
                return lhs.0.id > rhs.0.id
            }
        }.map(\.0)
    }

    static func parseJournal(_ html: String) -> [LKWire.JournalMark]? {
        let document = LKHTMLParser.parse(html)
        guard let table = document.first(where: { $0.name == "table" && $0.classes.contains { $0.contains("smalltab") } }),
              let head = table.first("thead"),
              let headerRow = head.first("tr"),
              let body = table.first("tbody") else { return nil }

        let subjects = headerRow.elements("th").dropFirst(2).map { $0.text() }
        var marks: [LKWire.JournalMark] = []
        for row in body.elements("tr") {
            let cells = row.elements("td")
            guard cells.count >= subjects.count + 2 else { continue }
            var date = row.attribute("date1") ?? ""
            if date.isEmpty { date = cells[1].text() }
            date = normalizedJournalDate(date)

            for (offset, cell) in cells.dropFirst(2).enumerated() {
                let mark = cell.text().replacingOccurrences(of: "\u{00A0}", with: "")
                guard !mark.isEmpty else { continue }
                let subject = offset < subjects.count ? subjects[offset] : "Неизвестный предмет"
                marks.append(LKWire.JournalMark(date: date, subject: subject, mark: mark))
            }
        }
        return marks
    }

    private static func normalizedJournalDate(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = LKRegex("^(\\d{2})\\.(\\d{2})\\.(\\d{4})$").firstMatch(in: value),
           let dd = match[1], let mm = match[2], let yyyy = match[3] {
            return "\(yyyy)-\(mm)-\(dd)"
        }
        if let match = LKRegex("^(\\d{4}-\\d{2}-\\d{2})").firstMatch(in: value), let day = match[1] {
            return day
        }
        return value
    }
}

nonisolated struct LKRegex {
    let expression: NSRegularExpression

    static let tags = LKRegex("<[^>]+>")
    static let whitespace = LKRegex("\\s+")

    init(_ pattern: String, caseInsensitive: Bool = true, dotAll: Bool = true) {
        var options: NSRegularExpression.Options = []
        if caseInsensitive { options.insert(.caseInsensitive) }
        if dotAll { options.insert(.dotMatchesLineSeparators) }
        expression = try! NSRegularExpression(pattern: pattern, options: options)
    }

    struct Match {
        let groups: [String?]
        let range: Range<String.Index>
    }

    func allMatchesWithRanges(in string: String) -> [Match] {
        let range = NSRange(string.startIndex..., in: string)
        return expression.matches(in: string, range: range).compactMap { result in
            guard let whole = Range(result.range, in: string) else { return nil }
            let groups = (0..<result.numberOfRanges).map { index -> String? in
                let nsRange = result.range(at: index)
                guard nsRange.location != NSNotFound, let r = Range(nsRange, in: string) else { return nil }
                return String(string[r])
            }
            return Match(groups: groups, range: whole)
        }
    }

    func allMatches(in string: String) -> [[String?]] {
        allMatchesWithRanges(in: string).map(\.groups)
    }

    func firstMatchWithRange(in string: String) -> Match? {
        let range = NSRange(string.startIndex..., in: string)
        guard let result = expression.firstMatch(in: string, range: range),
              let whole = Range(result.range, in: string) else { return nil }
        let groups = (0..<result.numberOfRanges).map { index -> String? in
            let nsRange = result.range(at: index)
            guard nsRange.location != NSNotFound, let r = Range(nsRange, in: string) else { return nil }
            return String(string[r])
        }
        return Match(groups: groups, range: whole)
    }

    func firstMatch(in string: String) -> [String?]? {
        firstMatchWithRange(in: string)?.groups
    }

    func replace(in string: String, with template: String) -> String {
        expression.stringByReplacingMatches(
            in: string,
            range: NSRange(string.startIndex..., in: string),
            withTemplate: NSRegularExpression.escapedTemplate(for: template)
        )
    }

    func split(_ string: String, maxSplits: Int = .max) -> [String] {
        var pieces: [String] = []
        var cursor = string.startIndex
        for match in allMatchesWithRanges(in: string).prefix(maxSplits) {
            pieces.append(String(string[cursor..<match.range.lowerBound]))
            cursor = match.range.upperBound
        }
        pieces.append(String(string[cursor...]))
        return pieces
    }
}
