import Foundation

struct UserPresence: Equatable {
    let online: Bool
    let lastSeen: Date?

    var isUnknown: Bool { !online && lastSeen == nil }

    static let unknown = UserPresence(online: false, lastSeen: nil)
}

struct PresenceQueryRequestDTO: Encodable {
    let userIds: [String]
}

struct PresenceEntryDTO: Decodable {
    let online: Bool
    let lastSeen: String?
}

struct PresenceSharingRequestDTO: Encodable {
    let enabled: Bool
}

struct PresenceQueryResponseDTO: Decodable {
    let presence: [String: PresenceEntryDTO]
    let seq: Int?
}

struct OnlineUsersRequestDTO: Encodable {
    let limit: Int
}

struct OnlineUsersResponseDTO: Decodable {
    let items: [PublicUserResponse]
    let seq: Int?
}

struct PresenceTopicFrameDTO: Decodable {
    let type: String
    let userId: String
    let online: Bool
    let lastSeen: String?
    let seq: Int?
}

nonisolated struct OnlineRosterFrameDTO: Decodable, Sendable {
    enum Operation: String, Decodable, Sendable {
        case join
        case leave
    }

    let type: String
    let op: Operation
    let userId: String
    let seq: Int
    let user: PublicUserResponse?
}

extension UserPresence {
    init(dto: PresenceEntryDTO) {
        self.init(
            online: dto.online,
            lastSeen: dto.online ? nil : PresenceDateParser.date(from: dto.lastSeen)
        )
    }

    init(frame: PresenceTopicFrameDTO) {
        self.init(
            online: frame.online,
            lastSeen: frame.online ? nil : PresenceDateParser.date(from: frame.lastSeen)
        )
    }
}

enum PresenceDateParser {
    private static let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func date(from iso: String?) -> Date? {
        guard let iso, !iso.isEmpty else { return nil }
        return formatter.date(from: iso)
    }
}
