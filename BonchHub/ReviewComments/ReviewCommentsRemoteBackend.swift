import Foundation

private struct ReviewCommentAuthorDTO: Decodable {
    let userId: String?
    let name: String?
}

private struct ReviewCommentPhotoDTO: Decodable {
    let id: Int
    let url: String
    let previewUrl: String
    let width: Int
    let height: Int
    let placeholder: String?
}

private struct ReviewCommentReactionDTO: Decodable {
    let emoji: String
    let count: Int
}

struct ReviewCommentDTO: Decodable {
    let id: Int
    let reviewId: Int
    let body: String
    let createdAt: String?
    let isAnonymous: Bool
    let isDeleted: Bool
    let clientCommentId: String?
    let isMine: Bool
    fileprivate let author: ReviewCommentAuthorDTO
    fileprivate let photo: ReviewCommentPhotoDTO?
    fileprivate let reactions: [ReviewCommentReactionDTO]?
    let myReaction: String?
    let reactionsVersion: Int?
}

private struct ReviewCommentsPageDTO: Decodable {
    let comments: [ReviewCommentDTO]
    let nextBeforeId: Int?
    let hasMore: Bool
}

private struct ReviewCommentDeletionDTO: Decodable {
    let reviewId: Int
    let commentId: Int
    let commentsCount: Int
}

private struct ReviewSocialItemDTO: Decodable {
    let reviewId: Int
    let commentsCount: Int
    fileprivate let reactions: [ReviewCommentReactionDTO]?
    let myReaction: String?
    let reactionsVersion: Int?
}

private struct ReviewReactionUpdateDTO: Decodable {
    let reviewId: Int
    fileprivate let reactions: [ReviewCommentReactionDTO]
    let myReaction: String?
    let reactionsVersion: Int
}

private struct ReviewSocialDTO: Decodable {
    let items: [ReviewSocialItemDTO]
}

private struct CreateReviewCommentRequest: Encodable {
    let body: String
    let isAnonymous: Bool
    let clientCommentId: String
    let photoId: Int?
}

private struct SetCommentReactionRequest: Encodable {
    let emoji: String
}

private struct CommentReactionUpdateDTO: Decodable {
    let reviewId: Int
    let commentId: Int
    fileprivate let reactions: [ReviewCommentReactionDTO]
    let myReaction: String?
    let reactionsVersion: Int
}

private struct UploadedCommentPhotoDTO: Decodable {
    let photoId: Int
    fileprivate let photo: ReviewCommentPhotoDTO
}

private extension CommentPhoto {
    init?(dto: ReviewCommentPhotoDTO?) {
        guard let dto,
              let fullURL = URL(string: dto.url),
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

private extension ReactionSummary {
    init(counts: [ReviewCommentReactionDTO]?, mine: String?, version: Int?, isMineKnown: Bool) {
        self.init(
            counts: (counts ?? [])
                .filter { $0.count > 0 }
                .map { ReactionCount(emoji: ChatReactionCatalog.canonical($0.emoji), count: $0.count) },
            mine: mine.map(ChatReactionCatalog.canonical),
            version: version ?? 0,
            isMineKnown: isMineKnown
        )
    }
}

extension ThreadComment {
    fileprivate init(dto: ReviewCommentDTO, currentUserID: String?, isViewerSpecific: Bool) {
        let authorUserID = dto.author.userId.flatMap { $0.isEmpty ? nil : $0 }

        self.init(
            serverID: dto.id,
            threadID: dto.reviewId,
            clientCommentID: dto.clientCommentId.flatMap { $0.isEmpty ? nil : $0 },
            authorUserID: authorUserID,
            authorName: dto.author.name.flatMap { $0.isEmpty ? nil : $0 } ?? "Студент",
            body: dto.body,
            createdAt: UserMessagingDateFormatter.parse(dto.createdAt) ?? Date(),
            isAnonymous: dto.isAnonymous,
            isDeleted: dto.isDeleted,
            isMine: dto.isMine || (authorUserID != nil && authorUserID == currentUserID),
            isPending: false,
            photo: dto.isDeleted ? nil : CommentPhoto(dto: dto.photo),
            reactions: ReactionSummary(
                counts: dto.isDeleted ? [] : dto.reactions,
                mine: dto.isDeleted ? nil : dto.myReaction,
                version: dto.reactionsVersion,
                isMineKnown: isViewerSpecific || dto.isDeleted
            )
        )
    }
}

enum ReviewCommentTopicEvent {
    case created(comment: ThreadComment, commentsCount: Int)
    case deleted(commentID: Int, commentsCount: Int)
    case reactions(commentID: Int, reactions: ReactionSummary)
    case reviewReactions(ReactionSummary)

    private struct Frame: Decodable {
        let type: String
        let reviewId: Int
        let comment: ReviewCommentDTO?
        let commentId: Int?
        let commentsCount: Int?
        fileprivate let reactions: [ReviewCommentReactionDTO]?
        let reactionsVersion: Int?
    }

    static func decode(from data: Data, reviewID: Int, currentUserID: String?) -> ReviewCommentTopicEvent? {
        guard let frame = try? JSONDecoder().decode(Frame.self, from: data),
              frame.reviewId == reviewID else {
            return nil
        }

        switch frame.type {
        case "review_comment_created":
            guard let dto = frame.comment else { return nil }
            return .created(
                comment: ThreadComment(dto: dto, currentUserID: currentUserID, isViewerSpecific: false),
                commentsCount: frame.commentsCount ?? 0
            )
        case "review_comment_deleted":
            guard let commentId = frame.commentId else { return nil }
            return .deleted(commentID: commentId, commentsCount: frame.commentsCount ?? 0)
        case "review_comment_reactions":
            guard let commentId = frame.commentId, let version = frame.reactionsVersion else { return nil }
            return .reactions(
                commentID: commentId,
                reactions: ReactionSummary(
                    counts: frame.reactions,
                    mine: nil,
                    version: version,
                    isMineKnown: false
                )
            )
        case "review_reactions":
            guard let version = frame.reactionsVersion else { return nil }
            return .reviewReactions(ReactionSummary(
                counts: frame.reactions,
                mine: nil,
                version: version,
                isMineKnown: false
            ))
        default:
            return nil
        }
    }
}

@MainActor
struct ReviewCommentsRemoteBackend: ReviewCommentsBackend {
    private let client = APIClient.shared

    private var currentUserID: String? { client.authenticatedUserId }

    func page(reviewID: Int, beforeID: Int?, limit: Int) async throws -> CommentThreadPage {
        var queryItems = [URLQueryItem(name: "limit", value: String(limit))]
        if let beforeID {
            queryItems.append(URLQueryItem(name: "beforeId", value: String(beforeID)))
        }

        let response: ReviewCommentsPageDTO = try await client.performRequest(
            endpoint: "teacher_reviews/\(reviewID)/comments",
            method: "GET",
            body: nil as EmptyBody?,
            queryItems: queryItems
        )

        let currentUserID = self.currentUserID
        return CommentThreadPage(
            comments: response.comments.map {
                ThreadComment(dto: $0, currentUserID: currentUserID, isViewerSpecific: true)
            },
            nextBeforeID: response.nextBeforeId,
            hasMore: response.hasMore
        )
    }

    func create(
        reviewID: Int,
        body: String,
        isAnonymous: Bool,
        clientCommentID: String,
        photoID: Int?
    ) async throws -> ThreadComment {
        let response: ReviewCommentDTO = try await client.performRequest(
            endpoint: "teacher_reviews/\(reviewID)/comments",
            body: CreateReviewCommentRequest(
                body: body,
                isAnonymous: isAnonymous,
                clientCommentId: clientCommentID,
                photoId: photoID
            ),
            successfulStatusCodes: [201],
            requiresAuthenticatedSession: true
        )
        return ThreadComment(dto: response, currentUserID: currentUserID, isViewerSpecific: true)
    }

    func delete(commentID: Int) async throws -> CommentDeletion {
        let response: ReviewCommentDeletionDTO = try await client.performRequest(
            endpoint: "teacher_reviews/comments/\(commentID)",
            method: "DELETE",
            body: nil as EmptyBody?,
            requiresAuthenticatedSession: true
        )
        return CommentDeletion(
            threadID: response.reviewId,
            commentID: response.commentId,
            commentsCount: response.commentsCount
        )
    }

    func social(teacherID: Int, reviewIDs: [Int]) async throws -> [Int: ReviewSocialSummary] {
        let response: ReviewSocialDTO = try await client.performRequest(
            endpoint: "teacher_reviews/social",
            method: "GET",
            body: nil as EmptyBody?,
            queryItems: [URLQueryItem(name: "teacherId", value: String(teacherID))]
        )
        return Dictionary(
            response.items.map { item in
                (item.reviewId, ReviewSocialSummary(
                    commentsCount: item.commentsCount,
                    reactions: ReactionSummary(
                        counts: item.reactions,
                        mine: item.myReaction,
                        version: item.reactionsVersion,
                        isMineKnown: true
                    )
                ))
            },
            uniquingKeysWith: { _, last in last }
        )
    }

    func setReviewReaction(reviewID: Int, emoji: String?) async throws -> ReactionSummary {
        let endpoint = "teacher_reviews/\(reviewID)/reaction"
        let response: ReviewReactionUpdateDTO
        if let emoji {
            response = try await client.performRequest(
                endpoint: endpoint,
                method: "PUT",
                body: SetCommentReactionRequest(emoji: emoji),
                requiresAuthenticatedSession: true
            )
        } else {
            response = try await client.performRequest(
                endpoint: endpoint,
                method: "DELETE",
                body: nil as EmptyBody?,
                requiresAuthenticatedSession: true
            )
        }
        return ReactionSummary(
            counts: response.reactions,
            mine: response.myReaction,
            version: response.reactionsVersion,
            isMineKnown: true
        )
    }

    func setReaction(commentID: Int, emoji: String?) async throws -> CommentReactionUpdate {
        let endpoint = "teacher_reviews/comments/\(commentID)/reaction"
        let response: CommentReactionUpdateDTO
        if let emoji {
            response = try await client.performRequest(
                endpoint: endpoint,
                method: "PUT",
                body: SetCommentReactionRequest(emoji: emoji),
                requiresAuthenticatedSession: true
            )
        } else {
            response = try await client.performRequest(
                endpoint: endpoint,
                method: "DELETE",
                body: nil as EmptyBody?,
                requiresAuthenticatedSession: true
            )
        }

        return CommentReactionUpdate(
            threadID: response.reviewId,
            commentID: response.commentId,
            reactions: ReactionSummary(
                counts: response.reactions,
                mine: response.myReaction,
                version: response.reactionsVersion,
                isMineKnown: true
            )
        )
    }

    func uploadPhoto(
        jpegData: Data,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> CommentUploadedPhoto {
        let response: UploadedCommentPhotoDTO = try await client.performMultipartUpload(
            endpoint: "teacher_reviews/comment_photos",
            files: [
                MultipartFormFile(
                    fieldName: "file",
                    fileName: "photo.jpg",
                    mimeType: "image/jpeg",
                    data: jpegData
                )
            ],
            successfulStatusCodes: [201],
            progress: progress
        )
        guard let photo = CommentPhoto(dto: response.photo) else {
            throw URLError(.cannotParseResponse)
        }
        return CommentUploadedPhoto(photoID: response.photoId, photo: photo)
    }
}
