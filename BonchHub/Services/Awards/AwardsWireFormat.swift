import Foundation

nonisolated struct AwardsProfileDTO: Decodable, Sendable {
    let pinLimit: Int
    let cardStickerLimit: Int?
    let awards: [UserAwardDTO]

    var profile: AwardsProfile {
        AwardsProfile(
            awards: awards.compactMap(\.userAward),
            pinLimit: pinLimit,
            cardStickerLimit: cardStickerLimit ?? AwardCardPlacement.defaultLimit
        )
    }
}

nonisolated struct AwardCardPlacementDTO: Codable, Sendable {
    let x: Double
    let y: Double
    let size: Double
    let rotation: Double
    let z: Int

    var placement: AwardCardPlacement? {
        guard x.isFinite, y.isFinite, size.isFinite, rotation.isFinite else { return nil }
        return AwardCardPlacement(
            x: min(1, max(0, x)),
            y: min(1, max(0, y)),
            size: min(AwardCardPlacement.sizeRange.upperBound, max(AwardCardPlacement.sizeRange.lowerBound, size)),
            rotation: rotation,
            z: z
        )
    }
}

nonisolated struct AwardCardStickersBody: Encodable, Sendable {
    struct Item: Encodable, Sendable {
        let userAwardId: Int
        let x: Double
        let y: Double
        let size: Double
        let rotation: Double
    }

    let stickers: [Item]
}

nonisolated struct AwardOwnerChangeDTO: Decodable, Sendable {
    let pinLimit: Int
    let award: UserAwardDTO
}

nonisolated struct UserAwardDTO: Decodable, Sendable {
    let id: Int
    let award: AwardDTO
    let backdrop: AwardBackdropDTO?
    let serialNumber: Int?
    let pinnedAt: Double?
    let isHidden: Bool?
    let grants: [AwardGrantDTO]
    let cardSticker: AwardCardPlacementDTO?

    var userAward: UserAward? {
        guard let award = award.award else { return nil }
        let grants = grants
            .map(\.grant)
            .sorted { $0.date > $1.date }
        guard !grants.isEmpty else { return nil }
        return UserAward(
            id: id,
            award: award,
            backdrop: award.tier == .common ? nil : (backdrop?.backdrop ?? award.backdropStyle.sharedBackdrop),
            grants: grants,
            serialNumber: serialNumber,
            pinnedAt: pinnedAt.map(Date.init(timeIntervalSince1970:)),
            isHidden: isHidden ?? false,
            cardSticker: cardSticker?.placement
        )
    }
}

nonisolated struct AwardDTO: Decodable, Sendable {
    let id: String
    let title: String
    let summary: String
    let tier: String
    let sticker: AwardStickerDTO
    let backdrop: AwardBackdropDTO?
    let randomBackdrop: Bool?
    let editionSize: Int?
    let holdersCount: Int

    var award: Award? {
        guard let tier = AwardTier(wireValue: tier) else { return nil }
        return Award(
            id: id,
            title: title,
            summary: summary,
            tier: tier,
            sticker: sticker.sticker,
            backdropStyle: AwardBackdropStyle(tier: tier, backdrop: backdrop?.backdrop, isRandom: randomBackdrop ?? false),
            editionSize: editionSize,
            holdersCount: holdersCount
        )
    }
}

extension AwardBackdropStyle {
    nonisolated init(tier: AwardTier, backdrop: AwardBackdrop?, isRandom: Bool) {
        if tier == .common {
            self = .neutral
        } else if isRandom {
            self = .random
        } else if let backdrop {
            self = .shared(backdrop)
        } else {
            self = .neutral
        }
    }
}

nonisolated struct AwardStickerDTO: Decodable, Sendable {
    let id: String
    let url: String
    let byteSize: Int
    let frameRate: Int
    let frameCount: Int

    var sticker: AwardSticker {
        AwardSticker(id: id, path: url, byteSize: byteSize, frameRate: frameRate, frameCount: frameCount)
    }
}

nonisolated struct AwardBackdropDTO: Decodable, Sendable {
    let centerColor: String
    let edgeColor: String
    let patternColor: String
    let patternSymbol: String

    var backdrop: AwardBackdrop? {
        guard let center = AwardColor.parse(centerColor),
              let edge = AwardColor.parse(edgeColor),
              let pattern = AwardColor.parse(patternColor)
        else { return nil }
        return AwardBackdrop(centerColor: center, edgeColor: edge, patternColor: pattern, patternSymbol: patternSymbol)
    }
}

nonisolated struct AwardGrantDTO: Decodable, Sendable {
    struct Reason: Decodable, Sendable {
        let kind: String
        let title: String
    }

    let id: Int
    let grantedAt: Double
    let reason: Reason?

    var grant: AwardGrant {
        AwardGrant(
            id: id,
            date: Date(timeIntervalSince1970: grantedAt),
            reason: reason.map { AwardReason(kind: AwardReason.Kind(wireValue: $0.kind) ?? .event, title: $0.title) }
        )
    }
}

nonisolated enum AwardColor {
    static func parse(_ text: String) -> UInt32? {
        var hex = text.trimmingCharacters(in: .whitespaces)
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        return value
    }

    static func format(_ value: UInt32) -> String {
        String(format: "#%06X", value & 0xFFFFFF)
    }
}

nonisolated struct AwardsRefusalDTO: Decodable, Sendable {
    struct Detail: Decodable, Sendable {
        let code: String
        let message: String
        let limit: Int?
        let field: String?
    }

    let detail: Detail

    static func decode(from body: String?) -> Detail? {
        guard let data = body?.data(using: .utf8) else { return nil }
        return (try? JSONDecoder().decode(Self.self, from: data))?.detail
    }
}
