import Foundation

nonisolated enum DatingRules {

    static let maxPhotos = 6
    static let minPhotos = 1
    static let maxAnswers = 3
    static let maxInterests = 10
    static let aboutLimit = 300
    static let answerLimit = 150
    static let commentLimit = 140
    static let dailyLikeLimit = 30
    static let ageRange = minAge...45
    static let undoWindow: TimeInterval = 8

    static var moscow: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow") ?? .current
        calendar.locale = Locale(identifier: "ru_RU")
        return calendar
    }

    static func age(birth: DatingBirthDate, now: Date, calendar: Calendar = moscow) -> Int {
        let today = calendar.dateComponents([.year, .month, .day], from: now)
        guard let year = today.year, let month = today.month, let day = today.day else { return 0 }
        var years = year - birth.year
        var birthdayMonth = birth.month
        var birthdayDay = birth.day
        if birth.month == 2, birth.day == 29, !isLeap(year) {
            birthdayMonth = 3
            birthdayDay = 1
        }
        if (month, day) < (birthdayMonth, birthdayDay) { years -= 1 }
        return max(0, years)
    }

    private static func isLeap(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }

    static let minAge = 18
    static let maxAge = ageRange.upperBound

    static func birthDateBounds(now: Date, calendar: Calendar = moscow) -> ClosedRange<Date> {
        let latest = calendar.date(byAdding: .year, value: -minAge, to: now) ?? now
        let older = calendar.date(byAdding: .year, value: -(maxAge + 1), to: now) ?? now
        let earliest = calendar.date(byAdding: .day, value: 1, to: older) ?? older
        return earliest...latest
    }

    enum Issue: Hashable, Sendable {
        case noModes
        case noBirthDate
        case noGender
        case noAudience
        case noPhotos
        case tooManyPhotos
        case tooManyAnswers
        case answerTooLong(promptID: String)
        case emptyAnswer(promptID: String)
        case tooManyInterests
        case aboutTooLong

        var message: String {
            switch self {
            case .noModes: return "Отметьте, что вы ищете."
            case .noBirthDate: return "Укажите дату рождения."
            case .noGender: return "Укажите, кто вы."
            case .noAudience: return "Укажите, кого показывать."
            case .noPhotos: return "Добавьте хотя бы одно фото."
            case .tooManyPhotos: return "Фото — не больше \(DatingRules.maxPhotos)."
            case .tooManyAnswers: return "Вопросов — не больше \(DatingRules.maxAnswers)."
            case .answerTooLong: return "Ответ — до \(DatingRules.answerLimit) знаков."
            case .emptyAnswer: return "Ответьте на выбранный вопрос или уберите его."
            case .tooManyInterests: return "Интересов — не больше \(DatingRules.maxInterests)."
            case .aboutTooLong: return "«О себе» — до \(DatingRules.aboutLimit) знаков."
            }
        }
    }

    static func needsGender(_ draft: DatingProfileDraft) -> Bool {
        draft.modes.contains(.relationship)
    }

    static func issues(_ draft: DatingProfileDraft) -> [Issue] {
        var issues: [Issue] = []
        if draft.modes.isEmpty { issues.append(.noModes) }
        if draft.birthDate == nil { issues.append(.noBirthDate) }
        if needsGender(draft) {
            if draft.gender == nil { issues.append(.noGender) }
            if draft.audience == nil { issues.append(.noAudience) }
        }
        if draft.photos.count < minPhotos { issues.append(.noPhotos) }
        if draft.photos.count > maxPhotos { issues.append(.tooManyPhotos) }
        if draft.answers.count > maxAnswers { issues.append(.tooManyAnswers) }
        for answer in draft.answers {
            let text = answer.answer.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { issues.append(.emptyAnswer(promptID: answer.promptID)) }
            if text.count > answerLimit { issues.append(.answerTooLong(promptID: answer.promptID)) }
        }
        if draft.interestIDs.count > maxInterests { issues.append(.tooManyInterests) }
        if draft.about.trimmingCharacters(in: .whitespacesAndNewlines).count > aboutLimit {
            issues.append(.aboutTooLong)
        }
        return issues
    }

    static func canPublish(_ draft: DatingProfileDraft) -> Bool {
        issues(draft).isEmpty
    }

    static func normalized(_ draft: DatingProfileDraft) -> DatingProfileDraft {
        var result = draft
        result.about = draft.about.trimmingCharacters(in: .whitespacesAndNewlines)
        result.answers = draft.answers.map {
            DatingPromptAnswer(promptID: $0.promptID, answer: $0.answer.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        result.modes = DatingMode.allCases.filter(draft.modes.contains)
        if !needsGender(draft) {
            result.gender = nil
            result.audience = nil
        }
        return result
    }

    struct Candidate: Hashable, Sendable {
        var profile: DatingProfile
        var gender: DatingGender?
        var audience: DatingAudience?
        var groupID: String?
        var hidesFromClassmates: Bool
        var isPaused: Bool = false
    }

    static func compatible(_ viewer: Candidate, _ other: Candidate, in mode: DatingMode) -> Bool {
        guard viewer.profile.modes.contains(mode), other.profile.modes.contains(mode) else { return false }
        guard mode == .relationship else { return true }
        guard let viewerAudience = viewer.audience, let otherAudience = other.audience else { return false }
        return viewerAudience.accepts(other.gender) && otherAudience.accepts(viewer.gender)
    }

    static func hiddenAsClassmates(_ viewer: Candidate, _ other: Candidate) -> Bool {
        guard let viewerGroup = viewer.groupID, let otherGroup = other.groupID, viewerGroup == otherGroup else {
            return false
        }
        return viewer.hidesFromClassmates || other.hidesFromClassmates
    }

    static func matches(_ profile: DatingProfile, _ filters: DatingFilters) -> Bool {
        guard (filters.ageMin...max(filters.ageMin, filters.ageMax)).contains(profile.age) else { return false }
        if filters.verifiedOnly, !profile.isVerifiedStudent { return false }
        if !filters.courses.isEmpty {
            guard let course = profile.academic?.course, filters.courses.contains(course) else { return false }
        }
        return true
    }

    static func isVisible(
        _ other: Candidate,
        to viewer: Candidate,
        mode: DatingMode?,
        filters: DatingFilters
    ) -> Bool {
        guard other.profile.id != viewer.profile.id, !other.isPaused else { return false }
        guard !hiddenAsClassmates(viewer, other) else { return false }
        let modes = mode.map { [$0] } ?? viewer.profile.modes
        guard modes.contains(where: { compatible(viewer, other, in: $0) }) else { return false }
        return matches(other.profile, filters)
    }

    static func sharedMode(_ viewer: Candidate, _ other: Candidate, preferred: DatingMode?) -> DatingMode? {
        if let preferred, compatible(viewer, other, in: preferred) { return preferred }
        return DatingMode.allCases.first { compatible(viewer, other, in: $0) }
    }

    static func dayStart(_ now: Date, calendar: Calendar = moscow) -> Date {
        calendar.startOfDay(for: now)
    }

    static func nextReset(after now: Date, calendar: Calendar = moscow) -> Date {
        calendar.date(byAdding: .day, value: 1, to: dayStart(now, calendar: calendar)) ?? now
    }

    static func quota(likesSentAt: [Date], now: Date, limit: Int = dailyLikeLimit, calendar: Calendar = moscow) -> DatingQuota {
        let start = dayStart(now, calendar: calendar)
        let used = likesSentAt.filter { $0 >= start && $0 <= now }.count
        return DatingQuota(limit: limit, remaining: max(0, limit - used), resetsAt: nextReset(after: now, calendar: calendar))
    }

    enum CardBlock: Hashable, Sendable {
        case hero
        case facts
        case prompt(index: Int)
        case photo(index: Int)
        case about
    }

    static func cardBlocks(photoCount: Int, answerCount: Int, hasAbout: Bool, hasFacts: Bool) -> [CardBlock] {
        var blocks: [CardBlock] = [.hero]
        if hasFacts { blocks.append(.facts) }
        let aboutAfterPhoto = photoCount >= 2
        if hasAbout, !aboutAfterPhoto { blocks.append(.about) }

        var photos = Array(1..<max(1, photoCount))
        var prompts = Array(0..<answerCount)
        var takePrompt = true
        while !photos.isEmpty || !prompts.isEmpty {
            if takePrompt, !prompts.isEmpty {
                blocks.append(.prompt(index: prompts.removeFirst()))
            } else if !photos.isEmpty {
                let index = photos.removeFirst()
                blocks.append(.photo(index: index))
                if index == 1, hasAbout { blocks.append(.about) }
            } else {
                blocks.append(.prompt(index: prompts.removeFirst()))
            }
            takePrompt.toggle()
        }
        return blocks
    }
}
