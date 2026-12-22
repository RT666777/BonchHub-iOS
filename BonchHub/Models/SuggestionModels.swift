import Foundation
import Combine

enum SuggestionStatus: String, Codable, CaseIterable, Hashable {
    case new
    case accepted
    case inProgress = "in_progress"
    case done
    case rejected
    case deferred

    static let pipeline: [SuggestionStatus] = [.new, .accepted, .inProgress, .done]

    var pipelineIndex: Int? { Self.pipeline.firstIndex(of: self) }

    var isPipeline: Bool { pipelineIndex != nil }

    var isTerminal: Bool { self == .done || self == .rejected }
}

struct SuggestionEvent: Codable, Hashable {
    let status: String
    let comment: String?
    let created_at: String
    let actor_user_id: String?
    let actor_name: String?

    var kind: SuggestionStatus? { SuggestionStatus(rawValue: status) }

    private enum CodingKeys: String, CodingKey {
        case status, comment, created_at, actor_user_id, actor_name
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try container.decode(String.self, forKey: .status)
        comment = try container.decodeIfPresent(String.self, forKey: .comment)
        created_at = try container.decode(String.self, forKey: .created_at)
        actor_user_id = try container.decodeIfPresent(String.self, forKey: .actor_user_id)
        actor_name = try container.decodeIfPresent(String.self, forKey: .actor_name)
    }

    init(
        status: String,
        comment: String?,
        created_at: String,
        actor_user_id: String? = nil,
        actor_name: String? = nil
    ) {
        self.status = status
        self.comment = comment
        self.created_at = created_at
        self.actor_user_id = actor_user_id
        self.actor_name = actor_name
    }
}

struct SuggestionAuthor: Codable, Hashable {
    let user_id: String
    let first_name: String?
    let last_name: String?
    let username: String?
    let avatar_url: String?
    let group_name: String?
    let suggestion_count: Int

    var displayName: String {
        let name = [first_name, last_name]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return name.isEmpty ? "Без имени" : name
    }
}

struct SuggestionClient: Codable, Hashable {
    let platform: String?
    let platform_inferred: Bool
    let app_version: String?
    let app_build: String?
    let os_version: String?
    let device_model: String?
    let device_name: String?

    static let unknown = SuggestionClient(
        platform: nil, platform_inferred: false, app_version: nil,
        app_build: nil, os_version: nil, device_model: nil, device_name: nil
    )

    var knownPlatform: SuggestionPlatform? { platform.flatMap(SuggestionPlatform.init(rawValue:)) }

    var appVersionText: String? {
        switch (app_version, app_build) {
        case let (version?, build?): return "\(version) (\(build))"
        case let (version?, nil): return version
        default: return nil
        }
    }

    var systemText: String? {
        guard let os_version else { return nil }
        return [knownPlatform?.title, os_version].compactMap { $0 }.joined(separator: " ")
    }
}

enum SuggestionPlatform: String, Codable, CaseIterable, Hashable {
    case ios
    case android

    var title: String {
        switch self {
        case .ios: return "iOS"
        case .android: return "Android"
        }
    }
}

struct SuggestionVideo: Codable, Hashable, Identifiable {
    let id: Int
    let width: Int
    let height: Int
    let durationMs: Int
    let hasAudio: Bool

    private enum CodingKeys: String, CodingKey {
        case id, width, height, durationMs, hasAudio
    }

    init(id: Int, width: Int, height: Int, durationMs: Int, hasAudio: Bool) {
        self.id = id
        self.width = width
        self.height = height
        self.durationMs = durationMs
        self.hasAudio = hasAudio
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        width = try container.decodeIfPresent(Int.self, forKey: .width) ?? 0
        height = try container.decodeIfPresent(Int.self, forKey: .height) ?? 0
        durationMs = try container.decodeIfPresent(Int.self, forKey: .durationMs) ?? 0
        hasAudio = try container.decodeIfPresent(Bool.self, forKey: .hasAudio) ?? true
    }
}

struct Suggestion: Codable, Identifiable, Hashable {
    let id: Int
    let user_id: String?
    let text: String
    let images: [String]
    let videos: [SuggestionVideo]
    let status: String
    let created_at: String
    let updated_at: String
    let events: [SuggestionEvent]
    let author: SuggestionAuthor?
    let client: SuggestionClient?

    var kind: SuggestionStatus? { SuggestionStatus(rawValue: status) }

    var reachedPipelineIndex: Int {
        let indices = events.compactMap { $0.kind?.pipelineIndex }
        return indices.max() ?? (kind?.pipelineIndex ?? 0)
    }

    private enum CodingKeys: String, CodingKey {
        case id, user_id, text, images, videos, status, created_at, updated_at, events, author, client
    }

    var attachmentCount: Int { images.count + videos.count }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        user_id = try container.decodeIfPresent(String.self, forKey: .user_id)
        text = try container.decode(String.self, forKey: .text)
        images = try container.decodeIfPresent([String].self, forKey: .images) ?? []
        videos = (try? container.decodeIfPresent([SuggestionVideo].self, forKey: .videos)) ?? []
        status = try container.decode(String.self, forKey: .status)
        created_at = try container.decode(String.self, forKey: .created_at)
        updated_at = try container.decodeIfPresent(String.self, forKey: .updated_at) ?? created_at
        events = try container.decodeIfPresent([SuggestionEvent].self, forKey: .events) ?? []
        author = try container.decodeIfPresent(SuggestionAuthor.self, forKey: .author)
        client = try container.decodeIfPresent(SuggestionClient.self, forKey: .client)
    }

    init(
        id: Int,
        user_id: String?,
        text: String,
        images: [String],
        videos: [SuggestionVideo] = [],
        status: String,
        created_at: String,
        updated_at: String,
        events: [SuggestionEvent],
        author: SuggestionAuthor? = nil,
        client: SuggestionClient? = nil
    ) {
        self.id = id
        self.user_id = user_id
        self.text = text
        self.images = images
        self.videos = videos
        self.status = status
        self.created_at = created_at
        self.updated_at = updated_at
        self.events = events
        self.author = author
        self.client = client
    }
}

struct SuggestionRequest: Encodable {
    let user_id: String
    let text: String
    let images: [String]
    let videos: [Int]
    let client: SuggestionClientPayload?
}

struct SuggestionClientPayload: Encodable, Equatable {
    let platform: String
    let app_version: String?
    let app_build: String?
    let os_version: String
    let device_model: String?
}

enum SuggestionDate {
    private static let parser: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    static func parse(_ raw: String) -> Date? {
        parser.date(from: String(raw.prefix(19)))
    }

    static func serverString(_ date: Date) -> String {
        parser.string(from: date)
    }

    static func display(_ raw: String) -> String {
        guard let date = parse(raw) else { return raw }
        return displayFormatter.string(from: date)
    }

    private static let displayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.setLocalizedDateFormatFromTemplate("d MMMM, HH:mm")
        return formatter
    }()
}
