import Foundation

struct WallAuthorDTO: Decodable {
    let userId: String
    let name: String?
    let avatarUrl: String?
    let username: String?

    var author: WallAuthor {
        WallAuthor(
            userID: userId,
            name: name.flatMap { $0.isEmpty ? nil : $0 } ?? "Студент",
            avatarURL: avatarUrl.flatMap { $0.isEmpty ? nil : $0 },
            username: username.flatMap { $0.isEmpty ? nil : $0 }
        )
    }
}

struct WallReactionDTO: Decodable {
    let emoji: String
    let count: Int
}

struct WallPostDTO: Decodable {
    let id: Int
    let ownerUserId: String
    let author: WallAuthorDTO
    let body: String
    let createdAt: String?
    let editedAt: String?
    let editableUntil: String?
    let clientPostId: String?
    let photos: [PostPhotoPayload]?
    let reactions: [WallReactionDTO]?
    let myReaction: String?
    let reactionsVersion: Int?
    let commentsCount: Int?
    let isPinned: Bool?

    func post(isViewerSpecific: Bool) -> WallPost {
        WallPost(
            id: id,
            ownerUserID: ownerUserId,
            author: author.author,
            body: body,
            createdAt: UserMessagingDateFormatter.parse(createdAt) ?? Date(),
            editedAt: editedAt.flatMap { UserMessagingDateFormatter.parse($0) },
            editableUntil: editableUntil.flatMap { UserMessagingDateFormatter.parse($0) },
            clientPostID: clientPostId,
            photos: photos?.compactMap(\.photo) ?? [],
            reactions: ReactionSummary(
                wallCounts: reactions,
                mine: myReaction,
                version: reactionsVersion,
                isMineKnown: isViewerSpecific
            ),
            commentsCount: commentsCount ?? 0,
            isPinned: isPinned ?? false
        )
    }
}

private struct WallDenialDTO: Decodable {
    let code: String
    let message: String
}

struct WallCapabilitiesDTO: Decodable {
    let isOwner: Bool
    let isModerator: Bool?
    let canPost: Bool
    fileprivate let postDenial: WallDenialDTO?
    let canComment: Bool
    fileprivate let commentDenial: WallDenialDTO?
    let canReact: Bool

    var capabilities: WallCapabilities {
        WallCapabilities(
            isOwner: isOwner,
            isModerator: isModerator ?? false,
            canPost: canPost,
            postDenial: postDenial.map { WallDenial(code: $0.code, message: $0.message) },
            canComment: canComment,
            commentDenial: commentDenial.map { WallDenial(code: $0.code, message: $0.message) },
            canReact: canReact
        )
    }
}

private struct WallSettingsDTO: Codable {
    let whoCanPost: String
    let whoCanComment: String

    var settings: WallSettings {
        WallSettings(
            whoCanPost: WallAudience(rawValue: whoCanPost) ?? .everyone,
            whoCanComment: WallAudience(rawValue: whoCanComment) ?? .everyone
        )
    }
}

private struct WallPageDTO: Decodable {
    let ownerUserId: String
    let capabilities: WallCapabilitiesDTO
    let settings: WallSettingsDTO?
    let pinned: WallPostDTO?
    let posts: [WallPostDTO]
    let postsCount: Int?
    let nextBeforeId: Int?
    let hasMore: Bool
}

private struct WallPostResponseDTO: Decodable {
    let post: WallPostDTO
    let capabilities: WallCapabilitiesDTO
}

private struct WallDeletionDTO: Decodable {
    let postsCount: Int
}

private struct WallPinDTO: Decodable {
    let pinnedPostId: Int?
}

private struct WallReactionUpdateDTO: Decodable {
    let reactions: [WallReactionDTO]
    let myReaction: String?
    let reactionsVersion: Int
}

private struct WallCommentPhotoDTO: Decodable {
    let id: Int
    let url: String
    let previewUrl: String
    let width: Int
    let height: Int
    let placeholder: String?
}

struct WallCommentDTO: Decodable {
    let id: Int
    let postId: Int
    let body: String
    let createdAt: String?
    let isDeleted: Bool
    let clientCommentId: String?
    let author: WallAuthorDTO
    let isMine: Bool
    fileprivate let photo: WallCommentPhotoDTO?
    let reactions: [WallReactionDTO]?
    let myReaction: String?
    let reactionsVersion: Int?

    func comment(currentUserID: String?, isViewerSpecific: Bool) -> ThreadComment {
        ThreadComment(
            serverID: id,
            threadID: postId,
            clientCommentID: clientCommentId.flatMap { $0.isEmpty ? nil : $0 },
            authorUserID: author.userId,
            authorName: author.author.name,
            body: body,
            createdAt: UserMessagingDateFormatter.parse(createdAt) ?? Date(),
            isAnonymous: false,
            isDeleted: isDeleted,
            isMine: isMine || (currentUserID != nil && author.userId == currentUserID),
            isPending: false,
            photo: isDeleted ? nil : photo.flatMap(CommentPhoto.init(wall:)),
            reactions: ReactionSummary(
                wallCounts: isDeleted ? [] : reactions,
                mine: isDeleted ? nil : myReaction,
                version: reactionsVersion,
                isMineKnown: isViewerSpecific || isDeleted
            )
        )
    }
}

private struct WallCommentsPageDTO: Decodable {
    let comments: [WallCommentDTO]
    let nextBeforeId: Int?
    let hasMore: Bool
    let capabilities: WallCapabilitiesDTO
}

private struct WallCommentDeletionDTO: Decodable {
    let postId: Int
    let commentId: Int
    let commentsCount: Int
}

private struct WallCommentReactionUpdateDTO: Decodable {
    let postId: Int
    let commentId: Int
    let reactions: [WallReactionDTO]
    let myReaction: String?
    let reactionsVersion: Int
}

private struct WallUploadedPhotoDTO: Decodable {
    let photoId: Int
    let photo: PostPhotoPayload
}

private struct WallUploadedCommentPhotoDTO: Decodable {
    let photoId: Int
    let photo: WallCommentPhotoDTO
}

private struct WallRefusalDTO: Decodable {
    struct Detail: Decodable {
        let code: String
        let message: String
    }

    let detail: Detail
}

private struct PostContentBody: Encodable {
    let body: String
    let photoIds: [Int]
}

private struct CreatePostBody: Encodable {
    let body: String
    let photoIds: [Int]
    let clientPostId: String
}

private struct CreateCommentBody: Encodable {
    let body: String
    let photoId: Int?
    let clientCommentId: String
}

private struct ReactionBody: Encodable {
    let emoji: String
}

extension ReactionSummary {
    init(wallCounts: [WallReactionDTO]?, mine: String?, version: Int?, isMineKnown: Bool) {
        self.init(
            counts: (wallCounts ?? [])
                .filter { $0.count > 0 }
                .map { ReactionCount(emoji: ChatReactionCatalog.canonical($0.emoji), count: $0.count) },
            mine: mine.map(ChatReactionCatalog.canonical),
            version: version ?? 0,
            isMineKnown: isMineKnown
        )
    }
}

private extension CommentPhoto {
    nonisolated init?(wall dto: WallCommentPhotoDTO) {
        guard let fullURL = URL(string: dto.url),
              let previewURL = URL(string: dto.previewUrl),
              dto.width > 0, dto.height > 0 else {
            return nil
        }
        self.init(
            source: .remote(
                id: dto.id,
                fullURL: fullURL,
                previewURL: previewURL,
                placeholder: dto.placeholder.flatMap { Data(base64Encoded: $0) }
            ),
            pixelWidth: dto.width,
            pixelHeight: dto.height
        )
    }
}

extension WallEvent {
    private struct Frame: Decodable {
        let type: String
        let ownerUserId: String?
        let post: WallPostDTO?
        let postId: Int?
        let postsCount: Int?
        let pinnedPostId: Int?
        let reactions: [WallReactionDTO]?
        let reactionsVersion: Int?
        let commentsCount: Int?
    }

    static func decode(from data: Data, ownerUserID: String) -> WallEvent? {
        guard let frame = try? JSONDecoder().decode(Frame.self, from: data),
              frame.ownerUserId == ownerUserID else {
            return nil
        }
        switch frame.type {
        case "wall_post_created":
            guard let post = frame.post else { return nil }
            return .created(post.post(isViewerSpecific: false), postsCount: frame.postsCount ?? 0)
        case "wall_post_updated":
            guard let post = frame.post else { return nil }
            return .updated(post.post(isViewerSpecific: false))
        case "wall_post_deleted":
            guard let postId = frame.postId else { return nil }
            return .deleted(postID: postId, postsCount: frame.postsCount ?? 0)
        case "wall_post_pinned":
            return .pinned(postID: frame.pinnedPostId)
        case "wall_post_reactions":
            guard let postId = frame.postId, let version = frame.reactionsVersion else { return nil }
            return .reactions(
                postID: postId,
                ReactionSummary(wallCounts: frame.reactions, mine: nil, version: version, isMineKnown: false)
            )
        case "wall_post_comments":
            guard let postId = frame.postId, let count = frame.commentsCount else { return nil }
            return .commentsCount(postID: postId, count: count)
        case "wall_capabilities_changed":
            return .capabilitiesChanged
        default:
            return nil
        }
    }
}

enum WallPostThreadEvent {
    case comment(CommentThreadEvent)
    case postUpdated(WallPost)
    case postReactions(ReactionSummary)
    case postDeleted

    private struct Frame: Decodable {
        let type: String
        let postId: Int?
        let comment: WallCommentDTO?
        let commentId: Int?
        let commentsCount: Int?
        let post: WallPostDTO?
        let reactions: [WallReactionDTO]?
        let reactionsVersion: Int?
    }

    static func decode(from data: Data, postID: Int, currentUserID: String?) -> WallPostThreadEvent? {
        guard let frame = try? JSONDecoder().decode(Frame.self, from: data) else { return nil }
        guard frame.postId == postID || frame.post?.id == postID else { return nil }

        switch frame.type {
        case "wall_comment_created":
            guard let dto = frame.comment else { return nil }
            return .comment(.created(
                comment: dto.comment(currentUserID: currentUserID, isViewerSpecific: false),
                commentsCount: frame.commentsCount ?? 0
            ))
        case "wall_comment_deleted":
            guard let commentId = frame.commentId else { return nil }
            return .comment(.deleted(commentID: commentId, commentsCount: frame.commentsCount ?? 0))
        case "wall_comment_reactions":
            guard let commentId = frame.commentId, let version = frame.reactionsVersion else { return nil }
            return .comment(.reactions(
                commentID: commentId,
                reactions: ReactionSummary(wallCounts: frame.reactions, mine: nil, version: version, isMineKnown: false)
            ))
        case "wall_post_updated":
            guard let post = frame.post else { return nil }
            return .postUpdated(post.post(isViewerSpecific: false))
        case "wall_post_reactions":
            guard let version = frame.reactionsVersion else { return nil }
            return .postReactions(ReactionSummary(wallCounts: frame.reactions, mine: nil, version: version, isMineKnown: false))
        case "wall_post_deleted":
            return .postDeleted
        default:
            return nil
        }
    }
}

@MainActor
struct WallRemoteBackend: WallBackend {
    private let client = APIClient.shared
    private static let timeout: TimeInterval = 20

    var isLive: Bool { true }

    private var currentUserID: String? { client.authenticatedUserId }

    func page(ownerUserID: String, beforeID: Int?, limit: Int) async throws -> WallPage {
        var queryItems = [URLQueryItem(name: "limit", value: String(limit))]
        if let beforeID {
            queryItems.append(URLQueryItem(name: "beforeId", value: String(beforeID)))
        }
        let response: WallPageDTO = try await request(
            "wall/users/\(Self.pathComponent(ownerUserID))",
            method: "GET",
            queryItems: queryItems,
            requiresSession: false
        )
        return WallPage(
            ownerUserID: response.ownerUserId,
            capabilities: response.capabilities.capabilities,
            settings: response.settings?.settings,
            pinned: response.pinned?.post(isViewerSpecific: true),
            posts: response.posts.map { $0.post(isViewerSpecific: true) },
            postsCount: response.postsCount,
            nextBeforeID: response.nextBeforeId,
            hasMore: response.hasMore
        )
    }

    func post(id: Int) async throws -> (post: WallPost, capabilities: WallCapabilities) {
        let response: WallPostResponseDTO = try await request("wall/posts/\(id)", method: "GET", requiresSession: false)
        return (response.post.post(isViewerSpecific: true), response.capabilities.capabilities)
    }

    func create(ownerUserID: String, body: String, photoIDs: [Int], clientPostID: String) async throws -> WallPost {
        let response: WallPostDTO = try await request(
            "wall/users/\(Self.pathComponent(ownerUserID))/posts",
            method: "POST",
            body: CreatePostBody(body: body, photoIds: photoIDs, clientPostId: clientPostID),
            successfulStatusCodes: [201]
        )
        return response.post(isViewerSpecific: true)
    }

    func update(postID: Int, body: String, photoIDs: [Int]) async throws -> WallPost {
        let response: WallPostDTO = try await request(
            "wall/posts/\(postID)",
            method: "PUT",
            body: PostContentBody(body: body, photoIds: photoIDs)
        )
        return response.post(isViewerSpecific: true)
    }

    func delete(postID: Int) async throws -> Int {
        let response: WallDeletionDTO = try await request("wall/posts/\(postID)", method: "DELETE")
        return response.postsCount
    }

    func setPinned(postID: Int, isPinned: Bool) async throws -> Int? {
        let response: WallPinDTO = try await request("wall/posts/\(postID)/pin", method: isPinned ? "PUT" : "DELETE")
        return response.pinnedPostId
    }

    func setReaction(postID: Int, emoji: String?) async throws -> ReactionSummary {
        let endpoint = "wall/posts/\(postID)/reaction"
        let response: WallReactionUpdateDTO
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

    func comments(postID: Int, beforeID: Int?, limit: Int) async throws -> (page: CommentThreadPage, capabilities: WallCapabilities) {
        var queryItems = [URLQueryItem(name: "limit", value: String(limit))]
        if let beforeID {
            queryItems.append(URLQueryItem(name: "beforeId", value: String(beforeID)))
        }
        let response: WallCommentsPageDTO = try await request(
            "wall/posts/\(postID)/comments",
            method: "GET",
            queryItems: queryItems,
            requiresSession: false
        )
        let currentUserID = self.currentUserID
        return (
            CommentThreadPage(
                comments: response.comments.map { $0.comment(currentUserID: currentUserID, isViewerSpecific: true) },
                nextBeforeID: response.nextBeforeId,
                hasMore: response.hasMore
            ),
            response.capabilities.capabilities
        )
    }

    func createComment(postID: Int, body: String, photoID: Int?, clientCommentID: String) async throws -> ThreadComment {
        let response: WallCommentDTO = try await request(
            "wall/posts/\(postID)/comments",
            method: "POST",
            body: CreateCommentBody(body: body, photoId: photoID, clientCommentId: clientCommentID),
            successfulStatusCodes: [201]
        )
        return response.comment(currentUserID: currentUserID, isViewerSpecific: true)
    }

    func deleteComment(commentID: Int) async throws -> CommentDeletion {
        let response: WallCommentDeletionDTO = try await request("wall/comments/\(commentID)", method: "DELETE")
        return CommentDeletion(threadID: response.postId, commentID: response.commentId, commentsCount: response.commentsCount)
    }

    func setCommentReaction(commentID: Int, emoji: String?) async throws -> CommentReactionUpdate {
        let endpoint = "wall/comments/\(commentID)/reaction"
        let response: WallCommentReactionUpdateDTO
        if let emoji {
            response = try await request(endpoint, method: "PUT", body: ReactionBody(emoji: emoji))
        } else {
            response = try await request(endpoint, method: "DELETE")
        }
        return CommentReactionUpdate(
            threadID: response.postId,
            commentID: response.commentId,
            reactions: ReactionSummary(
                wallCounts: response.reactions,
                mine: response.myReaction,
                version: response.reactionsVersion,
                isMineKnown: true
            )
        )
    }

    func uploadPhoto(jpegData: Data, progress: @escaping @Sendable (Double) -> Void) async throws -> PostPhoto {
        do {
            let response: WallUploadedPhotoDTO = try await client.performMultipartUpload(
                endpoint: "wall/photos",
                files: [MultipartFormFile(fieldName: "file", fileName: "photo.jpg", mimeType: "image/jpeg", data: jpegData)],
                successfulStatusCodes: [201],
                progress: progress
            )
            guard let photo = response.photo.photo else { throw URLError(.cannotParseResponse) }
            return photo
        } catch {
            throw Self.wallError(for: error)
        }
    }

    func uploadCommentPhoto(jpegData: Data, progress: @escaping @Sendable (Double) -> Void) async throws -> CommentUploadedPhoto {
        do {
            let response: WallUploadedCommentPhotoDTO = try await client.performMultipartUpload(
                endpoint: "wall/comment_photos",
                files: [MultipartFormFile(fieldName: "file", fileName: "photo.jpg", mimeType: "image/jpeg", data: jpegData)],
                successfulStatusCodes: [201],
                progress: progress
            )
            guard let photo = CommentPhoto(wall: response.photo) else { throw URLError(.cannotParseResponse) }
            return CommentUploadedPhoto(photoID: response.photoId, photo: photo)
        } catch {
            throw Self.wallError(for: error)
        }
    }

    func settings() async throws -> WallSettings {
        let response: WallSettingsDTO = try await request("wall/settings", method: "GET")
        return response.settings
    }

    func updateSettings(_ settings: WallSettings) async throws -> WallSettings {
        let response: WallSettingsDTO = try await request(
            "wall/settings",
            method: "PUT",
            body: WallSettingsDTO(whoCanPost: settings.whoCanPost.rawValue, whoCanComment: settings.whoCanComment.rawValue)
        )
        return response.settings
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
            throw Self.wallError(for: error)
        }
    }

    static func wallError(for error: Error) -> Error {
        if error.isCancellation { return CancellationError() }
        if error is URLError || error is DecodingError { return WallError.unavailable }
        guard let apiError = error as? APIClientError else { return error }
        switch apiError {
        case .missingSession, .sessionExpired:
            return WallError.signInRequired
        case .rateLimited:
            return apiError
        case .unsupported:
            return WallError.unavailable
        case let .httpStatus(status, body):
            if let data = body?.data(using: .utf8),
               let refusal = try? JSONDecoder().decode(WallRefusalDTO.self, from: data) {
                switch refusal.detail.code {
                case "photo_unavailable": return WallError.photoUnavailable
                case "post_not_found", "wall_not_found": return WallError.notFound
                default: return WallError.refused(code: refusal.detail.code, message: refusal.detail.message)
                }
            }
            switch status {
            case 401: return WallError.signInRequired
            case 404: return WallError.notFound
            default: return WallError.unavailable
            }
        }
    }

    private static func pathComponent(_ userID: String) -> String {
        userID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? userID
    }
}
