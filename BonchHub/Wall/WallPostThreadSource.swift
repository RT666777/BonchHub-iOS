import Combine
import SwiftUI

@MainActor
final class WallPostThreadSource: CommentThreadSource {
    let threadID: Int

    private let backend: any WallBackend
    private let store: WallPostStore
    private var capabilities: WallCapabilities = .unknown
    private(set) var isSubjectGone = false
    private let changes = PassthroughSubject<Void, Never>()
    private var storeSubscription: AnyCancellable?

    init(postID: Int, store: WallPostStore? = nil) {
        threadID = postID
        let store = store ?? .shared
        self.store = store
        backend = WallBackendFactory.make()
        storeSubscription = store.$posts
            .map { $0[postID] }
            .removeDuplicates()
            .dropFirst()
            .sink { [changes] _ in changes.send() }
    }

    private var post: WallPost? { store.post(id: threadID) }
    private var viewerID: String? { APIClient.shared.authenticatedUserId }

    var topic: String { "wall-post:\(threadID)" }
    var allowsAnonymousComments: Bool { false }

    var header: CommentThreadHeader {
        let author = post?.author
        let firstName = author?.name.split(separator: " ").first.map(String.init) ?? ""
        return CommentThreadHeader(
            title: "Комментарии",
            emptySubtitle: firstName.isEmpty ? "к записи на стене" : "к записи \(firstName)",
            name: author?.name ?? "Запись",
            avatarURL: author?.avatarURL
        )
    }

    var commentsCount: Int? { post?.commentsCount }

    var composerDenial: String? {
        guard capabilities != .unknown else { return "Загрузка…" }
        guard !capabilities.canComment else { return nil }
        return capabilities.commentDenial?.message ?? "Комментировать эту запись нельзя."
    }

    var lead: CommentThreadLead? {
        guard let post, !isSubjectGone else { return nil }
        return CommentThreadLead(
            rowID: "post:\(post.id)",
            authorName: post.author.name,
            body: post.body,
            createdAt: post.createdAt,
            isEdited: post.editedAt != nil,
            photos: post.photos,
            reactions: post.reactions,
            canReact: capabilities.canReact
        )
    }

    var subjectChanges: AnyPublisher<Void, Never> { changes.eraseToAnyPublisher() }
    var missingSubjectMessage: String { "Запись удалена или недоступна." }

    func refreshSubject() async {
        do {
            let (post, capabilities) = try await backend.post(id: threadID)
            store.merge([post])
            self.capabilities = capabilities
            changes.send()
        } catch WallError.notFound {
            markGone()
        } catch {
        }
    }

    func page(beforeID: Int?, limit: Int) async throws -> CommentThreadPage {
        do {
            let (page, capabilities) = try await backend.comments(postID: threadID, beforeID: beforeID, limit: limit)
            if self.capabilities != capabilities {
                self.capabilities = capabilities
                changes.send()
            }
            return page
        } catch WallError.notFound {
            markGone()
            throw WallError.notFound
        }
    }

    func create(body: String, isAnonymous: Bool, clientCommentID: String, photoID: Int?) async throws -> ThreadComment {
        try await backend.createComment(postID: threadID, body: body, photoID: photoID, clientCommentID: clientCommentID)
    }

    func delete(commentID: Int) async throws -> CommentDeletion {
        try await backend.deleteComment(commentID: commentID)
    }

    func setReaction(commentID: Int, emoji: String?) async throws -> CommentReactionUpdate {
        try await backend.setCommentReaction(commentID: commentID, emoji: emoji)
    }

    func uploadPhoto(jpegData: Data, progress: @escaping @Sendable (Double) -> Void) async throws -> CommentUploadedPhoto {
        try await backend.uploadCommentPhoto(jpegData: jpegData, progress: progress)
    }

    func event(fromTopicFrame data: Data, currentUserID: String?) -> CommentThreadEvent? {
        guard let event = WallPostThreadEvent.decode(from: data, postID: threadID, currentUserID: currentUserID) else {
            return nil
        }
        switch event {
        case let .comment(commentEvent):
            return commentEvent
        case let .postUpdated(post):
            store.merge([post])
        case let .postReactions(reactions):
            store.applyBroadcast(reactions: reactions, postID: threadID)
        case .postDeleted:
            markGone()
        }
        return nil
    }

    func commentsCountDidChange(_ count: Int) {
        store.applyCommentsCount(count, postID: threadID)
    }

    func reportContext(for comment: ThreadComment) -> ReportContext {
        ReportContext(
            subject: "Жалоба на комментарий на стене",
            locationType: "wall_comment",
            locationId: String(comment.serverID ?? 0),
            metadata: [
                "post_id": .number(Double(threadID)),
                "comment_id": .number(Double(comment.serverID ?? 0)),
                "comment_author": .string(comment.authorUserID ?? ""),
                "comment_text_preview": .string(String(comment.body.prefix(500))),
                "comment_photo_url": .string(comment.photo?.fullURL.absoluteString ?? ""),
                "screen": .string("wall_comments")
            ],
            descriptionPlaceholder: "Опишите, что не так с этим комментарием...",
            footerText: "Жалоба отправит комментарий на проверку модерацией.",
            successMessage: "Спасибо, комментарий будет проверен модерацией."
        )
    }

    func toggleLeadReaction(_ emoji: String) {
        guard capabilities.canReact else { return }
        store.toggleReaction(emoji, postID: threadID)
    }

    func leadActions(presentingFrom controller: UIViewController) -> [ChatContextMenuAction] {
        guard let post else { return [] }
        var actions: [ChatContextMenuAction] = []
        if capabilities.canDelete(post, viewerID: viewerID) {
            actions.append(ChatContextMenuAction(title: "Удалить", systemImage: "trash", isDestructive: true) { [weak self, weak controller] in
                guard let self, let controller else { return }
                self.confirmDeletion(of: post, from: controller)
            })
        }
        if !post.isAuthored(by: viewerID), viewerID != nil {
            actions.append(ChatContextMenuAction(
                title: "Пожаловаться",
                systemImage: "exclamationmark.bubble",
                isDestructive: true
            ) { [weak controller] in
                guard let controller else { return }
                let context = WallReport.postContext(post)
                controller.view.endEditing(true)
                controller.present(UIHostingController(rootView: ReportSheet(context: context) { _ in }), animated: true)
            })
        }
        return actions
    }

    private func confirmDeletion(of post: WallPost, from controller: UIViewController) {
        let alert = UIAlertController(
            title: "Удалить запись?",
            message: "Вместе с ней удалятся комментарии и реакции.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel))
        alert.addAction(UIAlertAction(title: "Удалить", style: .destructive) { [weak self, weak controller] _ in
            guard let self else { return }
            Task {
                do {
                    _ = try await self.backend.delete(postID: post.id)
                    self.markGone()
                } catch {
                    guard !error.isCancellation, !error.isShownAsRateLimitAlert, let controller else { return }
                    let failure = UIAlertController(
                        title: nil,
                        message: (error as? any UserFacingError)?.errorDescription ?? "Не удалось удалить запись.",
                        preferredStyle: .alert
                    )
                    failure.addAction(UIAlertAction(title: "Понятно", style: .cancel))
                    controller.present(failure, animated: true)
                }
            }
        })
        controller.present(alert, animated: true)
    }

    private func markGone() {
        guard !isSubjectGone else { return }
        isSubjectGone = true
        store.remove(postID: threadID)
        changes.send()
    }
}

enum WallReport {
    static func postContext(_ post: WallPost) -> ReportContext {
        ReportContext(
            subject: "Жалоба на запись на стене",
            locationType: "wall_post",
            locationId: String(post.id),
            metadata: [
                "post_id": .number(Double(post.id)),
                "wall_owner": .string(post.ownerUserID),
                "post_author": .string(post.author.userID),
                "post_text_preview": .string(String(post.body.prefix(500))),
                "post_photo_urls": .string(post.photos.map(\.fullURL.absoluteString).joined(separator: " ")),
                "screen": .string("wall")
            ],
            descriptionPlaceholder: "Опишите, что не так с этой записью...",
            footerText: "Жалоба отправит запись на проверку модерацией.",
            successMessage: "Спасибо, запись будет проверена модерацией."
        )
    }
}

struct WallPostLinkRequest: Identifiable, Equatable {
    let postID: Int
    let id = UUID()
}
