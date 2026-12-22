import Foundation

struct UpdateUserProfileRequest: Encodable {
    let userId: String
    let email: String?
    let firstName: String?
    let lastName: String?
    let description: String?
    let status: String?
    let emojiId: String?

    enum CodingKeys: String, CodingKey {
        case userId
        case email
        case firstName
        case lastName
        case description
        case status
        case emojiId = "emoji_id"
    }
}

struct DeviceTokenRequest: Encodable {
    let user_id: String
    let device_token: String
    let platform: String
}

struct GetUserRequest: Encodable {
    let userId: String
}

struct UserResponse: Codable {
    let userId: String
    let email: String?
    let firstName: String?
    let lastName: String?
    var username: String? = nil
    let description: String?
    let status: String?
    let emoji_id: String?
    let device_token: String?
    let platform: String?
    var is_public: Bool?
    var avatar_url: String?
    let roles: [UserRole]?
    let can_suggest_photos: Bool?
    let show_in_leaderboards: Bool?
    var show_online_status: Bool? = nil
    var badges: [UserBadge]? = nil
}

nonisolated struct UserRole: Codable, Identifiable, Equatable {
    let id: String
    let name: String?
    let emoji: String?
}

nonisolated struct UserBadge: Codable, Identifiable, Equatable, Hashable {
    let id: String
    let emoji_id: String
    let title: String
    let description: String
}

struct GetPublicUsersRequest: Encodable {
    let page: Int
    let page_size: Int
    let query: String?
}

struct DeleteAccountRequest: Encodable {
    let user_id: String
}

struct DeleteAccountResponse: Decodable {
    let status: String
    let message: String
    let manual_cleanup_required: Bool?
}

struct UpdateNotificationSettingsRequest: Encodable {
    let user_id: String
    let all_notifications: Bool?
    let auto_mark: Bool?
    let new_message: Bool?
    let messenger_message: Bool?
    let class_start: Bool?
    let schedule_change: Bool?
}

struct NotificationSettings: Decodable {
    let all_notifications: Bool
    let auto_mark: Bool
    let new_message: Bool
    let messenger_message: Bool
    let class_start: Bool
    let schedule_change: Bool
}

struct GroupResponse: Codable, Hashable, Identifiable {
    var id: String { group_id }
    let group_name: String
    let group_id: String
    
    enum CodingKeys: String, CodingKey {
        case group_name
        case group_id
    }
    
    init(group_name: String, group_id: String) {
        self.group_name = group_name
        self.group_id = group_id
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.group_name = try container.decode(String.self, forKey: .group_name)
        
        if let idInt = try? container.decode(Int.self, forKey: .group_id) {
            self.group_id = String(idInt)
        } else {
            self.group_id = try container.decode(String.self, forKey: .group_id)
        }
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(group_name, forKey: .group_name)
        try container.encode(group_id, forKey: .group_id)
    }
}

struct FacultyGroupsResponse: Codable, Equatable, Identifiable {
    var id: String { faculty_name }
    let faculty_name: String
    let groups: [GroupResponse]
}

struct GetGroupResponse: Decodable {
    let group_id: Int?
}

struct UpdateGroupRequest: Encodable {
    let user_id: String
    let group_id: Int
}

struct UpdatePublicStatusRequest: Encodable {
    let user_id: String
    let is_public: Bool
}

struct UpdatePublicStatusResponse: Decodable {
    let released_username: String?
}

struct DeleteAvatarRequest: Encodable {
    let user_id: String?
}

struct UsernameRequest: Encodable {
    let username: String
}

struct UsernameAvailabilityResponse: Decodable {
    nonisolated enum Status: String, Decodable {
        case available
        case taken
        case own
        case invalid
    }

    let status: String
    let username: String
    let message: String?
    let reason: String?

    var parsedStatus: Status {
        Status(rawValue: status) ?? .invalid
    }
}

nonisolated struct PublicUserResponse: Codable, Equatable {
    var userId: String
    var firstName: String
    var lastName: String
    var username: String? = nil
    var description: String?
    var status: String?
    var email: String?
    var avatar_url: String?
    var emoji_id: String?
    var roles: [UserRole]?
    var badges: [UserBadge]? = nil
    var academic: AcademicValues? = nil
}

nonisolated extension PublicUserResponse {
    func trimmingWhitespace() -> PublicUserResponse {
        func clean(_ value: String) -> String {
            value.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var trimmed = self
        trimmed.userId = clean(userId)
        trimmed.firstName = clean(firstName)
        trimmed.lastName = clean(lastName)
        trimmed.username = username.map(clean)?.nilIfBlank
        trimmed.status = status.map(clean)
        trimmed.avatar_url = avatar_url.map(clean)
        trimmed.emoji_id = emoji_id.map(clean)
        return trimmed
    }

    init(own user: UserResponse) {
        self.init(
            userId: user.userId,
            firstName: user.firstName ?? "",
            lastName: user.lastName ?? "",
            username: user.username,
            description: user.description,
            status: user.status,
            email: user.email,
            avatar_url: user.avatar_url,
            emoji_id: user.emoji_id,
            roles: user.roles,
            badges: user.badges
        )
    }
}

struct PublicUsersListResponse: Codable {
    let items: [PublicUserResponse]
    let page: Int
    let page_size: Int
    let total: Int
    let has_more: Bool
}

struct TeacherSearchRequest: Encodable {
    let short_name: String
}

nonisolated struct PostPhotoPayload: Decodable, Hashable {
    let id: Int
    let url: String
    let previewUrl: String
    let width: Int
    let height: Int
    let placeholder: String?
}

struct TeacherReviewResponse: Decodable {
    let id: Int
    let review_date: String?
    let review_text: String?
    let author: String?
    let email: String?
    let stars: Int?
    let is_anonymous: Bool?
    let edited_at: String?
    let photos: [PostPhotoPayload]?
}

struct TeacherResponse: Decodable {
    let id: Int
    let full_name: String
    let short_name: String?
    let photo: String?
    let photos: [String]
    let description: String?
    let rating: Double?
    let reviews_count: Int
    let reviews: [TeacherReviewResponse]
    let phone: String?
    let email: String?
    let address: String?
    let department: String?
    let ai_summary: TeacherAISummaryResponse?
}

struct TeacherAISummaryResponse: Decodable {
    let text: String
    let reviews_count: Int
    let tags_count: Int
    let generated_at: String?
}

struct TeacherDetailsRequest: Encodable {
    let teacher_id: Int
}

struct GroupTeachersRequest: Encodable {
    let group: Int
}

struct GroupTeacherResponse: Decodable {
    let teacher_id: Int
    let subjects: [String]
    let lessons_count: Int
}

struct GroupTeachersResponse: Decodable {
    let group_id: Int
    let start_date: String
    let end_date: String
    let teachers: [GroupTeacherResponse]
}

struct UploadEmojiResponse: Decodable {
    let status: String
    let emoji_id: String?
}

func isCustomEmojiId(_ emoji: String?) -> Bool {
    guard let emoji = emoji, !emoji.isEmpty else { return false }
    return emoji.count > 8
}

extension Array where Element == UserRole {
    func roleName(forEmojiId emojiId: String?) -> String? {
        guard let emojiId = emojiId?.trimmingCharacters(in: .whitespacesAndNewlines),
              !emojiId.isEmpty else { return nil }
        return first(where: { $0.emoji == emojiId })?.name?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfBlank
    }
}

extension PublicUserResponse {
    var statusRoleName: String? {
        roles?.roleName(forEmojiId: emoji_id)
    }
}

extension UserResponse {
    var statusRoleName: String? {
        roles?.roleName(forEmojiId: emoji_id)
    }
}

nonisolated private extension String {
    var nilIfBlank: String? {
        isEmpty ? nil : self
    }
}

struct GetJournalRequest: Encodable {
    let userId: String
}

struct JournalEntry: Codable, Hashable {
    let date: String
    let subject: String
    let mark: String
}

struct JournalResponse: Decodable {
    let status: String
    let data: [JournalEntry]
    var is_cached: Bool? = nil
    var updated_at: String? = nil
}

struct UpdateLeaderboardSettingRequest: Encodable {
    let user_id: String
    let show_in_leaderboards: Bool
}

nonisolated struct AbsenceLeaderboardEntry: Codable, Identifiable, Equatable {
    var id: String {
        if user_id.isEmpty {
            return "hidden-\(rank)"
        }
        return user_id
    }
    let rank: Int
    let user_id: String
    let first_name: String
    let last_name: String
    let avatar_url: String?
    let emoji_id: String?
    let absences_count: Int
    var badges: [UserBadge]? = nil

    var fullName: String {
        "\(first_name) \(last_name)".trimmingCharacters(in: .whitespaces)
    }
}

nonisolated struct LeaderboardSeason: Codable, Identifiable, Equatable, Hashable {
    var id: String { key }
    let key: String
    let title: String
    let starts_on: String
    let ends_on: String
    let is_current: Bool
    let is_closed: Bool
}

nonisolated struct AbsenceLeaderboardResponse: Codable, Equatable {
    let leaderboard: [AbsenceLeaderboardEntry]
    var season: LeaderboardSeason? = nil
}

nonisolated struct LeaderboardSeasonSummary: Codable, Identifiable, Equatable {
    var id: String { season.key }
    let season: LeaderboardSeason
    var champion: AbsenceLeaderboardEntry? = nil
}

nonisolated struct LeaderboardSeasonsResponse: Codable, Equatable {
    let seasons: [LeaderboardSeasonSummary]
}
