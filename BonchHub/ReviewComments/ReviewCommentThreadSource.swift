import Combine
import UIKit

@MainActor
final class ReviewCommentThreadSource: CommentThreadSource {
    let threadID: Int

    private let teacherName: String
    private let teacherAvatarURL: String?
    private let backend: any ReviewCommentsBackend
    private let social: ReviewSocialStore
    private let changes = PassthroughSubject<Void, Never>()
    private var socialSubscription: AnyCancellable?

    init(reviewID: Int, teacherName: String, teacherAvatarURL: String?) {
        threadID = reviewID
        self.teacherName = teacherName
        self.teacherAvatarURL = teacherAvatarURL
        backend = ReviewCommentsBackendFactory.make()
        social = .shared
        socialSubscription = social.$countsByReviewID
            .map { $0[reviewID] }
            .removeDuplicates()
            .sink { [changes] _ in changes.send() }
    }

    var topic: String { "review:\(threadID)" }
    var allowsAnonymousComments: Bool { true }

    var header: CommentThreadHeader {
        CommentThreadHeader(
            title: "Комментарии",
            emptySubtitle: "к отзыву о \(teacherName)",
            name: teacherName,
            avatarURL: teacherAvatarURL
        )
    }

    var commentsCount: Int? { social.count(for: threadID) }

    var composerDenial: String? { nil }
    var lead: CommentThreadLead? { nil }
    var isSubjectGone: Bool { false }
    var subjectChanges: AnyPublisher<Void, Never> { changes.eraseToAnyPublisher() }
    var missingSubjectMessage: String { "Отзыв больше не доступен." }

    func refreshSubject() async {}

    func page(beforeID: Int?, limit: Int) async throws -> CommentThreadPage {
        try await backend.page(reviewID: threadID, beforeID: beforeID, limit: limit)
    }

    func create(body: String, isAnonymous: Bool, clientCommentID: String, photoID: Int?) async throws -> ThreadComment {
        try await backend.create(
            reviewID: threadID,
            body: body,
            isAnonymous: isAnonymous,
            clientCommentID: clientCommentID,
            photoID: photoID
        )
    }

    func delete(commentID: Int) async throws -> CommentDeletion {
        try await backend.delete(commentID: commentID)
    }

    func setReaction(commentID: Int, emoji: String?) async throws -> CommentReactionUpdate {
        try await backend.setReaction(commentID: commentID, emoji: emoji)
    }

    func uploadPhoto(
        jpegData: Data,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> CommentUploadedPhoto {
        try await backend.uploadPhoto(jpegData: jpegData, progress: progress)
    }

    func event(fromTopicFrame data: Data, currentUserID: String?) -> CommentThreadEvent? {
        guard let event = ReviewCommentTopicEvent.decode(from: data, reviewID: threadID, currentUserID: currentUserID) else {
            return nil
        }
        switch event {
        case let .created(comment, commentsCount):
            return .created(comment: comment, commentsCount: commentsCount)
        case let .deleted(commentID, commentsCount):
            return .deleted(commentID: commentID, commentsCount: commentsCount)
        case let .reactions(commentID, reactions):
            return .reactions(commentID: commentID, reactions: reactions)
        case let .reviewReactions(reactions):
            social.applyBroadcast(reactions: reactions, reviewID: threadID)
            return nil
        }
    }

    func commentsCountDidChange(_ count: Int) {
        social.apply(count: count, reviewID: threadID)
    }

    func reportContext(for comment: ThreadComment) -> ReportContext {
        ReportContext(
            subject: "Жалоба на комментарий к отзыву",
            locationType: "teacher_review_comment",
            locationId: String(comment.serverID ?? 0),
            metadata: [
                "review_id": .number(Double(threadID)),
                "comment_id": .number(Double(comment.serverID ?? 0)),
                "comment_author": .string(comment.isAnonymous ? "anonymous" : (comment.authorUserID ?? "")),
                "comment_text_preview": .string(String(comment.body.prefix(500))),
                "comment_photo_url": .string(comment.photo?.fullURL.absoluteString ?? ""),
                "screen": .string("review_comments")
            ],
            descriptionPlaceholder: "Опишите, что не так с этим комментарием...",
            footerText: "Жалоба отправит комментарий на проверку модерацией.",
            successMessage: "Спасибо, комментарий будет проверен модерацией."
        )
    }

    func toggleLeadReaction(_ emoji: String) {}

    func leadActions(presentingFrom controller: UIViewController) -> [ChatContextMenuAction] { [] }
}
