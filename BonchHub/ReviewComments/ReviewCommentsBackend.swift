import Foundation

@MainActor
protocol ReviewCommentsBackend: CommentPhotoUploading {
    func page(reviewID: Int, beforeID: Int?, limit: Int) async throws -> CommentThreadPage
    func create(
        reviewID: Int,
        body: String,
        isAnonymous: Bool,
        clientCommentID: String,
        photoID: Int?
    ) async throws -> ThreadComment
    func delete(commentID: Int) async throws -> CommentDeletion
    func social(teacherID: Int, reviewIDs: [Int]) async throws -> [Int: ReviewSocialSummary]

    func setReviewReaction(reviewID: Int, emoji: String?) async throws -> ReactionSummary

    func setReaction(commentID: Int, emoji: String?) async throws -> CommentReactionUpdate
}
