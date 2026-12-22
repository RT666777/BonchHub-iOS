import Foundation

nonisolated enum AwardTier: Int, CaseIterable, Comparable, Hashable, Sendable {
    case common = 0
    case special = 1
    case legendary = 2

    static func < (lhs: AwardTier, rhs: AwardTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var title: String {
        switch self {
        case .common: "Обычная"
        case .special: "Особая"
        case .legendary: "Легендарная"
        }
    }

    var wireValue: String {
        switch self {
        case .common: "common"
        case .special: "special"
        case .legendary: "legendary"
        }
    }

    init?(wireValue: String) {
        guard let tier = Self.allCases.first(where: { $0.wireValue == wireValue }) else { return nil }
        self = tier
    }

    var pluralTitle: String {
        switch self {
        case .common: "Обычные"
        case .special: "Особые"
        case .legendary: "Легендарные"
        }
    }
}

nonisolated struct AwardBackdrop: Hashable, Sendable {
    let centerColor: UInt32
    let edgeColor: UInt32
    let patternColor: UInt32
    let patternSymbol: String
}

nonisolated enum AwardBackdropStyle: Hashable, Sendable {
    case neutral
    case shared(AwardBackdrop)
    case random

    var sharedBackdrop: AwardBackdrop? {
        if case .shared(let backdrop) = self { return backdrop }
        return nil
    }
}

nonisolated struct AwardSticker: Hashable, Sendable {
    let id: String
    let path: String
    let byteSize: Int
    let frameRate: Int
    let frameCount: Int
}

nonisolated struct Award: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let summary: String
    let tier: AwardTier
    let sticker: AwardSticker
    let backdropStyle: AwardBackdropStyle
    let editionSize: Int?
    let holdersCount: Int
}

nonisolated struct AwardReason: Hashable, Sendable {
    nonisolated enum Kind: Hashable, Sendable {
        case suggestion
        case bugReport
        case season
        case event

        var wireValue: String {
            switch self {
            case .suggestion: "suggestion"
            case .bugReport: "bugReport"
            case .season: "season"
            case .event: "event"
            }
        }

        static let allCases: [Kind] = [.suggestion, .bugReport, .season, .event]

        init?(wireValue: String) {
            guard let kind = Self.allCases.first(where: { $0.wireValue == wireValue }) else { return nil }
            self = kind
        }
    }

    let kind: Kind
    let title: String
}

nonisolated struct AwardGrant: Hashable, Sendable {
    let id: Int
    let date: Date
    let reason: AwardReason?
}

nonisolated struct UserAward: Identifiable, Hashable, Sendable {
    static let defaultPinLimit = 6

    let id: Int
    let award: Award
    let backdrop: AwardBackdrop?
    let grants: [AwardGrant]
    let serialNumber: Int?
    var pinnedAt: Date?
    var isHidden: Bool

    var cardSticker: AwardCardPlacement? = nil

    var isPinned: Bool { pinnedAt != nil }
    var grantCount: Int { grants.count }
    var lastGrantedAt: Date { grants.first?.date ?? .distantPast }
}

nonisolated struct AwardCardPlacement: Hashable, Sendable {
    static let defaultLimit = 6
    static let sizeRange: ClosedRange<Double> = 0.08...0.5

    var x: Double
    var y: Double
    var size: Double
    var rotation: Double
    var z: Int
}

nonisolated struct AwardsProfile: Hashable, Sendable {
    let awards: [UserAward]
    let pinLimit: Int
    var cardStickerLimit: Int = AwardCardPlacement.defaultLimit
}

nonisolated struct AwardsSubject: Hashable, Sendable {
    nonisolated enum Audience: Hashable, Sendable {
        case owner
        case visitor
    }

    let userId: String
    let audience: Audience
}

extension Array where Element == UserAward {
    nonisolated func sortedForDisplay() -> [UserAward] {
        sorted { lhs, rhs in
            switch (lhs.pinnedAt, rhs.pinnedAt) {
            case let (left?, right?):
                return left < right
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                break
            }
            if lhs.award.tier != rhs.award.tier {
                return lhs.award.tier > rhs.award.tier
            }
            if lhs.lastGrantedAt != rhs.lastGrantedAt {
                return lhs.lastGrantedAt > rhs.lastGrantedAt
            }
            if lhs.award.id != rhs.award.id {
                return lhs.award.id < rhs.award.id
            }
            return lhs.id < rhs.id
        }
    }

    nonisolated func copyCount(of awardId: String) -> Int {
        reduce(0) { $0 + ($1.award.id == awardId ? 1 : 0) }
    }

    nonisolated func cardStickers() -> [UserAward] {
        filter { $0.cardSticker != nil && !$0.isHidden }
            .sorted { ($0.cardSticker?.z ?? 0, $0.id) < ($1.cardSticker?.z ?? 0, $1.id) }
    }

    nonisolated func visible(to audience: AwardsSubject.Audience) -> [UserAward] {
        switch audience {
        case .owner: self
        case .visitor: filter { !$0.isHidden }
        }
    }
}
