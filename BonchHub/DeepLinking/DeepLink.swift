import Foundation

enum DeepLinkDestination: Hashable {
    case tabRoot(AppTab)
    case scheduleChanges
    case menu(MenuDestination)
    case messages(MessagesDestination)
    case chat(chatID: Int, peerUserID: String?, messageID: Int? = nil)
    case profile(ProfileDestination)
    case user(username: String)
    case suggestion
    case identityLink(code: String)
    case reviewComments(reviewID: Int, teacherID: Int)
    case wallPost(postID: Int)
    case task(reference: String)
    case feedPost(postID: Int)
    case groupPost(postID: Int)

    var isPresentedOverCurrentScreen: Bool {
        switch self {
        case .chat, .reviewComments, .wallPost, .user, .identityLink:
            return true
        case .tabRoot, .scheduleChanges, .menu, .messages, .profile, .suggestion, .task, .feedPost, .groupPost:
            return false
        }
    }

    var tab: AppTab {
        switch self {
        case let .tabRoot(tab):
            return tab
        case .scheduleChanges:
            return .schedule
        case .menu(.feed), .feedPost:
            return AppTab.feed.isAvailable ? .feed : .menu
        case .menu, .reviewComments, .task, .groupPost:
            return .menu
        case .messages, .chat:
            return .messages
        case .profile, .suggestion:
            return .profile
        case .user, .identityLink, .wallPost:
            return .profile
        }
    }
}

enum MessagesDestination: Hashable, CaseIterable {
    case teachers
    case users
    case groupFiles
}

enum DeepLinkHighlight: String, Hashable, CaseIterable {
    case suggestImprovement = "suggest-improvement"
    case appIcon = "app-icon"
    case universityAccount = "university-account"
    case publicProfile = "public-profile"

    case notificationsMaster = "notifications-master"
    case notificationsClassStart = "notifications-class-start"
    case notificationsClassStartLead = "notifications-class-start-lead"
    case notificationsScheduleChanges = "notifications-schedule-changes"
    case notificationsDiary = "notifications-diary"
    case notificationsAbsence = "notifications-absence"
    case notificationsZachetka = "notifications-zachetka"
    case notificationsAttestation = "notifications-attestation"
    case notificationsGroupFiles = "notifications-group-files"
    case notificationsTeacherMessages = "notifications-teacher-messages"
    case notificationsAutoAttendance = "notifications-auto-attendance"
    case notificationsGroupAnnouncements = "notifications-group-announcements"
    case notificationsGroupHomework = "notifications-group-homework"
    case notificationsMessenger = "notifications-messenger"
    case notificationsFriendRequests = "notifications-friend-requests"
    case notificationsReviewReplies = "notifications-review-replies"
    case notificationsWallPosts = "notifications-wall-posts"
    case notificationsWallComments = "notifications-wall-comments"
    case notificationsFeedReplies = "notifications-feed-replies"
    case notificationsSuggestionStatus = "notifications-suggestion-status"
    case notificationsFullText = "notifications-full-text"

    case privacyWallPosting = "privacy-wall-posting"
    case privacyWallComments = "privacy-wall-comments"
    case privacyGroupInvites = "privacy-group-invites"
    case privacyLeaderboard = "privacy-leaderboard"
    case privacyOnlineStatus = "privacy-online-status"

    case appHaptics = "app-haptics"
    case appAnimations = "app-animations"
    case appLKDirect = "app-lk-direct"
    case appSkipWeekends = "app-skip-weekends"
    case appTerms = "app-terms"
    case appAbout = "app-about"

    case calendarAlarm = "calendar-alarm"
    case calendarNotes = "calendar-notes"

    case accountSignOut = "account-sign-out"
    case accountDelete = "account-delete"
}

struct DeepLink: Hashable {
    let destination: DeepLinkDestination
    var highlight: DeepLinkHighlight?
}

extension DeepLink {
    nonisolated static let scheme = "bonchhub-demo"

    nonisolated static let userPathPrefix = "user"

    fileprivate static let highlightQuery = "highlight"

    static func isAppScheme(_ urlString: String) -> Bool {
        URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines))?
            .scheme?
            .lowercased() == scheme
    }

    init?(urlString: String) {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        self.init(url: url)
    }

    init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme else { return nil }

        let components = DeepLinkComponents(url: url)
        guard var destination = DeepLinkDestination(components) else { return nil }

        let highlight = components.query[Self.highlightQuery].flatMap(DeepLinkHighlight.init(rawValue:))

        if highlight == .suggestImprovement, destination == .profile(.appSettings) {
            destination = .tabRoot(.profile)
        }

        self.init(destination: destination, highlight: highlight)
    }

    var urlString: String {
        let path = destination.pathComponents.joined(separator: "/")
        var query = destination.queryItems
        if let highlight {
            query.append((Self.highlightQuery, highlight.rawValue))
        }

        var result = "\(Self.scheme)://" + path
        if !query.isEmpty {
            result += "?" + query
                .map { "\($0.name)=\(DeepLinkComponents.escaped($0.value))" }
                .joined(separator: "&")
        }
        return result
    }
}

private struct DeepLinkComponents {
    let path: [String]
    let rawPath: [String]
    let query: [String: String]

    init(url: URL) {
        var path: [String] = []
        if let host = url.host(percentEncoded: false), !host.isEmpty {
            path.append(host)
        }
        path.append(contentsOf: url.pathComponents.filter { $0 != "/" })
        self.rawPath = path
        self.path = path.map { $0.lowercased() }

        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        self.query = items.reduce(into: [:]) { result, item in
            guard let value = item.value, !value.isEmpty else { return }
            result[item.name] = value
        }
    }

    static func escaped(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? value
    }
}

private extension DeepLinkDestination {
    var pathComponents: [String] {
        switch self {
        case let .tabRoot(tab):
            return [tab.deepLinkSlug]
        case .scheduleChanges:
            return [AppTab.schedule.deepLinkSlug, Self.scheduleChangesSlug]
        case let .menu(destination):
            return [AppTab.menu.deepLinkSlug, destination.deepLinkSlug]
        case let .messages(destination):
            return [AppTab.messages.deepLinkSlug, destination.deepLinkSlug]
        case let .chat(chatID, _, _):
            return [AppTab.messages.deepLinkSlug, Self.chatSlug, String(chatID)]
        case let .profile(destination):
            return [AppTab.profile.deepLinkSlug] + destination.deepLinkPath
        case let .user(username):
            return [Self.userSlug, username]
        case let .identityLink(code):
            return [Self.linkSlug, code]
        case .suggestion:
            return [Self.suggestionSlug]
        case let .reviewComments(reviewID, _):
            return [Self.reviewSlug, String(reviewID)]
        case let .wallPost(postID):
            return [Self.wallSlug, Self.wallPostSlug, String(postID)]
        case let .task(reference):
            return [Self.taskSlug, reference]
        case let .feedPost(postID):
            return [Self.feedSlug, Self.wallPostSlug, String(postID)]
        case let .groupPost(postID):
            return [Self.groupSlug, Self.wallPostSlug, String(postID)]
        }
    }

    var queryItems: [(name: String, value: String)] {
        switch self {
        case let .chat(_, peerUserID, messageID):
            var items: [(name: String, value: String)] = []
            if let peerUserID, !peerUserID.isEmpty {
                items.append((Self.peerQuery, peerUserID))
            }
            if let messageID {
                items.append((Self.messageQuery, String(messageID)))
            }
            return items
        case let .reviewComments(_, teacherID):
            return [(Self.teacherQuery, String(teacherID))]
        case .tabRoot, .scheduleChanges, .menu, .messages, .profile, .suggestion, .user, .identityLink, .wallPost, .task,
             .feedPost, .groupPost:
            return []
        }
    }

    init?(_ components: DeepLinkComponents) {
        guard let head = components.path.first else { return nil }
        let tail = Array(components.path.dropFirst())

        if head == Self.suggestionSlug {
            guard tail.isEmpty else { return nil }
            self = .suggestion
            return
        }

        if head == Self.userSlug {
            guard tail.count == 1, Username.validate(tail[0]) == nil else { return nil }
            self = .user(username: tail[0])
            return
        }

        if head == Self.linkSlug {
            guard tail.count == 1, let code = components.rawPath.last, Self.isLinkCode(code) else { return nil }
            self = .identityLink(code: code)
            return
        }

        if head == Self.wallSlug {
            guard tail.count == 2, tail[0] == Self.wallPostSlug, let postID = Int(tail[1]), postID > 0 else {
                return nil
            }
            self = .wallPost(postID: postID)
            return
        }

        if head == Self.feedSlug {
            guard tail.count == 2, tail[0] == Self.wallPostSlug, let postID = Int(tail[1]), postID > 0 else {
                return nil
            }
            self = .feedPost(postID: postID)
            return
        }

        if head == Self.groupSlug {
            guard tail.count == 2, tail[0] == Self.wallPostSlug, let postID = Int(tail[1]), postID > 0 else {
                return nil
            }
            self = .groupPost(postID: postID)
            return
        }

        if head == Self.taskSlug {
            guard tail.count == 1, let reference = components.rawPath.last,
                  Self.isTaskReference(reference) else { return nil }
            self = .task(reference: reference)
            return
        }

        if head == Self.reviewSlug {
            guard tail.count == 1,
                  let reviewID = Int(tail[0]),
                  let teacherID = components.query[Self.teacherQuery].flatMap(Int.init) else {
                return nil
            }
            self = .reviewComments(reviewID: reviewID, teacherID: teacherID)
            return
        }

        guard let tab = AppTab(deepLinkSlug: head) else { return nil }

        guard let screen = tail.first else {
            self = .tabRoot(tab)
            return
        }

        switch tab {
        case .schedule:
            guard tail.count == 1, screen == Self.scheduleChangesSlug else { return nil }
            self = .scheduleChanges
        case .menu:
            guard tail.count == 1, let destination = MenuDestination(deepLinkSlug: screen) else { return nil }
            self = .menu(destination)
        case .messages:
            if screen == Self.chatSlug {
                guard tail.count == 2, let chatID = Int(tail[1]) else { return nil }
                let messageID = components.query[Self.messageQuery].flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil }
                self = .chat(chatID: chatID, peerUserID: components.query[Self.peerQuery], messageID: messageID)
                return
            }
            guard tail.count == 1, let destination = MessagesDestination(deepLinkSlug: screen) else { return nil }
            self = .messages(destination)
        case .profile:
            if tail.count == 1, screen == Self.legacyUniversitySlug {
                self = .menu(.autoAttendance)
                return
            }
            guard let destination = ProfileDestination(deepLinkPath: tail) else { return nil }
            self = .profile(destination)
        case .feed:
            return nil
        }
    }

    static let linkSlug = "link"
    static let legacyUniversitySlug = "university"
    static let scheduleChangesSlug = "changes"
    static let userSlug = DeepLink.userPathPrefix
    static let suggestionSlug = "suggestion"
    static let chatSlug = "chat"
    static let reviewSlug = "review"
    static let wallSlug = "wall"
    static let wallPostSlug = "post"
    static let taskSlug = "tasks"
    static let feedSlug = "feed"
    static let groupSlug = "group"
    static let peerQuery = "peer"
    static let messageQuery = "message"
    static let teacherQuery = "teacher"

    static func isTaskReference(_ value: String) -> Bool {
        (1...64).contains(value.count)
            && value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }

    static func isLinkCode(_ value: String) -> Bool {
        value.count >= 16 && value.count <= 128
            && value.allSatisfy { $0.isLetter && $0.isASCII || $0.isNumber && $0.isASCII || $0 == "-" || $0 == "_" }
    }
}

private extension AppTab {
    var deepLinkSlug: String {
        switch self {
        case .menu: return "menu"
        case .messages: return "messages"
        case .schedule: return "schedule"
        case .profile: return "profile"
        case .feed: return "feed"
        }
    }

    init?(deepLinkSlug slug: String) {
        guard let match = AppTab.allCases.first(where: { $0.deepLinkSlug == slug }) else { return nil }
        self = match
    }
}

private extension MenuDestination {
    var deepLinkSlug: String {
        switch self {
        case .notifications: return "notifications"
        case .diary: return "diary"
        case .attestation: return "attestation"
        case .zachetka: return "zachetka"
        case .studyPlan: return "study-plan"
        case .semesterProgress: return "semester-progress"
        case .wifi: return "wifi"
        case .autoAttendance: return "auto-attendance"
        case .statistics: return "statistics"
        case .teachers: return "teachers"
        case .publicUsers: return "users"
        case .navigator: return "navigator"
        case .tasks: return "tasks"
        case .feed: return "feed"
        case .group: return "group"
        case .dating: return "dating"
        }
    }

    init?(deepLinkSlug slug: String) {
        guard let match = MenuDestination.allCases.first(where: { $0.deepLinkSlug == slug }) else { return nil }
        self = match
    }
}

private extension MessagesDestination {
    var deepLinkSlug: String {
        switch self {
        case .teachers: return "teachers"
        case .users: return "users"
        case .groupFiles: return "files"
        }
    }

    init?(deepLinkSlug slug: String) {
        guard let match = MessagesDestination.allCases.first(where: { $0.deepLinkSlug == slug }) else { return nil }
        self = match
    }
}

private extension ProfileDestination {
    var deepLinkSlug: String {
        switch self {
        case .username: return "username"
        case .friends, .friendRequests: return "friends"
        case .notifications: return "notifications"
        case .calendarSync: return "calendar"
        case .privacy: return "privacy"
        case .academicInfo: return "academic-info"
        case .appSettings: return "app"
        case .mySuggestions: return "my-suggestions"
        case .roadmap: return "roadmap"
        }
    }

    var deepLinkPath: [String] {
        switch self {
        case .friendRequests: return [deepLinkSlug, "requests"]
        default: return [deepLinkSlug]
        }
    }

    init?(deepLinkPath path: [String]) {
        guard let match = ProfileDestination.allCases.first(where: { $0.deepLinkPath == path }) else { return nil }
        self = match
    }
}
