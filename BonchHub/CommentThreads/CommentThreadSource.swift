import Combine
import UIKit

@MainActor
protocol CommentThreadSource: AnyObject, CommentPhotoUploading {
    var threadID: Int { get }
    var topic: String { get }
    var allowsAnonymousComments: Bool { get }

    var header: CommentThreadHeader { get }
    var commentsCount: Int? { get }

    var composerDenial: String? { get }
    var lead: CommentThreadLead? { get }
    var isSubjectGone: Bool { get }
    var subjectChanges: AnyPublisher<Void, Never> { get }

    func refreshSubject() async

    func page(beforeID: Int?, limit: Int) async throws -> CommentThreadPage
    func create(body: String, isAnonymous: Bool, clientCommentID: String, photoID: Int?) async throws -> ThreadComment
    func delete(commentID: Int) async throws -> CommentDeletion
    func setReaction(commentID: Int, emoji: String?) async throws -> CommentReactionUpdate

    func event(fromTopicFrame data: Data, currentUserID: String?) -> CommentThreadEvent?
    func commentsCountDidChange(_ count: Int)

    func reportContext(for comment: ThreadComment) -> ReportContext
    var missingSubjectMessage: String { get }

    func toggleLeadReaction(_ emoji: String)
    func leadActions(presentingFrom controller: UIViewController) -> [ChatContextMenuAction]
}

@MainActor
protocol CommentPhotoUploading {
    func uploadPhoto(
        jpegData: Data,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> CommentUploadedPhoto
}

struct CommentThreadHeader: Equatable {
    let title: String
    let emptySubtitle: String
    let name: String
    let avatarURL: String?
}

struct CommentThreadLead: Hashable {
    let rowID: String
    let authorName: String
    let body: String
    let createdAt: Date
    let isEdited: Bool
    let photos: [PostPhoto]
    let reactions: ReactionSummary
    let canReact: Bool
}

enum CommentThreadEvent {
    case created(comment: ThreadComment, commentsCount: Int)
    case deleted(commentID: Int, commentsCount: Int)
    case reactions(commentID: Int, reactions: ReactionSummary)
}

protocol UserFacingError: LocalizedError {}
