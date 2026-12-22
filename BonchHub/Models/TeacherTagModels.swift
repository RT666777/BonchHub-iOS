import Foundation

nonisolated enum TeacherTagCategory: String, Codable, Sendable, CaseIterable {
    case attendance
    case assignments
    case assessment
    case classroom
    case custom

    var title: String {
        switch self {
        case .attendance: "Посещаемость"
        case .assignments: "Задания"
        case .assessment: "Зачёт и экзамен"
        case .classroom: "На паре"
        case .custom: "Свои"
        }
    }

    var systemImage: String {
        switch self {
        case .attendance: "checklist"
        case .assignments: "doc.text"
        case .assessment: "graduationcap"
        case .classroom: "studentdesk"
        case .custom: "tag"
        }
    }
}

nonisolated struct TeacherTag: Codable, Sendable, Hashable, Identifiable {
    enum Visibility: String, Codable, Sendable {
        case `public`
        case pendingReview
    }

    let id: String
    let title: String
    let category: TeacherTagCategory
    let visibility: Visibility
    var splitsByLessonKind = false

    var isPendingReview: Bool { visibility == .pendingReview }
}

nonisolated enum TeacherTagVote: String, Codable, Sendable {
    case agree
    case disagree
}

nonisolated enum TeacherTagLessonKind: String, Codable, Sendable, CaseIterable, Hashable {
    case lecture
    case practice

    var title: String {
        switch self {
        case .lecture: "Лекции"
        case .practice: "Практики"
        }
    }

    var locative: String {
        switch self {
        case .lecture: "на лекциях"
        case .practice: "на практиках"
        }
    }
}

nonisolated struct TeacherTagSplitVote: Sendable, Hashable, Codable {
    var lecture: TeacherTagVote?
    var practice: TeacherTagVote?

    static func both(_ vote: TeacherTagVote) -> TeacherTagSplitVote {
        TeacherTagSplitVote(lecture: vote, practice: vote)
    }

    var isEmpty: Bool { lecture == nil && practice == nil }
    var isUndivided: Bool { lecture == practice }

    subscript(kind: TeacherTagLessonKind) -> TeacherTagVote? {
        get {
            switch kind {
            case .lecture: lecture
            case .practice: practice
            }
        }
        set {
            switch kind {
            case .lecture: lecture = newValue
            case .practice: practice = newValue
            }
        }
    }

    var undivided: TeacherTagVote? {
        if lecture == practice { return lecture }
        if lecture == .agree || practice == .agree { return .agree }
        return lecture ?? practice
    }

    func has(_ vote: TeacherTagVote) -> Bool {
        lecture == vote || practice == vote
    }

    func vote(in lens: TeacherTagLessonKind?) -> TeacherTagVote? {
        lens.map { self[$0] } ?? undivided
    }

    func setting(_ vote: TeacherTagVote?, in lens: TeacherTagLessonKind?) -> TeacherTagSplitVote {
        var result = self
        if let lens {
            result[lens] = vote
        } else {
            result.lecture = vote
            result.practice = vote
        }
        return result
    }
}

nonisolated struct TeacherTagCounts: Sendable, Hashable {
    var agree: Int
    var disagree: Int

    static let zero = TeacherTagCounts(agree: 0, disagree: 0)
}

nonisolated enum TeacherTagReportReason: String, Codable, Sendable, CaseIterable {
    case offensive
    case personalData
    case notAboutClasses
    case spam

    var title: String {
        switch self {
        case .offensive: "Оскорбительный"
        case .personalData: "Личные данные"
        case .notAboutClasses: "Не о том, как проходят пары"
        case .spam: "Бессмыслица или реклама"
        }
    }
}

nonisolated struct TeacherTagEntry: Sendable, Hashable, Identifiable {
    let tag: TeacherTag
    var totals: TeacherTagCounts
    var countsByKind: [TeacherTagLessonKind: TeacherTagCounts] = [:]
    var vote: TeacherTagSplitVote?
    var isAuthoredByMe = false
    var lens: TeacherTagLessonKind?

    init(
        tag: TeacherTag,
        totals: TeacherTagCounts,
        countsByKind: [TeacherTagLessonKind: TeacherTagCounts] = [:],
        vote: TeacherTagSplitVote?,
        isAuthoredByMe: Bool = false
    ) {
        self.tag = tag
        self.totals = totals
        self.countsByKind = countsByKind
        self.vote = vote.flatMap { $0.isEmpty ? nil : $0 }
        self.isAuthoredByMe = isAuthoredByMe
    }

    init(
        tag: TeacherTag,
        agreeCount: Int,
        disagreeCount: Int,
        myVote: TeacherTagVote?,
        isAuthoredByMe: Bool = false
    ) {
        self.init(
            tag: tag,
            totals: TeacherTagCounts(agree: agreeCount, disagree: disagreeCount),
            vote: myVote.map(TeacherTagSplitVote.both),
            isAuthoredByMe: isAuthoredByMe
        )
    }

    var id: String { tag.id }

    var effectiveLens: TeacherTagLessonKind? {
        tag.splitsByLessonKind ? lens : nil
    }

    func viewed(in lens: TeacherTagLessonKind?) -> TeacherTagEntry {
        var copy = self
        copy.lens = lens
        return copy
    }

    var counts: TeacherTagCounts {
        guard let lens = effectiveLens else { return totals }
        return countsByKind[lens] ?? .zero
    }

    var agreeCount: Int { counts.agree }
    var disagreeCount: Int { counts.disagree }
    var myVote: TeacherTagVote? { vote?.vote(in: effectiveLens) }

    var isVotedByMe: Bool { myVote == .agree }
    var isDisagreedByMe: Bool { myVote == .disagree }

    func voteSetting(_ vote: TeacherTagVote?) -> TeacherTagSplitVote? {
        let result = (self.vote ?? TeacherTagSplitVote()).setting(vote, in: effectiveLens)
        return result.isEmpty ? nil : result
    }

    var isReportable: Bool {
        tag.category == .custom && !tag.isPendingReview && !isAuthoredByMe
    }

    var score: Int { agreeCount - disagreeCount }

    var isListed: Bool { agreeCount > 0 || myVote != nil }

    mutating func replaceVote(with newVote: TeacherTagSplitVote?) {
        apply(vote, sign: -1)
        apply(newVote, sign: 1)
        vote = newVote.flatMap { $0.isEmpty ? nil : $0 }
    }

    private mutating func apply(_ vote: TeacherTagSplitVote?, sign: Int) {
        guard let vote else { return }

        func add(_ value: TeacherTagVote?, to counts: inout TeacherTagCounts) {
            switch value {
            case .agree: counts.agree = max(0, counts.agree + sign)
            case .disagree: counts.disagree = max(0, counts.disagree + sign)
            case nil: break
            }
        }

        let splits = tag.splitsByLessonKind
        if vote.isUndivided {
            add(vote.lecture, to: &totals)
            if splits {
                for kind in TeacherTagLessonKind.allCases {
                    add(vote.lecture, to: &countsByKind[kind, default: .zero])
                }
            }
        } else {
            for kind in TeacherTagLessonKind.allCases {
                add(vote[kind], to: &totals)
                if splits { add(vote[kind], to: &countsByKind[kind, default: .zero]) }
            }
        }
    }
}

nonisolated struct TeacherTagLimits: Sendable, Equatable {
    var maxAgree: Int
    var maxDisagree: Int
    var maxCustomTags: Int

    static let standard = TeacherTagLimits(maxAgree: 6, maxDisagree: 6, maxCustomTags: 2)
}

nonisolated enum TeacherTagLimitReached: Sendable, Equatable {
    case agree(Int)
    case disagree(Int)
    case customTags(Int)

    var title: String {
        switch self {
        case .agree(let limit): "Не больше \(Self.tags(limit))"
        case .disagree(let limit): "Оспорить — не больше \(Self.tags(limit))"
        case .customTags(let limit): "Своих — не больше \(Self.tags(limit))"
        }
    }

    var message: String {
        switch self {
        case .agree:
            "У одного преподавателя можно отметить только главное. Снимите отметку с другого тега, чтобы отметить этот."
        case .disagree:
            "Снимите «Это не так» с другого тега этого преподавателя."
        case .customTags:
            "Свои теги у одного преподавателя — только самое важное. Удалите свой тег на проверке, чтобы предложить другой."
        }
    }

    private static func tags(_ count: Int) -> String {
        RussianPlural.counted(count, "тега", "тегов", "тегов")
    }
}

nonisolated struct TeacherTagsSnapshot: Sendable, Equatable {
    var entries: [TeacherTagEntry]
    var limits = TeacherTagLimits.standard
    var lessonKinds: Set<TeacherTagLessonKind> = []

    var splitsByLessonKind: Bool {
        lessonKinds.count == TeacherTagLessonKind.allCases.count
    }

    func lens(preferring kind: TeacherTagLessonKind?) -> TeacherTagLessonKind? {
        splitsByLessonKind ? kind : nil
    }

    var myVotes: [String: TeacherTagSplitVote] {
        Dictionary(uniqueKeysWithValues: entries.compactMap { entry in entry.vote.map { (entry.id, $0) } })
    }

    var myPendingTagCount: Int {
        entries.lazy.filter { $0.tag.isPendingReview && $0.vote?.has(.agree) == true }.count
    }

    var myAgreeCount: Int { entries.lazy.filter { $0.vote?.has(.agree) == true }.count }
    var myDisagreeCount: Int { entries.lazy.filter { $0.vote?.has(.disagree) == true }.count }
    var myCustomTagCount: Int { entries.lazy.filter(\.isAuthoredByMe).count }

    func limitReached(
        setting vote: TeacherTagVote?,
        tagID: String,
        in lens: TeacherTagLessonKind? = nil
    ) -> TeacherTagLimitReached? {
        guard let entry = entries.first(where: { $0.id == tagID })?.viewed(in: lens),
              entry.myVote != vote else { return nil }
        let before = entry.vote
        let after = entry.voteSetting(vote)

        if after?.has(.agree) == true, before?.has(.agree) != true, myAgreeCount >= limits.maxAgree {
            return .agree(limits.maxAgree)
        }
        if after?.has(.disagree) == true, before?.has(.disagree) != true, myDisagreeCount >= limits.maxDisagree {
            return .disagree(limits.maxDisagree)
        }
        return nil
    }
}

nonisolated struct TeacherTagVotesUpdate: Sendable, Equatable {
    var votes: [String: TeacherTagSplitVote]
    var newCustomTitles: [String]
}

nonisolated struct TeacherTagAgreement: Sendable, Hashable {
    let tagID: String
    let kind: TeacherTagLessonKind

    static func both(_ tagID: String) -> [TeacherTagAgreement] {
        TeacherTagLessonKind.allCases.map { TeacherTagAgreement(tagID: tagID, kind: $0) }
    }
}

extension TeacherTagsSnapshot {
    var myAgreements: Set<TeacherTagAgreement> {
        Set(entries.flatMap { entry -> [TeacherTagAgreement] in
            guard let vote = entry.vote else { return [] }
            return TeacherTagLessonKind.allCases
                .filter { vote[$0] == .agree }
                .map { TeacherTagAgreement(tagID: entry.id, kind: $0) }
        })
    }

    func votes(afterSelecting agreements: Set<TeacherTagAgreement>) -> [String: TeacherTagSplitVote] {
        var result: [String: TeacherTagSplitVote] = [:]
        for entry in entries {
            var vote = entry.vote ?? TeacherTagSplitVote()
            for kind in TeacherTagLessonKind.allCases {
                if agreements.contains(TeacherTagAgreement(tagID: entry.id, kind: kind)) {
                    vote[kind] = .agree
                } else if vote[kind] == .agree {
                    vote[kind] = nil
                }
            }
            if !entry.tag.splitsByLessonKind, !vote.isUndivided {
                vote = vote.undivided.map(TeacherTagSplitVote.both) ?? TeacherTagSplitVote()
            }
            if !vote.isEmpty { result[entry.id] = vote }
        }
        return result
    }
}

nonisolated enum TeacherTagCatalog {
    static let presets: [TeacherTag] = [
        preset("attendance.in_person", "Отмечает лично", .attendance, splits: true),
        preset("attendance.roll_call", "Делает перекличку", .attendance, splits: true),
        preset("attendance.sign_sheet", "Лист на подпись", .attendance, splits: true),
        preset("attendance.no_check", "Не отмечает", .attendance, splits: true),
        preset("attendance.affects_grade", "Пропуски влияют на балл", .attendance, splits: true),

        preset("assignments.checks_homework", "Проверяет ДЗ", .assignments, splits: true),
        preset("assignments.pop_quizzes", "Внезапные контрольные", .assignments, splits: true),
        preset("assignments.accepts_late", "Принимает долги", .assignments),
        preset("assignments.strict_deadlines", "Строгие дедлайны", .assignments),
        preset("assignments.in_lk", "Задания в ЛК", .assignments),

        preset("assessment.auto_pass", "Автомат за работу", .assessment),
        preset("assessment.by_tickets", "Спрашивает по билетам", .assessment),
        preset("assessment.written_exam", "Экзамен письменно", .assessment),
        preset("assessment.retakes", "Можно пересдать", .assessment),

        preset("classroom.laptops", "Можно с ноутбуком", .classroom, splits: true),
        preset("classroom.shares_materials", "Выкладывает материалы", .classroom),
        preset("classroom.starts_late", "Начинает позже", .classroom, splits: true),
        preset("classroom.ends_early", "Отпускает раньше", .classroom, splits: true),
    ]

    static func customTagID(forTitle title: String) -> String {
        "custom." + TeacherTagTitle.key(title)
    }

    private static func preset(
        _ id: String,
        _ title: String,
        _ category: TeacherTagCategory,
        splits: Bool = false
    ) -> TeacherTag {
        TeacherTag(id: id, title: title, category: category, visibility: .public, splitsByLessonKind: splits)
    }
}

nonisolated enum TeacherTagTitle {
    static let maxLength = 24
    static let minLength = 2
    static let counterThreshold = 16

    enum Problem: Error, Equatable, Sendable {
        case tooShort
        case tooLong
        case noLetters
        case unsupportedCharacters

        var message: String {
            switch self {
            case .tooShort: "Слишком коротко"
            case .tooLong: "Не длиннее \(TeacherTagTitle.maxLength) символов"
            case .noLetters: "Нужны буквы"
            case .unsupportedCharacters: "Только буквы, цифры и знаки препинания"
            }
        }
    }

    private static let allowedCharacters: CharacterSet = {
        var set = CharacterSet.letters
        set.formUnion(.decimalDigits)
        set.formUnion(.whitespaces)
        set.formUnion(CharacterSet(charactersIn: "-–—,.:;!?()«»\"'/+%№"))
        return set
    }()

    static func cleaned(_ raw: String) -> String {
        raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func validate(_ raw: String) -> Result<String, Problem> {
        let title = cleaned(raw)

        if title.count < minLength { return .failure(.tooShort) }
        if title.count > maxLength { return .failure(.tooLong) }
        if !title.unicodeScalars.allSatisfy(allowedCharacters.contains) {
            return .failure(.unsupportedCharacters)
        }
        if !title.unicodeScalars.contains(where: CharacterSet.letters.contains) {
            return .failure(.noLetters)
        }

        return .success(title.prefix(1).uppercased() + title.dropFirst())
    }

    static func key(_ title: String) -> String {
        words(title).joined()
    }

    static func words(_ title: String) -> [String] {
        title
            .lowercased()
            .replacingOccurrences(of: "ё", with: "е")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }
}

nonisolated enum TeacherTagMatcher {
    struct Result: Equatable, Sendable {
        var matches: [TeacherTag]
        var exactMatch: TeacherTag?
    }

    static let resultLimit = 8

    static func search(_ query: String, in tags: [TeacherTag]) -> Result {
        let queryWords = TeacherTagTitle.words(query)
        let queryKey = queryWords.joined()
        guard !queryKey.isEmpty else { return Result(matches: [], exactMatch: nil) }

        var exactMatch: TeacherTag?
        var ranked: [(rank: Int, index: Int, tag: TeacherTag)] = []

        for (index, tag) in tags.enumerated() {
            let titleWords = TeacherTagTitle.words(tag.title)
            let titleKey = titleWords.joined()

            if titleKey == queryKey {
                exactMatch = exactMatch ?? tag
                ranked.append((0, index, tag))
                continue
            }

            let everyWordPrefixes = queryWords.allSatisfy { word in
                titleWords.contains { $0.hasPrefix(word) }
            }

            if everyWordPrefixes {
                let startsWithQuery = titleWords.first?.hasPrefix(queryWords[0]) == true
                ranked.append((startsWithQuery ? 1 : 2, index, tag))
            } else if queryKey.count >= 4, titleKey.contains(queryKey) {
                ranked.append((3, index, tag))
            }
        }

        let matches = ranked
            .sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }
            .prefix(resultLimit)
            .map(\.tag)

        return Result(matches: Array(matches), exactMatch: exactMatch)
    }
}

nonisolated struct TeacherTagsBoard: Equatable, Sendable {
    static let prominentLimit = 6

    private struct Arrangement: Equatable, Sendable {
        var order: [String] = []
        var prominentIDs: [String] = []
        var listedIDs: Set<String> = []
    }

    private(set) var snapshot: TeacherTagsSnapshot
    private var arrangements: [TeacherTagLessonKind?: Arrangement] = [:]

    init(snapshot: TeacherTagsSnapshot) {
        self.snapshot = snapshot
        rearrange()
    }

    func lens(preferring kind: TeacherTagLessonKind?) -> TeacherTagLessonKind? {
        snapshot.lens(preferring: kind)
    }

    func entries(in lens: TeacherTagLessonKind? = nil) -> [TeacherTagEntry] {
        let arrangement = arrangements[lens] ?? Arrangement()
        let byID = Dictionary(uniqueKeysWithValues: snapshot.entries.map { ($0.id, $0.viewed(in: lens)) })
        let ordered = arrangement.order.compactMap { byID[$0] }
        let known = Set(arrangement.order)
        return ordered + snapshot.entries.filter { !known.contains($0.id) }.map { $0.viewed(in: lens) }
    }

    func listedEntries(in lens: TeacherTagLessonKind? = nil) -> [TeacherTagEntry] {
        let listedIDs = arrangements[lens]?.listedIDs ?? []
        return entries(in: lens).filter { $0.isListed || listedIDs.contains($0.id) }
    }

    func prominentEntries(in lens: TeacherTagLessonKind? = nil) -> [TeacherTagEntry] {
        let byID = Dictionary(uniqueKeysWithValues: snapshot.entries.map { ($0.id, $0) })
        return (arrangements[lens]?.prominentIDs ?? []).compactMap { byID[$0]?.viewed(in: lens) }
    }

    func hasMoreThanProminent(in lens: TeacherTagLessonKind? = nil) -> Bool {
        let prominent = Set(arrangements[lens]?.prominentIDs ?? [])
        return listedEntries(in: lens).contains { !prominent.contains($0.id) }
    }

    mutating func replaceSnapshot(_ snapshot: TeacherTagsSnapshot, rearranging: Bool) {
        self.snapshot = snapshot
        if rearranging { rearrange() }
    }

    mutating func setMyVote(_ vote: TeacherTagVote?, tagID: String, in lens: TeacherTagLessonKind? = nil) {
        guard let index = snapshot.entries.firstIndex(where: { $0.id == tagID }) else { return }
        let newVote = snapshot.entries[index].viewed(in: lens).voteSetting(vote)
        snapshot.entries[index].replaceVote(with: newVote)
    }

    mutating func removeEntry(tagID: String) {
        snapshot.entries.removeAll { $0.id == tagID }
    }

    private mutating func rearrange() {
        var result: [TeacherTagLessonKind?: Arrangement] = [:]
        for lens in [nil] + TeacherTagLessonKind.allCases.map(Optional.some) {
            result[lens] = Self.arrangement(of: snapshot.entries.map { $0.viewed(in: lens) })
        }
        arrangements = result
    }

    private static func arrangement(of entries: [TeacherTagEntry]) -> Arrangement {
        let sorted = entries.enumerated()
            .sorted { lhs, rhs in
                if lhs.element.score != rhs.element.score {
                    return lhs.element.score > rhs.element.score
                }
                if lhs.element.agreeCount != rhs.element.agreeCount {
                    return lhs.element.agreeCount > rhs.element.agreeCount
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)

        return Arrangement(
            order: sorted.map(\.id),
            prominentIDs: sorted
                .filter { $0.isVotedByMe || $0.score > 0 }
                .prefix(prominentLimit)
                .map(\.id),
            listedIDs: Set(sorted.lazy.filter(\.isListed).map(\.id))
        )
    }
}
