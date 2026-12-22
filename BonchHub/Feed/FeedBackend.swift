import Foundation

enum FeedRefresh: String {
    case soft
    case hard
}

struct FeedPage {
    let items: [FeedPost]
    let nextCursor: String?
    let hasMore: Bool
    let session: String?
    let seenBoundaryPostID: Int?
    let newCount: Int
    let throttled: Bool
    var refreshAfterSeconds: Int = 0
}

struct FeedWallItem {
    let post: WallPost
    let owner: WallAuthor
    let capabilities: WallCapabilities
}

struct FeedWallPage {
    let items: [FeedWallItem]
    let nextBeforeID: Int?
    let hasMore: Bool
}

enum FeedReplySort: String, CaseIterable, Identifiable {
    case top, recent

    var id: Self { self }

    var title: String {
        switch self {
        case .top: "Сначала интересные"
        case .recent: "Сначала новые"
        }
    }
}

struct FeedRepliesPage {
    let threads: [FeedReply]
    let replyCount: Int
    let capabilities: FeedCapabilities
    let nextOffset: Int?
}

enum FeedPostEvent {
    case updated(FeedPost)
    case deleted
    case reactions(ReactionSummary)
    case replyCreated(FeedReply, replyCount: Int)
    case replyDeleted(replyID: Int, replyCount: Int)
    case replyReactions(replyID: Int, ReactionSummary)
    case poll(FeedPoll)
}

struct FeedViewRecord: Codable, Hashable {
    let postID: Int
    var dwellMs: Int
    var position: Int?
    var opened: Bool
}

struct FeedDraft {
    let text: String
    let photos: [PostPhoto]
    let pollOptions: [String]?
    let pollDuration: FeedPollDuration
    let lesson: FeedLessonRef?
    let audience: FeedAudience
    let replyPolicy: FeedReplyPolicy
    let clientPostID: String
}

@MainActor
protocol FeedBackend: PostPhotoUploading {
    var isLive: Bool { get }
    func page(scope: FeedScope, cursor: String?, refresh: FeedRefresh, limit: Int) async throws -> FeedPage
    func posts(ids: [Int]) async throws -> [FeedPost]
    func post(id: Int) async throws -> FeedPost
    func create(_ draft: FeedDraft) async throws -> FeedPost
    func update(postID: Int, text: String, media: [PostPhoto]) async throws -> FeedPost
    func delete(postID: Int) async throws
    func setReaction(postID: Int, emoji: String?) async throws -> ReactionSummary
    func vote(postID: Int, optionID: Int?) async throws -> FeedPoll
    func replies(postID: Int, sort: FeedReplySort, offset: Int, limit: Int) async throws -> FeedRepliesPage
    func createReply(postID: Int, to replyID: Int?, text: String, clientReplyID: String) async throws -> FeedReply
    func deleteReply(replyID: Int) async throws -> Int
    func setReplyReaction(replyID: Int, emoji: String?) async throws -> ReactionSummary
    func setHidden(postID: Int, hidden: Bool) async throws
    func setMuted(authorID: String, muted: Bool) async throws
    func mutedAuthors() async throws -> [FeedAuthor]
    func wallPosts(beforeID: Int?, limit: Int) async throws -> FeedWallPage
    func setFollowing(userID: String, following: Bool) async throws -> Bool
    func recordViews(batchID: String, items: [FeedViewRecord]) async throws
}

@MainActor
enum FeedBackendFactory {
    static func make() -> any FeedBackend {
        if DemoModeStore.isEnabled {
            return FeedDemoBackend.shared
        }
        return FeedRemoteBackend()
    }
}

enum FeedError: UserFacingError, Equatable {
    case refused(code: String, message: String)
    case notFound
    case signInRequired
    case photoUnavailable
    case sessionExpired
    case unavailable

    var errorDescription: String? {
        switch self {
        case let .refused(_, message): message
        case .notFound: "Запись удалена или недоступна."
        case .signInRequired: "Войдите в профиль, чтобы писать в ленту."
        case .photoUnavailable: "Фото или видео больше недоступно. Выберите его ещё раз."
        case .sessionExpired: "Лента обновилась."
        case .unavailable: "Нет связи с сервером. Проверьте подключение."
        }
    }
}

private struct FeedPersonDTO: Decodable {
    let userId: String
    let name: String?
    let username: String?
    let avatarUrl: String?
    let group: String?
    let isOfficial: Bool?
    let profileVisible: Bool?

    var author: FeedAuthor {
        FeedAuthor(
            id: userId,
            name: name.flatMap { $0.isEmpty ? nil : $0 } ?? "Студент",
            username: username.flatMap { $0.isEmpty ? nil : $0 },
            avatarURL: avatarUrl.flatMap { $0.isEmpty ? nil : $0 },
            group: group.flatMap { $0.isEmpty ? nil : $0 },
            isOfficial: isOfficial ?? false,
            profile: profileVisible == false ? nil : PublicProfileRoute(userId: userId)
        )
    }
}

private struct FeedCapabilitiesDTO: Decodable {
    struct Denial: Decodable {
        let code: String
        let message: String
    }

    let isMine: Bool
    let isModerator: Bool?
    let canReply: Bool
    let replyDenial: Denial?
    let canReact: Bool
    let canDelete: Bool
    let followsAuthor: Bool?

    var capabilities: FeedCapabilities {
        FeedCapabilities(
            isMine: isMine,
            isModerator: isModerator ?? false,
            canReply: canReply,
            replyDenial: replyDenial?.message,
            canReact: canReact,
            canDelete: canDelete,
            followsAuthor: followsAuthor ?? false
        )
    }
}

private struct FeedPollDTO: Decodable {
    struct Option: Decodable {
        let id: Int
        let title: String
        let votes: Int
    }

    let options: [Option]
    let myVote: Int?
    let closesAt: String?
    let isClosed: Bool?

    var poll: FeedPoll {
        FeedPoll(
            options: options.map { FeedPoll.Option(id: $0.id, title: $0.title, votes: $0.votes) },
            votedOptionID: myVote,
            closesAt: closesAt.flatMap { UserMessagingDateFormatter.parse($0) },
            isClosedOnServer: isClosed ?? false
        )
    }
}

private struct FeedLessonDTO: Decodable {
    let subject: String
    let kind: String?
    let when: String?
    let room: String?

    var lesson: FeedLessonRef {
        FeedLessonRef(subject: subject, kind: kind ?? "", when: when ?? "", room: room ?? "")
    }
}

private struct FeedReplyDTO: Decodable {
    struct Addressee: Decodable {
        let replyId: Int
        let userId: String
        let name: String?
        let username: String?
    }

    let id: Int
    let rootReplyId: Int?
    let author: FeedPersonDTO
    let body: String
    let createdAt: String?
    let isDeleted: Bool?
    let replyTo: Addressee?
    let reactions: [WallReactionDTO]?
    let myReaction: String?
    let reactionsVersion: Int?
    let children: [FeedReplyDTO]?

    var reply: FeedReply {
        FeedReply(
            id: id,
            author: author.author,
            body: body,
            createdAt: UserMessagingDateFormatter.parse(createdAt) ?? Date(),
            reactions: ReactionSummary(wallCounts: reactions, mine: myReaction, version: reactionsVersion, isMineKnown: true),
            replyTo: replyTo.map { addressee in
                FeedReply.Addressee(
                    replyID: addressee.replyId,
                    author: FeedAuthor(
                        id: addressee.userId,
                        name: addressee.name ?? "Студент",
                        username: addressee.username,
                        avatarURL: nil,
                        group: nil,
                        isOfficial: false,
                        profile: PublicProfileRoute(userId: addressee.userId)
                    )
                )
            },
            children: children?.map(\.reply) ?? [],
            rootID: rootReplyId,
            isDeleted: isDeleted ?? false
        )
    }
}

private struct FeedPostDTO: Decodable {
    let id: Int
    let author: FeedPersonDTO
    let body: String
    let createdAt: String?
    let editedAt: String?
    let editableUntil: String?
    let audience: String?
    let replyPolicy: String?
    let photos: [PostPhotoPayload]?
    let media: [MediaItemPayload]?
    let poll: FeedPollDTO?
    let lesson: FeedLessonDTO?
    let reactions: [WallReactionDTO]?
    let myReaction: String?
    let reactionsVersion: Int?
    let replyCount: Int?
    let views: Int?
    let topReply: TopReply?
    let isSeen: Bool?
    let capabilities: FeedCapabilitiesDTO

    struct TopReply: Decodable {
        let reply: FeedReplyDTO
        let childCount: Int
        let reason: FeedReplyPreviewReason?

        init(from decoder: Decoder) throws {
            reply = try FeedReplyDTO(from: decoder)
            let container = try decoder.container(keyedBy: CodingKeys.self)
            childCount = try container.decodeIfPresent(Int.self, forKey: .childCount) ?? 0
            reason = (try? container.decodeIfPresent(String.self, forKey: .reason))
                .map { FeedReplyPreviewReason(rawValue: $0) ?? .popular }
        }

        private enum CodingKeys: String, CodingKey {
            case childCount, reason
        }
    }

    var post: FeedPost {
        FeedPost(
            id: id,
            author: author.author,
            createdAt: UserMessagingDateFormatter.parse(createdAt) ?? Date(),
            editedAt: editedAt.flatMap { UserMessagingDateFormatter.parse($0) },
            editableUntil: editableUntil.flatMap { UserMessagingDateFormatter.parse($0) },
            body: body,
            photos: media.map { $0.compactMap(\.postPhoto) } ?? photos?.compactMap(\.photo) ?? [],
            poll: poll?.poll,
            lesson: lesson?.lesson,
            reactions: ReactionSummary(wallCounts: reactions, mine: myReaction, version: reactionsVersion, isMineKnown: true),
            views: views ?? 0,
            replyCount: replyCount ?? 0,
            topReply: topReply?.reply.reply,
            topReplyChildCount: topReply?.childCount ?? 0,
            topReplyReason: topReply?.reason,
            audience: audience.flatMap(FeedAudience.init(rawValue:)) ?? .everyone,
            replyPolicy: replyPolicy.flatMap(FeedReplyPolicy.init(rawValue:)) ?? .everyone,
            capabilities: capabilities.capabilities,
            isSeen: isSeen ?? false
        )
    }
}

private struct FeedPageDTO: Decodable {
    let items: [FeedPostDTO]
    let nextCursor: String?
    let hasMore: Bool
    let session: String?
    let seenBoundaryPostId: Int?
    let newCount: Int?
    let throttled: Bool?
    let refreshAfterSeconds: Int?
}

private struct FeedItemsDTO: Decodable {
    let items: [FeedPostDTO]
}

private struct FeedPostResponseDTO: Decodable {
    let post: FeedPostDTO
}

private struct FeedRepliesDTO: Decodable {
    let threads: [FeedReplyDTO]
    let replyCount: Int
    let nextOffset: Int?
    let hasMore: Bool?
    let capabilities: FeedCapabilitiesDTO
}

private struct FeedWallItemDTO: Decodable {
    let post: WallPostDTO
    let owner: WallAuthorDTO
    let capabilities: WallCapabilitiesDTO

    init(from decoder: Decoder) throws {
        post = try WallPostDTO(from: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        owner = try container.decode(WallAuthorDTO.self, forKey: .owner)
        capabilities = try container.decode(WallCapabilitiesDTO.self, forKey: .capabilities)
    }

    private enum CodingKeys: String, CodingKey {
        case owner, capabilities
    }
}

private struct FeedWallPageDTO: Decodable {
    let items: [FeedWallItemDTO]
    let nextBeforeId: Int?
    let hasMore: Bool?
}

private struct FeedMutedDTO: Decodable {
    let users: [FeedPersonDTO]
}

private struct FeedReactionUpdateDTO: Decodable {
    let reactions: [WallReactionDTO]
    let myReaction: String?
    let reactionsVersion: Int
}

private struct FeedVoteDTO: Decodable {
    let poll: FeedPollDTO
}

private struct FeedReplyDeletionDTO: Decodable {
    let replyCount: Int
}

private struct FeedUploadedPhotoDTO: Decodable {
    let photo: PostPhotoPayload
}

private struct SocialFollowDTO: Decodable {
    struct Relation: Decodable {
        let following: Bool
    }

    let relation: Relation
}

private struct FeedRefusalDTO: Decodable {
    struct Detail: Decodable {
        let code: String
        let message: String
    }

    let detail: Detail
}

private struct IgnoredResponse: Decodable {}

private struct CreatePostBody: Encodable {
    struct Poll: Encodable {
        let options: [String]
        let duration: String
    }

    struct Lesson: Encodable {
        let subject: String
        let kind: String
        let when: String
        let room: String
    }

    let body: String
    let photoIds: [Int]
    let media: [PostMediaRef]
    let poll: Poll?
    let lesson: Lesson?
    let audience: String
    let replyPolicy: String
    let clientPostId: String
}

private struct UpdatePostBody: Encodable {
    let body: String
    let photoIds: [Int]
    let media: [PostMediaRef]
}

private struct CreateReplyBody: Encodable {
    let body: String
    let replyToId: Int?
    let clientReplyId: String
}

private struct ReactionBody: Encodable {
    let emoji: String
}

private struct VoteBody: Encodable {
    let optionId: Int
}

private struct ViewsBody: Encodable {
    struct Item: Encodable {
        let postId: Int
        let dwellMs: Int
        let position: Int?
        let opened: Bool
    }

    let batchId: String
    let items: [Item]
}

extension FeedPostEvent {
    private struct Frame: Decodable {
        let type: String
        let postId: Int?
        let post: FeedPostDTO?
        let reply: FeedReplyDTO?
        let replyId: Int?
        let replyCount: Int?
        let reactions: [WallReactionDTO]?
        let reactionsVersion: Int?
        let poll: FeedPollDTO?
    }

    static func decode(from data: Data, postID: Int) -> FeedPostEvent? {
        guard let frame = try? JSONDecoder().decode(Frame.self, from: data) else { return nil }
        guard frame.postId == postID || frame.post?.id == postID else { return nil }
        switch frame.type {
        case "feed_post_updated":
            return frame.post.map { .updated($0.post) }
        case "feed_post_deleted":
            return .deleted
        case "feed_post_reactions":
            guard let version = frame.reactionsVersion else { return nil }
            return .reactions(ReactionSummary(wallCounts: frame.reactions, mine: nil, version: version, isMineKnown: false))
        case "feed_reply_created":
            guard let reply = frame.reply else { return nil }
            return .replyCreated(reply.reply, replyCount: frame.replyCount ?? 0)
        case "feed_reply_deleted":
            guard let replyId = frame.replyId else { return nil }
            return .replyDeleted(replyID: replyId, replyCount: frame.replyCount ?? 0)
        case "feed_reply_reactions":
            guard let replyId = frame.replyId, let version = frame.reactionsVersion else { return nil }
            return .replyReactions(
                replyID: replyId,
                ReactionSummary(wallCounts: frame.reactions, mine: nil, version: version, isMineKnown: false)
            )
        case "feed_poll":
            return frame.poll.map { .poll($0.poll) }
        default:
            return nil
        }
    }
}

@MainActor
struct FeedRemoteBackend: FeedBackend {
    private let client = APIClient.shared
    private static let timeout: TimeInterval = 20

    var isLive: Bool { true }

    func page(scope: FeedScope, cursor: String?, refresh: FeedRefresh, limit: Int) async throws -> FeedPage {
        var queryItems = [
            URLQueryItem(name: "scope", value: scope.rawValue),
            URLQueryItem(name: "refresh", value: refresh.rawValue),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        if let cursor {
            queryItems.append(URLQueryItem(name: "cursor", value: cursor))
        }
        let response: FeedPageDTO = try await request("feed", method: "GET", queryItems: queryItems, requiresSession: false)
        return FeedPage(
            items: response.items.map(\.post),
            nextCursor: response.nextCursor,
            hasMore: response.hasMore,
            session: response.session,
            seenBoundaryPostID: response.seenBoundaryPostId,
            newCount: response.newCount ?? 0,
            throttled: response.throttled ?? false,
            refreshAfterSeconds: response.refreshAfterSeconds ?? 0
        )
    }

    func posts(ids: [Int]) async throws -> [FeedPost] {
        guard !ids.isEmpty else { return [] }
        let response: FeedItemsDTO = try await request(
            "feed/posts",
            method: "GET",
            queryItems: [URLQueryItem(name: "ids", value: ids.prefix(50).map(String.init).joined(separator: ","))],
            requiresSession: false
        )
        return response.items.map(\.post)
    }

    func post(id: Int) async throws -> FeedPost {
        let response: FeedPostResponseDTO = try await request("feed/posts/\(id)", method: "GET", requiresSession: false)
        return response.post.post
    }

    func create(_ draft: FeedDraft) async throws -> FeedPost {
        let body = CreatePostBody(
            body: draft.text,
            photoIds: draft.photos.filter { $0.video == nil }.map(\.id),
            media: draft.photos.map(\.mediaRef),
            poll: draft.pollOptions.map { CreatePostBody.Poll(options: $0, duration: draft.pollDuration.rawValue) },
            lesson: draft.lesson.map { CreatePostBody.Lesson(subject: $0.subject, kind: $0.kind, when: $0.when, room: $0.room) },
            audience: draft.audience.rawValue,
            replyPolicy: draft.replyPolicy.rawValue,
            clientPostId: draft.clientPostID
        )
        let response: FeedPostDTO = try await request("feed/posts", method: "POST", body: body, successfulStatusCodes: [201])
        return response.post
    }

    func update(postID: Int, text: String, media: [PostPhoto]) async throws -> FeedPost {
        let response: FeedPostDTO = try await request(
            "feed/posts/\(postID)",
            method: "PUT",
            body: UpdatePostBody(
                body: text,
                photoIds: media.filter { $0.video == nil }.map(\.id),
                media: media.map(\.mediaRef)
            )
        )
        return response.post
    }

    func delete(postID: Int) async throws {
        let _: IgnoredResponse = try await request("feed/posts/\(postID)", method: "DELETE")
    }

    func setReaction(postID: Int, emoji: String?) async throws -> ReactionSummary {
        try await reaction("feed/posts/\(postID)/reaction", emoji: emoji)
    }

    func vote(postID: Int, optionID: Int?) async throws -> FeedPoll {
        let endpoint = "feed/posts/\(postID)/vote"
        let response: FeedVoteDTO
        if let optionID {
            response = try await request(endpoint, method: "PUT", body: VoteBody(optionId: optionID))
        } else {
            response = try await request(endpoint, method: "DELETE")
        }
        return response.poll.poll
    }

    func replies(postID: Int, sort: FeedReplySort, offset: Int, limit: Int) async throws -> FeedRepliesPage {
        let response: FeedRepliesDTO = try await request(
            "feed/posts/\(postID)/replies",
            method: "GET",
            queryItems: [
                URLQueryItem(name: "sort", value: sort.rawValue),
                URLQueryItem(name: "offset", value: String(offset)),
                URLQueryItem(name: "limit", value: String(limit))
            ],
            requiresSession: false
        )
        return FeedRepliesPage(
            threads: response.threads.map(\.reply),
            replyCount: response.replyCount,
            capabilities: response.capabilities.capabilities,
            nextOffset: response.hasMore == true ? response.nextOffset : nil
        )
    }

    func createReply(postID: Int, to replyID: Int?, text: String, clientReplyID: String) async throws -> FeedReply {
        let response: FeedReplyDTO = try await request(
            "feed/posts/\(postID)/replies",
            method: "POST",
            body: CreateReplyBody(body: text, replyToId: replyID, clientReplyId: clientReplyID),
            successfulStatusCodes: [201]
        )
        return response.reply
    }

    func deleteReply(replyID: Int) async throws -> Int {
        let response: FeedReplyDeletionDTO = try await request("feed/replies/\(replyID)", method: "DELETE")
        return response.replyCount
    }

    func setReplyReaction(replyID: Int, emoji: String?) async throws -> ReactionSummary {
        try await reaction("feed/replies/\(replyID)/reaction", emoji: emoji)
    }

    func setHidden(postID: Int, hidden: Bool) async throws {
        let _: IgnoredResponse = try await request("feed/posts/\(postID)/hidden", method: hidden ? "PUT" : "DELETE")
    }

    func setMuted(authorID: String, muted: Bool) async throws {
        let _: IgnoredResponse = try await request(
            "feed/authors/\(Self.pathComponent(authorID))/muted",
            method: muted ? "PUT" : "DELETE"
        )
    }

    func mutedAuthors() async throws -> [FeedAuthor] {
        let response: FeedMutedDTO = try await request("feed/muted", method: "GET")
        return response.users.map(\.author)
    }

    func wallPosts(beforeID: Int?, limit: Int) async throws -> FeedWallPage {
        var queryItems = [
            URLQueryItem(name: "scope", value: "forYou"),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        if let beforeID {
            queryItems.append(URLQueryItem(name: "beforeId", value: String(beforeID)))
        }
        let response: FeedWallPageDTO = try await request("feed/walls", method: "GET", queryItems: queryItems, requiresSession: false)
        return FeedWallPage(
            items: response.items.map { item in
                FeedWallItem(
                    post: item.post.post(isViewerSpecific: true),
                    owner: item.owner.author,
                    capabilities: item.capabilities.capabilities
                )
            },
            nextBeforeID: response.hasMore == true ? response.nextBeforeId : nil,
            hasMore: response.hasMore ?? false
        )
    }

    func setFollowing(userID: String, following: Bool) async throws -> Bool {
        let response: SocialFollowDTO = try await request(
            "social/follows/\(Self.pathComponent(userID))",
            method: following ? "PUT" : "DELETE"
        )
        return response.relation.following
    }

    func recordViews(batchID: String, items: [FeedViewRecord]) async throws {
        let body = ViewsBody(
            batchId: batchID,
            items: items.map { .init(postId: $0.postID, dwellMs: $0.dwellMs, position: $0.position, opened: $0.opened) }
        )
        let _: IgnoredResponse = try await request("feed/views", method: "POST", body: body)
    }

    func uploadPhoto(jpegData: Data, progress: @escaping @Sendable (Double) -> Void) async throws -> PostPhoto {
        do {
            let response: FeedUploadedPhotoDTO = try await client.performMultipartUpload(
                endpoint: "feed/photos",
                files: [MultipartFormFile(fieldName: "file", fileName: "photo.jpg", mimeType: "image/jpeg", data: jpegData)],
                successfulStatusCodes: [201],
                progress: progress
            )
            guard let photo = response.photo.photo else { throw URLError(.cannotParseResponse) }
            return photo
        } catch {
            throw Self.feedError(for: error)
        }
    }

    private func reaction(_ endpoint: String, emoji: String?) async throws -> ReactionSummary {
        let response: FeedReactionUpdateDTO
        if let emoji {
            response = try await request(endpoint, method: "PUT", body: ReactionBody(emoji: emoji))
        } else {
            response = try await request(endpoint, method: "DELETE")
        }
        return ReactionSummary(
            wallCounts: response.reactions,
            mine: response.myReaction,
            version: response.reactionsVersion,
            isMineKnown: true
        )
    }

    private func request<Response: Decodable>(
        _ endpoint: String,
        method: String,
        queryItems: [URLQueryItem]? = nil,
        successfulStatusCodes: Set<Int> = [200],
        requiresSession: Bool = true
    ) async throws -> Response {
        try await request(
            endpoint,
            method: method,
            body: nil as EmptyBody?,
            queryItems: queryItems,
            successfulStatusCodes: successfulStatusCodes,
            requiresSession: requiresSession
        )
    }

    private func request<Response: Decodable, Body: Encodable>(
        _ endpoint: String,
        method: String,
        body: Body?,
        queryItems: [URLQueryItem]? = nil,
        successfulStatusCodes: Set<Int> = [200],
        requiresSession: Bool = true
    ) async throws -> Response {
        do {
            return try await client.performRequest(
                endpoint: endpoint,
                method: method,
                body: body,
                queryItems: queryItems,
                timeoutInterval: Self.timeout,
                successfulStatusCodes: successfulStatusCodes,
                requiresAuthenticatedSession: requiresSession
            )
        } catch {
            throw Self.feedError(for: error)
        }
    }

    static func feedError(for error: Error) -> Error {
        if error.isCancellation { return CancellationError() }
        if error is URLError || error is DecodingError { return FeedError.unavailable }
        guard let apiError = error as? APIClientError else { return error }
        switch apiError {
        case .missingSession, .sessionExpired:
            return FeedError.signInRequired
        case .rateLimited:
            return apiError
        case .unsupported:
            return FeedError.unavailable
        case let .httpStatus(status, body):
            if let data = body?.data(using: .utf8),
               let refusal = try? JSONDecoder().decode(FeedRefusalDTO.self, from: data) {
                switch refusal.detail.code {
                case "photo_unavailable", "video_unavailable": return FeedError.photoUnavailable
                case "post_not_found", "reply_not_found", "user_not_found": return FeedError.notFound
                case "feed_session_expired": return FeedError.sessionExpired
                case "sign_in": return FeedError.signInRequired
                default: return FeedError.refused(code: refusal.detail.code, message: refusal.detail.message)
                }
            }
            switch status {
            case 401: return FeedError.signInRequired
            case 404: return FeedError.notFound
            case 409: return FeedError.sessionExpired
            default: return FeedError.unavailable
            }
        }
    }

    private static func pathComponent(_ userID: String) -> String {
        userID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? userID
    }
}
