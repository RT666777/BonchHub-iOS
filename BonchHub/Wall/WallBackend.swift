import Foundation

@MainActor
protocol WallBackend: PostPhotoUploading {
    var isLive: Bool { get }

    func page(ownerUserID: String, beforeID: Int?, limit: Int) async throws -> WallPage
    func post(id: Int) async throws -> (post: WallPost, capabilities: WallCapabilities)
    func create(ownerUserID: String, body: String, photoIDs: [Int], clientPostID: String) async throws -> WallPost
    func update(postID: Int, body: String, photoIDs: [Int]) async throws -> WallPost
    func delete(postID: Int) async throws -> Int
    func setPinned(postID: Int, isPinned: Bool) async throws -> Int?
    func setReaction(postID: Int, emoji: String?) async throws -> ReactionSummary

    func comments(postID: Int, beforeID: Int?, limit: Int) async throws -> (page: CommentThreadPage, capabilities: WallCapabilities)
    func createComment(postID: Int, body: String, photoID: Int?, clientCommentID: String) async throws -> ThreadComment
    func deleteComment(commentID: Int) async throws -> CommentDeletion
    func setCommentReaction(commentID: Int, emoji: String?) async throws -> CommentReactionUpdate
    func uploadCommentPhoto(jpegData: Data, progress: @escaping @Sendable (Double) -> Void) async throws -> CommentUploadedPhoto

    func settings() async throws -> WallSettings
    func updateSettings(_ settings: WallSettings) async throws -> WallSettings
}

@MainActor
enum WallBackendFactory {
    static func make() -> any WallBackend {
        if DemoModeStore.isEnabled {
            return WallDemoBackend.shared
        }
        return WallRemoteBackend()
    }
}
