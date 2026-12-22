import Foundation

struct Announcement: Codable, Identifiable, Equatable {
    let id: Int
    let internal_name: String
    let title: String
    let description: String
    let detailed_description: String?
    let link: String?
    let is_published: Bool
    let created_at: String
    let updated_at: String?
    var platforms: [String]? = nil
}

extension Announcement {
    enum LinkTarget: Equatable {
        case inApp(DeepLink)
        case external(URL)
    }

    var linkTarget: LinkTarget? {
        guard let raw = link?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }

        if let deepLink = DeepLink(urlString: raw) {
            return .inApp(deepLink)
        }
        guard !DeepLink.isAppScheme(raw), let url = URL(string: raw) else { return nil }
        return .external(url)
    }
}

struct ListAnnouncementsRequest: Encodable {
    var platform = "ios"
}

enum AnnouncementAudience: String, CaseIterable, Identifiable {
    case all, ios, android

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "Все"
        case .ios: "iOS"
        case .android: "Android"
        }
    }

    init(platforms: [String]?) {
        let set = Set(platforms ?? [])
        if set == ["ios"] { self = .ios }
        else if set == ["android"] { self = .android }
        else { self = .all }
    }

    var platforms: [String] {
        switch self {
        case .all: []
        case .ios: ["ios"]
        case .android: ["android"]
        }
    }
}

struct MarkAnnouncementsReadRequest: Encodable {
    let announcement_ids: [Int]
}

