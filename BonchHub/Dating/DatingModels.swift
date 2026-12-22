import Foundation

nonisolated enum DatingMode: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case relationship
    case friendship
    case study

    var id: String { rawValue }

    var title: String {
        switch self {
        case .relationship: return "Отношения"
        case .friendship: return "Дружба"
        case .study: return "Учёба"
        }
    }

    var lookingFor: String {
        switch self {
        case .relationship: return "Отношения"
        case .friendship: return "Дружбу"
        case .study: return "Компанию по учёбе"
        }
    }

    var subtitle: String {
        switch self {
        case .relationship: return "Если кто-то понравится"
        case .friendship: return "С кем ходить на пары, обедать и гулять"
        case .study: return "Готовиться вместе и делать проекты"
        }
    }

    var systemImage: String {
        switch self {
        case .relationship: return "heart"
        case .friendship: return "figure.2"
        case .study: return "books.vertical"
        }
    }
}

nonisolated enum DatingGender: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case male
    case female

    var id: String { rawValue }

    var title: String {
        switch self {
        case .male: return "Парень"
        case .female: return "Девушка"
        }
    }
}

nonisolated enum DatingAudience: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case men
    case women
    case everyone

    var id: String { rawValue }

    var title: String {
        switch self {
        case .men: return "Парней"
        case .women: return "Девушек"
        case .everyone: return "Всех"
        }
    }

    func accepts(_ gender: DatingGender?) -> Bool {
        switch self {
        case .everyone: return true
        case .men: return gender == .male
        case .women: return gender == .female
        }
    }
}

nonisolated struct DatingBirthDate: Codable, Hashable, Sendable {
    var year: Int
    var month: Int
    var day: Int
}

nonisolated struct DatingPhoto: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let url: URL
}

nonisolated struct DatingPrompt: Hashable, Identifiable, Sendable {
    let id: String
    let text: String
}

nonisolated struct DatingPromptAnswer: Codable, Hashable, Identifiable, Sendable {
    let promptID: String
    var answer: String

    var id: String { promptID }
}

nonisolated struct DatingInterest: Hashable, Identifiable, Sendable {
    let id: String
    let title: String
    let emoji: String
}

nonisolated struct DatingAcademic: Codable, Hashable, Sendable {
    var faculty: String?
    var course: Int?

    var isEmpty: Bool { faculty == nil && course == nil }

    var line: String? {
        let parts = [faculty, course.map { "\($0) курс" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

nonisolated struct DatingProfile: Codable, Hashable, Identifiable, Sendable {
    let id: String
    var firstName: String
    var age: Int
    var modes: [DatingMode]
    var photos: [DatingPhoto]
    var about: String
    var answers: [DatingPromptAnswer]
    var interestIDs: [String]
    var academic: DatingAcademic?
    var isVerifiedStudent: Bool

    var mainPhoto: DatingPhoto? { photos.first }
}

nonisolated struct DatingProfileDraft: Codable, Hashable, Sendable {
    var modes: [DatingMode] = []
    var birthDate: DatingBirthDate?
    var gender: DatingGender?
    var audience: DatingAudience?
    var photos: [DatingPhoto] = []
    var answers: [DatingPromptAnswer] = []
    var interestIDs: [String] = []
    var about: String = ""
    var showsAcademic: Bool = true
    var hidesFromClassmates: Bool = false
}

nonisolated enum DatingProfileStatus: Codable, Hashable, Sendable {
    case active
    case paused
    case hiddenByModeration(reason: String)
}

nonisolated struct DatingOwnProfile: Codable, Hashable, Sendable {
    let userID: String
    var firstName: String
    var content: DatingProfileDraft
    var status: DatingProfileStatus
    var academic: DatingAcademic?
    var isVerifiedStudent: Bool
    var createdAt: Date
}

nonisolated enum DatingLikeTarget: Codable, Hashable, Sendable {
    case photo(id: String)
    case prompt(id: String)
}

nonisolated struct DatingIncomingLike: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let profile: DatingProfile
    let target: DatingLikeTarget
    let comment: String?
    let mode: DatingMode
    let createdAt: Date
    var isNew: Bool
}

nonisolated struct DatingMatch: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let profile: DatingProfile
    let target: DatingLikeTarget
    let startedByMe: Bool
    let comment: String?
    let mode: DatingMode
    let peerUserID: String
    let createdAt: Date
}

nonisolated struct DatingSentLike: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let profile: DatingProfile
    let target: DatingLikeTarget
    let comment: String?
    let mode: DatingMode
    let createdAt: Date
}

nonisolated struct DatingFilters: Codable, Hashable, Sendable {
    var mode: DatingMode?
    var ageMin: Int = DatingRules.ageRange.lowerBound
    var ageMax: Int = DatingRules.ageRange.upperBound
    var verifiedOnly: Bool = false
    var courses: Set<Int> = []

    static let `default` = DatingFilters()

    var isDefault: Bool { self == .default }
}

nonisolated struct DatingQuota: Codable, Hashable, Sendable {
    let limit: Int
    let remaining: Int
    let resetsAt: Date

    var isExhausted: Bool { remaining <= 0 }
}

nonisolated struct DatingDeckPage: Sendable {
    let profiles: [DatingProfile]
    let nextCursor: String?
    let quota: DatingQuota
    let hasSkipped: Bool
}

nonisolated enum DatingLikeResult: Sendable {
    case sent(DatingQuota)
    case matched(DatingMatch, DatingQuota)

    var quota: DatingQuota {
        switch self {
        case let .sent(quota), let .matched(_, quota): return quota
        }
    }
}

nonisolated struct DatingLikesPage: Sendable {
    let likes: [DatingIncomingLike]
    let nextCursor: String?
}
